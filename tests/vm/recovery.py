"""Failure injection and inventory comparisons on disposable signed-release overlays."""
import gzip
import json
import time

from lab import HERE, source
from proof import BASE, CURRENT, NEXT, SIGNED, candidate, check_root, picture, start_locked, verify_sync
from scenarios import CUTS, GREETER, LOCK_STATE, at_login, desktop, expect, log_in, release, scenario, unlock, version, with_terminal


@scenario
def proof_databases(lab, facts):
    """Cut power at database staging, exchange, flush and each fallback replacement."""
    m = lab.machine("proof-new", "proof-databases")
    m.send((HERE / "guest/db-cut.py").read_bytes(), "/root/db-cut.py", root=True)
    m.ssh("sync", root=True)
    for phase in ("prepared", "exchanged", "durable", "fallback-marker", "fallback-proof1.db", "fallback-proof2.db"):
        m.wait("lock", "hyprctl -j locked | grep -q true", session=True)
        rc, _ = m.stream("python -I /root/db-cut.py " + phase, "cuts.log", cut_at="CUT " + phase,
                         timeout=90, root=True)
        expect(rc is None, "missed " + phase)
        m.start().wait_ssh()
        m.wait("lock", f"{LOCK_STATE} | grep -qx locked && hyprctl -j locked | grep -q true", session=True)
        picture(m, phase)
        facts[phase] = m.ssh("python -I /root/db-cut.py recover && pacman -Dk", root=True).stdout.strip()
    unlock(m)
    desktop(m)
    picture(m, "unlocked")
    m.shutdown()


def inventory(m, name):
    raw = m.ssh("sudo python -I -", timeout=420, stdin=(HERE / "guest/inventory.py").read_bytes()).stdout
    with gzip.open(m.evidence / (name + ".json.gz"), "wt", compresslevel=2) as handle:
        handle.write(raw)
    return json.loads(raw)


def difference(m, name, before, after):
    changes = {key: [before.get(key), after.get(key)] for key in sorted(before.keys() | after.keys())
               if before.get(key) != after.get(key)}
    (m.evidence / (name + ".json")).write_text(json.dumps(changes, indent=1))
    return changes


@scenario
def proof_undo(lab, facts):
    """Compare all persistent paths, units, packages and dconf through install, rerun and undo."""
    lab.need("ready")
    m = lab.machine("ready", "proof-undo")
    cmd = installer_ready(m)
    baseline = inventory(m, "initial")
    rc, _ = with_terminal(m, cmd, "first.log")
    expect(rc == 0, "first install failed")
    check_root(m, NEXT)
    installed = inventory(m, "installed")
    facts["install changes"] = len(difference(m, "install", baseline, installed))
    rc, _ = with_terminal(m, cmd, "second.log")
    expect(rc == 0, "second install failed")
    after = inventory(m, "repeated")
    again = difference(m, "repeat", installed, after)
    facts["rerun changes"] = len(again)
    m.reboot()
    at_login(m, facts)
    log_in(m, facts)
    rc, out = with_terminal(m, "/opt/installer/bin/kuwai-installer --undo", "undo.log")
    facts["undo exit"] = rc
    restored = inventory(m, "restored")
    left = difference(m, "undo", baseline, restored)
    facts["changed paths"] = sum(k.startswith("/") for k in left)
    facts["packages retained"] = sum(k.startswith("package ") for k in left)
    facts["summary"] = " ".join(line for line in out.splitlines()
                                if "Installed packages," in line or "Packages can leave" in line)
    facts["units changed"] = [k for k, pair in left.items() if " unit " in k and all(pair) and "transient" not in pair]
    facts["settings retained"] = [k for k in left if k.startswith("setting ")]
    facts["inventory errors"] = sum(k.startswith("error ") for inventory_ in (baseline, installed, after, restored) for k in inventory_)
    m.reboot()
    m.wait("text login", "systemctl is-active --quiet getty@tty1")
    picture(m, "after-undo")
    m.shutdown()
    expect(rc == 0 and all(s in facts["summary"] for s in ("packages", "settings", "accounts", "services", "boot image")),
           "undo failed or omitted the retention summary")
    expect(not facts["inventory errors"] and not facts["units changed"], "inventory or unit restoration failed")
    drift = [key for key, pair in again.items() if "transient" not in pair and
             key.startswith(("package ", "explicit ", "system unit ", "user unit ", "setting ", "/etc/", "/usr/", "/home/ada/.config/"))]
    facts["rerun configuration changes"] = drift
    expect(not drift, "second install changed the configuration")


