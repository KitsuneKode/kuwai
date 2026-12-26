"""What the machine is put through. Each scenario starts from a kept stage, so none depends on another's mess."""
import re
import shlex
import time

import lab as lab_module
from lab import LAB, PASSWORD, LabError, compare, fingerprint, keep_journal, publish, say

INSTALL = "cd ~ && kuwai/bin/kuwai-installer --yes --trust-clone --profile desktop --suite none"
UNDO = "cd ~ && kuwai/bin/kuwai-installer --undo --trust-clone"
SHELL = "~/.local/share/kuwai/shell"
LOCK_STATE = f"qs ipc -p {SHELL} call lock state"
KEPT = {"fresh", "signed"}
SCENARIOS = {}

GREETER = "ls /run/user/*/kuwai-greeter.*/*/ready"
SINCE_BOOT = "cut -d. -f1 /proc/uptime"


def scenario(f):
    SCENARIOS[f.__name__.replace("_", "-")] = f
    return f


def expect(ok, what):
    if not ok:
        raise LabError(what)


def at_login(m, facts=None, patience=90):
    """The login screen is up and drawn."""
    m.wait("the login screen", GREETER, patience, root=True)
    if facts is not None:
        facts["login screen after"] = m.ssh(SINCE_BOOT).stdout.strip() + " s from the kernel's start"
    time.sleep(3)
    m.picture("login")


def log_in(m, facts=None, patience=90):
    """Type the password into the login screen; the desktop is there when its shell answers and nothing is locked."""
    m.type(PASSWORD)
    m.press("ret")
    took = desktop(m, patience)
    if facts is not None:
        facts["password to desktop"] = f"{took:.0f} s"
    time.sleep(5)
    m.picture("desktop")


def desktop(m, patience=90):
    return m.wait("the desktop", f"systemctl --user -q is-active kuwai-shell.service && {LOCK_STATE} | grep -vq '^locked'",
                  patience, session=True)


def failed_units(m):
    out = m.ssh("systemctl --failed --no-legend --plain; systemctl --user --failed --no-legend --plain", check=False).stdout
    return [line.split()[0] for line in out.splitlines() if line.strip()]


def install(m, log="install.log", **kw):
    return m.stream(INSTALL + kw.pop("flags", ""), log, **kw)


@scenario
def fresh(lab, facts):
    """A first install on a plain Arch reaches the login screen and a desktop."""
    lab.need("ready")
    m = lab.machine("ready", "fresh")
    lab_module.source(m)
    before = fingerprint(m, "before")
    free = int(m.ssh("df --output=used -BM / | tail -1 | tr -dc 0-9").stdout)
    started = time.time()
    rc, _ = install(m)
    facts["install"] = f"{time.time() - started:.0f} s, packages downloaded before"
    expect(rc == 0, f"the installer ended with {rc}")
    facts["disk used by it"] = f"{int(m.ssh('df --output=used -BM / | tail -1 | tr -dc 0-9').stdout) - free} MB"
    after = fingerprint(m, "after")
    compare(m, "install", before, after)
    m.reboot()
    at_login(m, facts)
    log_in(m, facts)
    facts["failed services"] = " ".join(failed_units(m)) or "none"
    facts["memory in use"] = m.ssh("free -m | awk '/^Mem/ {print $3}'").stdout.strip() + " MB"
    doctor = m.session("kuwai doctor 2>&1", check=False, timeout=90)
    (m.evidence / "doctor.txt").write_text(doctor.stdout)
    (m.evidence / "check.txt").write_text(m.session("kuwai check 2>&1", check=False, timeout=90).stdout)
    facts["kuwai doctor"] = f"exit {doctor.returncode}"
    keep_journal(m)
    m.shutdown()
    (LAB / "disks" / "installed.before").write_text("\n".join(before) + "\n")
    (LAB / "disks" / "installed.after").write_text("\n".join(after) + "\n")
    publish(lab, "fresh", "installed")



def locked_on(m):
    m.ssh("~/.local/bin/kuwai greeter locked on --trust-clone")


def at_lock(m, facts, name, patience=90):
    """The desktop came up behind its lock screen, without a login screen first."""
    took = m.wait("the lock screen", f"{LOCK_STATE} | grep -q '^locked'", patience, session=True, every=0.5)
    facts[name] = m.ssh(SINCE_BOOT).stdout.strip() + " s from the kernel's start"
    expect("greeter" not in m.ssh("loginctl list-sessions --no-legend").stdout, "a login screen runs too")
    time.sleep(3)
    m.picture(name.replace(" ", "-"))
    return took


def unlock(m, name="unlocked"):
    m.type(PASSWORD)
    m.press("ret")
    m.wait("the unlock", "hyprctl -j locked | grep -Eq '\"locked\": *false'", 30, session=True, every=0.3)
    time.sleep(5)
    m.picture(name)


@scenario
def locked_start(lab, facts):
    """The locked start: on, a boot, a wrong and the right password, off, a boot."""
    lab.need("installed")
    m = lab.machine("installed", "locked-start")
    expect("off" in m.ssh("~/.local/bin/kuwai greeter locked").stdout, "it isn't off to begin with")
    before = fingerprint(m, "before")
    locked_on(m)
    expect("locked start: on" in m.ssh("~/.local/bin/kuwai greeter locked").stdout, "status doesn't say on")
    m.reboot()
    at_lock(m, facts, "lock screen")
    m.type("not-this")
    m.press("ret")
    time.sleep(4)
    m.picture("wrong-password")
    expect(m.session(LOCK_STATE).stdout.strip() == "locked", "a wrong password opened the lock")
    expect(m.session("hyprctl -j locked | grep -q true", check=False).returncode == 0, "Hyprland opened after a wrong password")
    unlock(m)
    (m.evidence / "status.txt").write_text(m.ssh("~/.local/bin/kuwai greeter locked").stdout)
    facts["failed services"] = " ".join(failed_units(m)) or "none"
    facts["keyring"] = m.session("busctl --user get-property org.freedesktop.secrets /org/freedesktop/secrets/collection/login "
                                 "org.freedesktop.Secret.Collection Locked 2>&1", check=False).stdout.strip()
    keep_journal(m)
    m.reboot()
    at_lock(m, facts, "second boot lock screen")
    unlock(m, "second-boot-unlocked")
    m.ssh("~/.local/bin/kuwai greeter locked off --trust-clone")
    left = compare(m, "off", before, fingerprint(m, "after"), ignore=(r"/home/ada/", r"/var/lib/kuwai-greeter/"))
    expect(not left, "off left something behind: " + "; ".join(left)[:600])
    m.reboot()
    at_login(m, facts)
    log_in(m, facts)
    m.shutdown()


@scenario
def locked_start_broken(lab, facts):
    """The locked start with a shell that can't load: the login screen, and it stays until retry."""
    lab.need("installed")
    m = lab.machine("installed", "locked-start-broken")
    locked_on(m)
    m.ssh(f"cp {SHELL}/shell.qml /tmp/keep.qml && cp {SHELL}/shell.qml ~/shell.qml.kept && echo 'this is not QML {{' >> {SHELL}/shell.qml && sync")
    m.reboot()
    at_login(m, facts, 120)
    say_ = m.ssh("~/.local/bin/kuwai greeter locked").stdout
    (m.evidence / "status.txt").write_text(say_)
    expect("didn't work" in say_, "status doesn't say it failed: " + say_)
    facts["status says"] = " ".join(say_.split())[:200]
    m.reboot()
    at_login(m)
    m.ssh(f"cp ~/shell.qml.kept {SHELL}/shell.qml && ~/.local/bin/kuwai greeter locked retry && sync")
    m.reboot()
    at_lock(m, facts, "lock screen after retry")
    unlock(m)
    m.shutdown()