def observe_lock(m, action, duration=12):
    result = m.session(f"""set -e
hyprctl -j locked | grep -q true
(
  sleep .3
  {action}
) &
child=$!
end=$((SECONDS + {duration}))
count=0
while ((SECONDS < end)); do
    hyprctl -j locked | grep -q true || exit 42
    count=$((count+1))
    sleep .05
done
wait "$child"
echo "$count" """, check=False, timeout=duration + 360)
    expect(result.returncode == 0, f"lock observation stopped ({result.returncode})")
    return int(result.stdout.strip().splitlines()[-1])


@scenario
def proof_lock(lab, facts):
    """Kill hypridle, the shell and a standalone fallback locker behind the compositor lock."""
    m = start_locked(lab, "proof-new", "proof-lock", facts)
    m.session("systemctl --user start hypridle.service && kuwai lock --wait")
    facts["idle samples"] = observe_lock(m, "systemctl --user kill -s KILL hypridle.service")
    picture(m, "after-idle")
    facts["shell samples"] = observe_lock(m, "systemctl --user kill -s KILL kuwai-shell.service")
    m.wait("shell recovered", f"{LOCK_STATE} | grep -qx locked", session=True)
    picture(m, "after-shell")
    unlock(m, "shell-recovered")
    m.session("kuwai stop; kuwai lock --wait", timeout=40)
    m.wait("fallback", "pgrep -x hyprlock >/dev/null && hyprctl -j locked | grep -q true", session=True)
    picture(m, "fallback")
    facts["locker samples"] = observe_lock(m, "pkill -x -KILL hyprlock")
    picture(m, "after-locker")
    m.session("kuwai lock --wait", timeout=40)
    unlock(m, "fallback-recovered")
    m.shutdown()


def reject_candidate(lab, facts, kind):
    m = start_locked(lab, "proof-offer", kind, facts)
    release(m, "v90.2.0", kind)
    m.session("kuwai lock --wait")
    result = m.session("""kuwai update-self >~/.lab/failure.log 2>&1 &
child=$!
count=0
while kill -0 "$child" 2>/dev/null; do
    hyprctl -j locked | grep -q true || exit 42
    count=$((count+1))
    sleep .1
done
echo "$count"
wait "$child" """, check=False, timeout=420)
    facts["locked samples"] = result.stdout.strip()
    (m.evidence / "update.log").write_text(m.ssh("cat ~/.lab/failure.log").stdout)
    picture(m, "after")
    facts["update exit"] = result.returncode
    facts["version"] = version(m)[0]
    m.session("hyprctl -j locked | grep -q true")
    expect(result.returncode not in (0, 42, 124, 255) and facts["locked samples"].isdigit() and version(m)[0] == BASE[1:], "the bad desktop was not rejected")
    m.wait("restored lock", f"{LOCK_STATE} | grep -qx locked", session=True)
    unlock(m, "restored")
    desktop(m)
    picture(m, "restored")
    m.shutdown()


@scenario
def shell_invalid(lab, facts):
    """Reject an unloadable signed shell."""
    reject_candidate(lab, facts, "shell-invalid")


@scenario
def shell_dies(lab, facts):
    """Reject a signed shell that exits after startup."""
    reject_candidate(lab, facts, "shell-dies")


@scenario
def shell_hangs(lab, facts):
    """Reject a signed shell that stops answering after startup."""
    reject_candidate(lab, facts, "shell-hangs")


def power_cycle(m, facts, step):
    start = time.monotonic()
    m.start().wait_ssh(180)
    m.wait("locked login", f"({LOCK_STATE} | grep -qx locked && hyprctl -j locked | grep -q true) || sudo sh -c '{GREETER}'",
           120, session=True)
    greeter = m.ssh(GREETER, root=True, check=False).returncode == 0
    facts[step] = {"seconds": round(time.monotonic() - start, 2), "screen": "greeter" if greeter else "lock"}
    if greeter:
        time.sleep(3)
        m.picture(step)
        log_in(m)
    else:
        picture(m, step)
        unlock(m, step + "-desktop")
        desktop(m)
    picture(m, step + "-desktop")