@scenario
def locked_start_cut(lab, facts):
    """The power goes while the locked start is still black: the next boot shows the login screen."""
    lab.need("installed")
    m = lab.machine("installed", "locked-start-cut")
    locked_on(m)
    slow = "~/.config/systemd/user/kuwai-shell.service.d"
    m.ssh(f"mkdir -p {slow} && printf '[Service]\\nExecStartPre=/bin/sleep 25\\nTimeoutStartSec=60\\n' > {slow}/lab.conf && sync")
    was = m.boot_id()
    m.ssh("systemctl reboot", root=True, check=False, timeout=15)
    m.wait_ssh(other_than=was)
    m.wait("the note a locked start writes first", "test -s ~/.local/state/kuwai/locked-start.failed", 30, every=0.1)
    m.cut()
    m.start().wait_ssh()
    m.ssh(f"rm -r {slow}")
    at_login(m, facts)
    facts["status says"] = " ".join(m.ssh("~/.local/bin/kuwai greeter locked").stdout.split())[:200]
    log_in(m, facts)
    m.shutdown()


@scenario
def again(lab, facts):
    """A second run on an installed system changes nothing."""
    lab.need("installed")
    m = lab.machine("installed", "again")
    before = fingerprint(m, "before")
    started = time.time()
    rc, _ = install(m)
    facts["second run"] = f"{time.time() - started:.0f} s"
    expect(rc == 0, f"the second run ended with {rc}")
    left = compare(m, "again", before, fingerprint(m, "after"), ignore=(r"^[+~] package ",) + LOGS + BOOT_IMAGE)
    facts["differences"] = len(left)
    expect(not left, "it changed: " + "; ".join(left)[:1500])
    m.shutdown()


LOGS = (r"/var/lib/kuwai/installer/(summary|progress|queue)", r"/home/ada/\.local/state/kuwai/(install\.log|installer/|done/|update|migrations/log)")
LAB_OWN = r" /srv/kuwai\.git/| /home/ada/(\.gnupg|\.lab)/|/home/ada/\.local/share/kuwai/\.git/"
STAMPED = r"\.cpython-\d+\.pyc |/kuwai/look/(gen-|current )"
BOOT_IMAGE = (r"/boot/initramfs-linux(-fallback)?\.img",)
CUTS = (
    ("before anything changed", r"Before anything changes", 0),
    ("packages: downloading or checking", r"Proceed with installation|checking package integrity|checking keys in keyring", 0),
    ("packages: halfway in", r"installing hyprland(\.\.\.| )", 0),
    ("packages: the hooks after them", r"Running post-transaction hooks", 0.5),
    ("system settings", r"System settings \(system/tune\)", 0.3),
    ("boot splash", r"installing the kuwai boot splash", 0),
    ("login screen", r"This makes kuwai's login screen", 1),
    ("wake alarms", r"Alarms that wake the machine", 0),
    ("session entry", r"kuwai on the login screen", 0),
    ("boot image", r"Starting build|Building image", 1),
    ("kuwai for you", r"kuwai for you \(install.sh\)", 1),
    ("your services", r"User services", 0.2),
    ("your choices", r"Your choices", 0),
    ("the last checks", r"Checks", 0),
)


@scenario
def resume(lab, facts):
    """The power goes in every phase, and --resume carries on each time to the same system as an unbroken install."""
    lab.need("installed")
    m = lab.machine("ready", "resume")
    lab_module.source(m)
    m.ssh("sync")
    flags, missed = "", []
    for name, text, delay in CUTS:
        rc, seen = install(m, flags=flags, cut_at=text, delay=delay)
        flags = " --resume"
        if m.running():
            missed.append(name)
            expect(rc == 0, f"--resume ended with {rc} (looking for: {name}): {seen[-700:]}")
            continue
        say(f"    cut: {name}")
        m.start().wait_ssh(180)
        entry = m.ssh("systemctl is-system-running; systemctl is-active greetd getty@tty1", check=False).stdout.split()
        facts[f"after the cut in {name}"] = " ".join(entry)
    else:
        rc, seen = install(m, flags=flags)
        expect(rc == 0, f"the last --resume ended with {rc}: {seen[-700:]}")
    if missed:
        facts["not reached, finished before"] = ", ".join(missed)
    whole = (LAB / "disks" / "installed.after").read_text().splitlines()
    left = compare(m, "resume", whole, fingerprint(m, "after"), ignore=LOGS + BOOT_IMAGE + (r"/etc/fstab|/home/ada/kuwai", LAB_OWN, STAMPED))
    facts["differences from an unbroken install"] = len(left)
    broken = m.ssh("pacman -Qkq 2>/dev/null | head -20; pacman -Dk 2>&1 | grep -v '^No database errors'", root=True, check=False).stdout.strip()
    facts["packages with files missing"] = broken or "none"
    m.reboot()
    at_login(m, facts)
    log_in(m, facts)
    m.shutdown()
    expect(not left, "not the same as an unbroken install: " + "; ".join(left)[:1500])
    expect(not broken, "broken packages: " + broken)


@scenario
def undo(lab, facts):
    """--undo gives back the system that was there: files, accounts, services, boot files."""
    lab.need("installed")
    take_back(lab.machine("installed", "undo"), facts, UNDO)


@scenario
def undo_signed(lab, facts):
    """The same for an install from a signed release, by root's own copy."""
    lab.need("installed")
    lab.need("released")
    take_back(lab.machine("released", "undo-signed"), facts, UNDO.replace(" --trust-clone", ""),
              r"/home/ada/\.local/share/kuwai/bin/kuwai auth unpin", r"sudo rm -rf /usr/local/lib/kuwai")


def take_back(m, facts, command, *printed):
    """Undo, then the commands it prints for what only you may remove, and what is left after each."""
    before = (LAB / "disks" / "installed.before").read_text().splitlines()
    at_login(m)
    log_in(m)
    started = time.time()
    undone, said = m.stream(command, "undo.log")
    facts["undo"] = f"exit {undone} in {time.time() - started:.0f} s"
    for pattern in printed:
        named = re.search(pattern, said)
        expect(named, f"--undo no longer names: {pattern}")
        rc, text = with_terminal(m, named.group(), "printed.log")
        expect(rc == 0, f"{named.group()} ended with {rc}: {text[-300:]}")
    left = compare(m, "undo", before, fingerprint(m, "after"), ignore=(r"^\+ package ", r"\(package\)$", KEPT_ON_PURPOSE) + PACKAGES_LEAVE + BOOT_IMAGE)
    facts["left behind, packages and your own files apart"] = len(left)
    m.reboot()
    facts["login afterwards"] = " ".join(m.ssh("systemctl is-active getty@tty1 greetd; systemctl is-system-running", check=False).stdout.split())
    time.sleep(3)
    m.picture("after-undo")
    removed = 0
    names = re.search(r"sudo pacman -Rns ([a-z0-9@._+ -]+)", said)
    if names:
        removed, _ = m.stream("pacman -Rns --noconfirm " + names.group(1), "remove-packages.log", root=True)
        facts["removing the packages it names"] = f"exit {removed}"
        left = compare(m, "undo-and-packages", before, fingerprint(m, "after-packages"), ignore=(KEPT_ON_PURPOSE,) + PACKAGES_LEAVE + BOOT_IMAGE)
        facts["left behind after that too"] = len(left)
        m.reboot()
    m.shutdown()
    expect(undone == 0, f"--undo ended with {undone}: {said[-600:]}")
    expect(removed == 0, f"removing the packages ended with {removed}")
    expect(not left, "left behind: " + "; ".join(left)[:2500])


@scenario
def undo_after_cut(lab, facts):
    """The power goes in the middle of root's part; the machine starts, and --undo puts back what was there."""
    lab.need("installed")
    before = (LAB / "disks" / "installed.before").read_text().splitlines()
    m = lab.machine("ready", "undo-after-cut")
    lab_module.source(m)
    m.ssh("sync")
    install(m, cut_at=r"This makes kuwai's login screen", delay=1)
    expect(not m.running(), "the installer finished before the cut")
    m.start().wait_ssh(180)
    facts["the machine after the cut"] = m.ssh("systemctl is-system-running", check=False).stdout.strip()
    rc, said = m.stream(UNDO, "undo.log")
    facts["undo"] = f"exit {rc}"
    left = compare(m, "undo", before, fingerprint(m, "after"), ignore=(r"^\+ package ", r"\(package\)$") + PACKAGES_LEAVE + BOOT_IMAGE)
    facts["left behind, packages apart"] = len(left)
    m.reboot()
    facts["login afterwards"] = " ".join(m.ssh("systemctl is-active getty@tty1 greetd; systemctl is-system-running", check=False).stdout.split())
    time.sleep(3)
    m.picture("after-undo")
    m.shutdown()
    expect(rc == 0, f"--undo ended with {rc}: {said[-700:]}")
    expect(not [x for x in left if not re.search(KEPT_ON_PURPOSE, x)], "left behind: " + "; ".join(left)[:2000])