def publication_cuts(m, facts, steps):
    path = m.ssh("python -I -c 'import site;print(site.getsitepackages()[0])'").stdout.strip()
    expect(path.startswith("/usr/lib/python") and path.endswith("/site-packages"), "unexpected Python installation")
    m.ssh(f"test ! -e {path}/sitecustomize.py", root=True)
    m.send((HERE / "guest/publication.py").read_bytes(), path + "/sitecustomize.py", root=True)
    m.ssh("sync", root=True)
    for step, destination in steps:
        m.send(destination.encode(), "/run/proof-step", root=True)
        cmd = """KUWAI_USE_SUDO=1 ~/.local/bin/kuwai system sync >~/.lab/progress.log 2>&1 &
p=$!
while kill -0 "$p" 2>/dev/null; do
    if [ -s /run/proof-hit ]; then echo HIT; wait "$p"; exit 1; fi
    sleep .05
done
cat ~/.lab/progress.log
exit 1"""
        rc, _ = m.stream(cmd, step + ".log", cut_at="HIT", timeout=360)
        expect(rc is None, "missed publication " + step)
        power_cycle(m, facts, step)
    rc, _ = m.stream("KUWAI_USE_SUDO=1 ~/.local/bin/kuwai system sync", "resume.log", timeout=300)
    expect(rc == 0, "system sync did not recover")
    verify_sync(m, facts)
    m.shutdown()


@scenario
def proof_system_cuts(lab, facts):
    """Cut power between old verifier, new verifier, piece exchange and generation publication."""
    m = start_locked(lab, "proof-pending", "proof-system-cuts", facts)
    m.ssh(f"/usr/bin/python3 -I {CURRENT}/bin/kuwai-verify place update-helper", root=True)
    tree = "/usr/local/lib/kuwai/releases/" + NEXT
    publication_cuts(m, facts, [
        ("tree", tree), ("tag", tree + ".tag"), ("current", CURRENT),
        ("journal", "/var/lib/kuwai/pieces.json"),
        ("updater", "/usr/local/lib/kuwai/kuwai-update-root"),
        ("greeter", "/var/lib/kuwai-greeter/current"),
    ])


@scenario
def proof_migration_cuts(lab, facts):
    """Make a legacy flat greeter and interrupt the first migration to generations."""
    m = start_locked(lab, "proof-pending", "proof-migration-cuts", facts)
    m.ssh("""set -eu
cd /var/lib/kuwai-greeter
test -L current
for file in current/*; do
    name=${file##*/}
    unlink "$name"
    cp -a "$file" "$name"
done
unlink current
sync""", root=True)
    publication_cuts(m, facts, [(name, "/var/lib/kuwai-greeter/" + name) for name in (
        "current", "start", "session-start", "compositor-start", "keys", "wait-drm", "login-recover",
        "hyprland.lua", "shell", "lib", "code-revision", "code-manifest.json")])


@scenario
def proof_desktop_cuts(lab, facts):
    """Cut power around download, pin, receipt, checkout, rollback point, migrations and activation."""
    m = start_locked(lab, "proof-offer", "proof-desktop-cuts", facts)
    cut_update(m, facts, "kuwai update-self")


@scenario
def proof_checked_cuts(lab, facts):
    """Use the independently verified candidate updater to upgrade a 0.5.0 desktop through cuts."""
    m = start_locked(lab, "proof-old", "proof-checked-cuts", facts)
    candidate(m)
    m.ssh(f"""~/.local/share/kuwai/bin/kuwai-verify fetch file:///srv/kuwai.git {NEXT} \
        --signers ~/.config/kuwai/release-signers --into ~/.lab/checked""", timeout=300)
    cut_update(m, facts, "$HOME/.lab/checked/bin/kuwai-ctl update-self")


def cut_update(m, facts, command):
    m.send((HERE / "guest/cut-desktop.sh").read_bytes(), "/home/ada/.lab/cut-desktop.sh")
    m.ssh("sync")
    for step in ("fetch", "pin", "receipt", "checkout", "rollback-point", "migrated", "activated"):
        cmd = m.in_session(f"PROOF_STEP={step} BASH_ENV=$HOME/.lab/cut-desktop.sh {command}")
        rc, _ = m.stream(cmd, step + ".log", cut_at="PROOF-HIT", timeout=360)
        expect(rc is None, "missed " + step)
        power_cycle(m, facts, step)
    rc, _ = m.stream(m.in_session(command), "resume.log", timeout=360)
    expect(rc == 0 and version(m)[0] == NEXT[1:] and len(version(m)) == 2, "desktop did not recover")
    m.ssh("test ! -e ~/.local/share/kuwai/.git/kuwai-update-pending")
    desktop(m)
    m.shutdown()