PACKAGES_LEAVE = (r"^\+ (account|group) (avahi|fwupd|greeter|i2c|passim|rtkit|seat)$", r"^\+ file /etc/fonts/", r"^\+ file /usr/lib/gtk-3\.0/.*/immodules\.cache ",
                  r"^\+ file /etc/systemd/user/(pipewire\.service\.wants/|sockets\.target\.wants/|pipewire-session-manager\.service )", LAB_OWN, r"/etc/(passwd|group|shadow|gshadow)-? ",
                  r"^\+ package (python|mpdecimal|openssl-3) ", r"^\+ file /usr/share/(icons/|applications/intent)", r"^\+ file /usr/lib/libvsscript.so ")
KEPT_ON_PURPOSE = r"^\+ file /home/ada/(\.config|\.local|\.cache|Pictures)(/| )"


def release(m, name, what, *more):
    """A release of this checkout signed by a key made in the machine, with the machine's own disk as its address."""
    m.ssh("sudo pacman -S --noconfirm --needed python git gnupg", timeout=300)
    m.ssh("mkdir -p ~/.lab && cat > ~/.lab/release.sh", stdin=(lab_module.HERE / "guest" / "release.sh").read_bytes())
    return m.ssh(" ".join(["bash ~/.lab/release.sh", name, what, *more])).stdout.strip()


def with_terminal(m, command, log, **kw):
    """The command with a terminal, as somebody at the keyboard has one."""
    return m.stream(f"script -qefc {shlex.quote(command)} /dev/null", log, **kw)


@scenario
def signed(lab, facts):
    """The real thing: root runs a signed, checked release (no --trust-clone), from download to desktop."""
    lab.need("ready")
    m = lab.machine("ready", "signed")
    lab_module.source(m)
    release(m, "v90.0.0", "good")
    started = time.time()
    rc, said = with_terminal(m, INSTALL.replace(" --trust-clone", ""), "install.log")
    facts["install"] = f"{time.time() - started:.0f} s"
    expect(rc == 0, f"the installer ended with {rc}: {said[-900:]}")
    facts["root's copy"] = m.ssh("readlink /usr/local/lib/kuwai/current", check=False).stdout.strip()
    m.reboot()
    at_login(m, facts)
    log_in(m, facts)
    keep_journal(m)
    m.shutdown()
    publish(lab, "signed", "released")


ANSWER = rb"""sleep 2
while sleep 0.5 && pgrep -x script >/dev/null; do
    case $(tail -c 80 ~/.lab/said | sed 's/\x1b\[[?0-9;]*[a-zA-Z]//g' | tr -d ' \r\n\0') in
        *"checkedrelease?[y/N]"|*"[Y/n]") echo y ;;
        *"[y/N]") echo n ;;
        *"(default=1):") echo ;;
    esac
done
"""


@scenario
def by_the_manual(lab, facts):
    """docs/manual/install.md as it is written: kuwai-setup --deps, yes to everything, kuwai-session on a text console."""
    lab.need("ready")
    m = lab.machine("ready", "by-the-manual")
    lab_module.source(m)
    release(m, "v90.0.0", "good")
    started = time.time()
    m.ssh("cat > ~/.lab/answer.sh", stdin=ANSWER)
    rc, said = m.stream("bash ~/.lab/answer.sh | script -qefO ~/.lab/said -c 'cd ~ && kuwai/bin/kuwai-setup --deps'", "install.log")
    facts["install"] = f"exit {rc} in {time.time() - started:.0f} s"
    facts["root's copy"] = m.ssh("readlink /usr/local/lib/kuwai/current", check=False).stdout.strip()
    facts["session entry"] = m.ssh("ls /usr/share/wayland-sessions /usr/local/share/wayland-sessions 2>/dev/null | grep -i kuwai", check=False).stdout.strip() or "none"
    expect(rc == 0, f"kuwai-setup ended with {rc}: {said[-900:]}")
    m.reboot()
    m.wait("the text login", "systemctl -q is-active getty@tty1", 60)
    time.sleep(3)
    for line in ("ada", PASSWORD, "kuwai-session"):
        m.type(line)
        m.press("ret")
        time.sleep(3)
    try:
        facts["kuwai-session to desktop"] = f"{desktop(m, 60):.0f} s"
    finally:
        m.picture("desktop")
        keep_journal(m)
    m.shutdown()


def version(m):
    return m.ssh("cat ~/.local/share/kuwai/VERSION; git -C ~/.local/share/kuwai rev-parse HEAD; git -C ~/.local/share/kuwai status --porcelain | head").stdout.split()


@scenario
def update(lab, facts):
    """An update to a newer signed release, and one that must take itself back: a failing step, then a shell that dies."""
    lab.need("released")
    m = lab.machine("released", "update")
    at_login(m)
    log_in(m)
    first = version(m)
    facts["new release"] = release(m, "v90.1.0", "good")
    started = time.time()
    r = m.session("kuwai update-self 2>&1", check=False, timeout=240)
    (m.evidence / "update-good.txt").write_text(r.stdout)
    now = version(m)
    expect(r.returncode == 0 and now[0] == "90.1.0", f"the good update didn't take: {r.stdout[-800:]}")
    facts["good update"] = f"{first[0]} to {now[0]} in {time.time() - started:.0f} s"
    desktop(m)
    time.sleep(3)
    m.picture("after-good-update")
    for name, what in (("v90.2.0", "migration-fails"), ("v90.3.0", "shell-dies")):
        release(m, name, what)
        started = time.time()
        r = m.session("kuwai update-self 2>&1", check=False, timeout=300)
        (m.evidence / f"update-{what}.txt").write_text(r.stdout + f"\nexit {r.returncode}\n")
        facts[what] = f"exit {r.returncode} in {time.time() - started:.0f} s: {r.stdout.strip().splitlines()[-1][:200] if r.stdout.strip() else ''}"
        expect(r.returncode != 0, f"{what}: the broken release was kept")
        expect(version(m) == now, f"{what}: not back on {now}, but {version(m)}")
        desktop(m)
        time.sleep(3)
        m.picture(f"after-{what}")
        release(m, name.replace(".0", ".1"), "repair", "v90.1.0")
        m.ssh(f"cd /srv/kuwai.git && git tag -d {name} {name.replace('.0', '.1')} >/dev/null")
    facts["left by the failed step"] = m.ssh("ls ~/.config/kuwai/lab-half 2>/dev/null; ls ~/.local/share/kuwai/.git/kuwai-update-pending 2>/dev/null; true").stdout.strip() or "nothing"
    keep_journal(m)
    m.reboot()
    at_login(m)
    log_in(m)
    expect(version(m) == now, "another version after a reboot")
    m.shutdown()


@scenario
def update_cut(lab, facts):
    """The power goes in the middle of an update; the next try finishes it."""
    lab.need("released")
    m = lab.machine("released", "update-cut")
    at_login(m)
    log_in(m)
    release(m, "v90.1.0", "good")
    m.ssh("sync")
    m.ssh("cat > ~/.lab/cut.sh", stdin=b"""kuwai update-self >~/.lab/update.log 2>&1 &
until [ -e ~/.local/share/kuwai/.git/kuwai-update-pending ]; do kill -0 $! 2>/dev/null || { cat ~/.lab/update.log; exit 1; }; done
echo PENDING
sleep 20
""")
    m.stream(m.in_session("bash ~/.lab/cut.sh"), "cut.log", cut_at="PENDING")
    expect(not m.running(), "the update ended before its files were written: " + (m.evidence / "cut.log").read_text()[-600:])
    m.start().wait_ssh()
    at_login(m, facts)
    log_in(m, facts)
    facts["after the cut"] = " ".join(version(m))[:80]
    r = m.session("kuwai update-self 2>&1", check=False, timeout=240)
    (m.evidence / "second-try.txt").write_text(r.stdout)
    facts["second try"] = f"exit {r.returncode}: {r.stdout.strip().splitlines()[-1][:160]}"
    now = version(m)
    expect(now[0] == "90.1.0" and len(now) == 2, f"not on the new release: {now} {r.stdout[-600:]}")
    desktop(m)
    m.shutdown()