def installer_ready(m):
    source(m)
    release(m, NEXT, "good")
    m.ssh("cp -a /home/ada/kuwai /opt/installer && chown -R root:root /opt/installer && sync", root=True)
    return SIGNED.replace("kuwai/bin/", "/opt/installer/bin/")


def sign_in_available(m, step, facts):
    m.start().wait_ssh(180)
    m.wait("a password login", f"systemctl -q is-active getty@tty1 || {GREETER}", 120, root=True)
    login = m.ssh("systemctl -q is-active getty@tty1 && echo console || echo graphical", root=True).stdout.strip()
    facts[step] = login
    if login == "console":
        m.ssh("grep -q '^ada:[$]' /etc/shadow && test -x /bin/login", root=True)
    picture(m, step)


@scenario
def proof_installer_cuts(lab, facts):
    """Stop the signed installer in each phase and repeat with --resume."""
    lab.need("ready")
    m = lab.machine("ready", "proof-installer-cuts")
    command = installer_ready(m)
    for i, (name, pattern, delay) in enumerate(CUTS):
        rc, _ = with_terminal(m, command + (" --resume" if i else ""), f"phase-{i}.log", cut_at=pattern, delay=delay)
        expect(rc is None, "installer did not reach " + name)
        sign_in_available(m, f"phase-{i}", facts)
    rc, _ = with_terminal(m, command + " --resume", "finish.log")
    expect(rc == 0, "install did not resume")
    m.ssh("pacman -Dk && pacman -Qkq", root=True)
    m.reboot()
    at_login(m, facts)
    log_in(m, facts)
    m.shutdown()


@scenario
def proof_undo_cuts(lab, facts):
    """Undo after an interrupted installation and after interrupted system and user undo."""
    lab.need("ready")
    m = lab.machine("ready", "proof-undo-cuts")
    cmd = installer_ready(m)
    before = inventory(m, "initial")
    rc, _ = with_terminal(m, cmd, "install.log", cut_at="Your choices")
    expect(rc is None, "missed partial install")
    sign_in_available(m, "installed", facts)
    cmd = "/opt/installer/bin/kuwai-installer --undo"
    for name, pattern in (("system", "Putting back what kuwai"), ("user", "Undo: yours")):
        rc, _ = with_terminal(m, cmd, name + ".log", cut_at=pattern, delay=0.2)
        expect(rc is None, "missed " + name)
        sign_in_available(m, name, facts)
    rc, _ = with_terminal(m, cmd, "finish.log")
    expect(rc == 0, "undo did not resume")
    facts["differences"] = len(difference(m, "left", before, inventory(m, "restored")))
    m.reboot()
    m.wait("text login", "systemctl -q is-active getty@tty1")
    picture(m, "restored")
    m.shutdown()


@scenario
def proof_rescue(lab, facts):
    """Recover on a second text console, keeping root's signed candidate installed."""
    from lab import PASSWORD
    m = lab.machine("proof-new", "proof-rescue")
    m.wait("lock", f"{LOCK_STATE} | grep -qx locked && hyprctl -j locked | grep -q true", session=True)
    picture(m, "locked")
    m.press("ctrl", "alt", "f3")
    m.wait("text console", "grep -qx tty3 /sys/class/tty/tty0/active && systemctl -q is-active getty@tty3", root=True)
    time.sleep(2)
    m.type("ada\n")
    time.sleep(2)
    m.type(PASSWORD + "\n")
    m.wait("logged in", "test -n \"$(pgrep -t tty3 -u ada -x bash)\"", root=True)
    m.type("/home/ada/.local/bin/kuwai greeter locked off\n")
    m.wait("locked start off", "test ! -e /etc/systemd/system/greetd.service.d/kuwai-locked-start.conf", root=True)
    time.sleep(3)
    m.type("/home/ada/.local/bin/kuwai rollback\n")
    m.wait("rollback", "grep -qx '0.5.0' ~/.local/share/kuwai/VERSION", 90)
    time.sleep(6)
    m.reboot()
    at_login(m, facts)
    log_in(m, facts)
    picture(m, "restored")
    facts["desktop"] = version(m)[0]
    check_root(m, NEXT)
    facts["system"] = NEXT
    m.shutdown()