@scenario
def broken_shell(lab, facts):
    """The shell can't load: the login screen still lets you in, there is a bar, and the screen still locks and opens."""
    lab.need("installed")
    m = lab.machine("installed", "broken-shell")
    m.ssh(f"cp {SHELL}/shell.qml ~/shell.qml.kept && echo 'this is not QML {{' >> {SHELL}/shell.qml && sync")
    m.reboot()
    at_login(m, facts)
    m.type(PASSWORD)
    m.press("ret")
    facts["fallback after"] = f"{m.wait('the fallback', 'systemctl --user -q is-active kuwai-shell-broken.service', 90, session=True):.0f} s"
    time.sleep(6)
    m.picture("fallback")
    facts["bar"] = m.ssh("pgrep -x waybar >/dev/null && echo waybar || echo none").stdout.strip()
    r = m.session("kuwai lock --wait 2>&1; echo exit $?", check=False, timeout=30)
    facts["lock without the shell"] = r.stdout.strip()[-120:]
    m.wait("hyprlock", "hyprctl -j locked | grep -Eq '\"locked\": *true'", 20, session=True)
    time.sleep(3)
    m.picture("fallback-lock")
    unlock(m, "fallback-unlocked")
    m.ssh(f"cp ~/shell.qml.kept {SHELL}/shell.qml")
    facts["back after the file is fixed"] = f"{desktop(m, 40):.0f} s"
    m.session("kuwai lock --wait", timeout=30)
    m.ssh(f"echo 'this is not QML {{' >> {SHELL}/shell.qml; systemctl --user kill -s KILL kuwai-shell.service")
    time.sleep(12)
    expect(re.search(r'"locked": *true', m.session("hyprctl -j locked").stdout), "the screen opened when the shell died")
    m.picture("shell-died-locked")
    unlock(m, "shell-died-unlocked")
    keep_journal(m)
    m.shutdown()


@scenario
def broken_login(lab, facts):
    """The login screen's own shell can't load: a text login comes up instead of a black screen."""
    lab.need("installed")
    m = lab.machine("installed", "broken-login")
    m.ssh("f=$(readlink -f /var/lib/kuwai-greeter/shell/greeter.qml); echo 'this is not QML {' >> $f; sync", root=True)
    m.reboot()
    m.wait("the text login", "pgrep -x agreety", 120, root=True)
    facts["text login after"] = m.ssh(SINCE_BOOT).stdout.strip() + " s"
    time.sleep(2)
    m.picture("text-login")
    m.type("ada")
    m.press("ret")
    time.sleep(1.5)
    m.type(PASSWORD)
    m.press("ret")
    m.wait("a session after the text login", "loginctl list-sessions --no-legend | grep ada | grep -q tty1", 20)
    time.sleep(2)
    m.picture("text-login-in")
    m.shutdown()


@scenario
def low_disk(lab, facts):
    """Too little room: it says so before anything changes; when the disk fills half way, it stops and goes on later."""
    lab.need("ready")
    m = lab.machine("ready", "low-disk")
    lab_module.source(m)
    before = fingerprint(m, "before")
    fill = "a=$(df --output=avail -BM / | tail -1 | tr -dc 0-9); fallocate -l $((a - {}))M /var/filler; df -BM / | tail -1"
    m.ssh(fill.format(1500), root=True)
    rc, said = install(m, "tight.log")
    facts["1.5 GB free"] = f"exit {rc}: " + " ".join(re.findall(r"✗ (.*)", said))[:200]
    expect(rc != 0, "it installed with 1.5 GB free")
    left = compare(m, "refused", before, fingerprint(m, "after-refusal"), ignore=(r"/var/filler|/home/ada/\.local(/state(/kuwai.*)?)?/? ",))
    expect(not left, "it changed something first: " + "; ".join(left)[:800])
    m.ssh("rm /var/filler; " + fill.format(2600), root=True)
    rc, said = install(m, "fills-up.log")
    facts["2.5 GB free"] = f"exit {rc}: " + " ".join(re.findall(r"✗ (.*)", said))[:300]
    m.ssh("rm -f /var/filler", root=True)
    if rc:
        rc, said = install(m, "after-room.log", flags=" --resume")
        facts["--resume with room again"] = f"exit {rc}"
        expect(rc == 0, "--resume didn't finish: " + said[-600:])
    m.reboot()
    at_login(m)
    log_in(m)
    m.shutdown()


@scenario
def no_network(lab, facts):
    """No network: the install stops with a plain sentence and carries on when it is back; an installed desktop starts."""
    lab.need("installed")
    m = lab.machine("ready", "no-network", network=False)
    lab_module.source(m)
    before = fingerprint(m, "before")
    started = time.time()
    rc, said = install(m, "offline.log")
    facts["install offline"] = f"exit {rc} in {time.time() - started:.0f} s: " + " ".join(re.findall(r"✗ (.*)", said))[:300]
    if rc:
        left = compare(m, "offline", before, fingerprint(m, "after"), ignore=(r"/home/ada/\.local|/var/lib/kuwai|/var/log",))
        facts["changed by it"] = "; ".join(left)[:300] or "nothing"
    m.shutdown()
    m.network = True
    m.start().wait_ssh()
    if rc:
        rc, said = install(m, "online.log", flags=" --resume")
        expect(rc == 0, "--resume with the network back: " + said[-600:])
    m.shutdown()
    d = lab.machine("installed", "no-network-desktop", network=False)
    at_login(d, facts)
    log_in(d, facts)
    r = d.session("kuwai update-self 2>&1", check=False, timeout=120)
    facts["update offline"] = f"exit {r.returncode}: {r.stdout.strip()[-200:]}"
    d.shutdown()
    lab.drop("no-network-desktop")


@scenario
def locked_start_typed(lab, facts):
    """The locked start with a shell that can't load, and somebody who types the password at once."""
    lab.need("installed")
    m = lab.machine("installed", "locked-start-typed")
    locked_on(m)
    m.ssh(f"echo 'this is not QML {{' >> {SHELL}/shell.qml && sync")
    was = m.boot_id()
    m.ssh("systemctl reboot", root=True, check=False, timeout=15)
    m.wait_ssh(other_than=was)
    first = m.wait("a login screen or another lock", f"{GREETER} || pgrep -x hyprlock", 60, root=True, every=0.3)
    facts["something to type into after"] = m.ssh(SINCE_BOOT).stdout.strip() + " s from the kernel's start"
    facts["it is"] = m.ssh("pgrep -x hyprlock >/dev/null && echo hyprlock || echo the login screen").stdout.strip()
    time.sleep(3)
    m.picture("first-thing-seen")
    m.type(PASSWORD)
    m.press("ret")
    time.sleep(8)
    ours = "pgrep -u ada -x Hyprland"
    session = m.ssh(ours, check=False).stdout.strip()
    m.picture("after-the-password")
    time.sleep(35)
    later = m.ssh(ours, check=False).stdout.strip()
    m.picture("half-a-minute-later")
    (m.evidence / "status.txt").write_text(m.ssh("~/.local/bin/kuwai greeter locked").stdout)
    keep_journal(m)
    m.shutdown()
    expect(session, "the password didn't open a session")
    expect(session == later, f"the session the password opened (after {first:.0f} s) was ended again by itself")
    expect(facts["it is"] == "the login screen", "a second lock screen came up where the login screen should")
