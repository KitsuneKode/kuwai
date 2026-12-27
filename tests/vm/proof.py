"""Upgrade an authentic v0.5.0 in the lab. No signing material leaves the guest."""
import json
import subprocess
import tempfile
import time

from lab import HERE, LAB, PASSWORD, PORT, REPO, publish, sh
from machine import Machine
from scenarios import INSTALL, LOCK_STATE, at_login, desktop, expect, log_in, release, scenario, version, with_terminal

BASE = "v0.5.0"
NEXT = "v90.1.0"
CURRENT = "/usr/local/lib/kuwai/current"
SIGNED = INSTALL.replace(" --trust-clone", "")


def check_root(m, name):
    expect(m.ssh(f"readlink {CURRENT}").stdout.strip() == f"releases/{name}", "wrong system release")
    m.ssh(f"/usr/bin/python3 -I {CURRENT}/bin/kuwai-verify check {CURRENT}", root=True)


def old_release(m):
    sh(REPO / "bin/kuwai-verify", "tag", REPO, BASE, "--signers", REPO / "release-signers")
    with tempfile.TemporaryDirectory(dir=LAB / "tmp") as clone:
        sh("git", "clone", "-q", "--no-local", "--depth=1", "--branch", BASE, REPO, clone)
        data = subprocess.check_output(["tar", "-C", clone, "-cf", "-", ".git"])
        m.ssh("mkdir -p ~/old && cd ~/old && tar -xf - && git checkout -q -f HEAD", stdin=data, timeout=300)
    m.ssh("sudo pacman -S --noconfirm --needed python git gnupg", timeout=300)
    m.ssh("mv /srv/kuwai.git /srv/ready.git && install -d -o ada -g ada /srv/kuwai.git", root=True)
    m.ssh("git clone -q --bare ~/old /srv/kuwai.git")
    archive = subprocess.check_output(["git", "-C", REPO, "archive", BASE])
    m.ssh("""set -e
mkdir /opt/bootstrap
tar -xf - -C /opt/bootstrap
sed -i 's|^SOURCE=https://.*|SOURCE=file:///srv/kuwai.git|' /opt/bootstrap/bin/kuwai-setup""",
          root=True, stdin=archive, timeout=300)


@scenario
def proof_install(lab, facts):
    """Install the real signed 0.5.0, log in and turn locked start on."""
    lab.need("ready")
    m = lab.machine("ready", "proof-install")
    old_release(m)
    rc, _ = with_terminal(m, SIGNED.replace("kuwai/bin/", "/opt/bootstrap/bin/"), "install.log")
    expect(rc == 0, f"installation failed ({rc})")
    check_root(m, BASE)
    expect(version(m)[0] == BASE[1:], "wrong desktop version")
    facts["release"] = BASE
    m.reboot()
    at_login(m, facts)
    log_in(m, facts)
    picture(m, "desktop")
    m.ssh("~/.local/bin/kuwai greeter locked on")
    expect("locked start: on" in m.ssh("~/.local/bin/kuwai greeter locked").stdout, "locked start off")
    m.shutdown()
    publish(lab, "proof-install", "proof-old")


def boot_locked(m, facts):
    start = time.monotonic()
    m.start()
    m.wait_ssh()
    m.wait("lock", f"{LOCK_STATE} | grep -qx locked && hyprctl -j locked | grep -q true", 100,
           session=True, every=0.2)
    facts["power to lock (seconds)"] = round(time.monotonic() - start, 2)
    time.sleep(1)
    expect(picture(m, "lock"), "no lock picture")
    time.sleep(2)
    m.session("hyprctl -j locked | grep -q true")
    m.type(PASSWORD)
    m.press("ret")
    tick = m.session("""for i in {1..300}; do
    if hyprctl -j locked | grep -q false; then cut -d' ' -f1 /proc/uptime; exit; fi
    sleep .1
done; exit 1""", timeout=60)
    m.unlock_tick = float(tick.stdout.strip())
    desktop(m)
    time.sleep(3)
    picture(m, "unlocked")


def start_locked(lab, stage, name, facts, **kw):
    m = Machine(LAB, lab.overlay(stage, name), name, PORT, **kw)
    lab.open.append(m)
    boot_locked(m, facts)
    return m


def memory(m, facts):
    script = """import time
from pathlib import Path
start = %f
clock = lambda: time.clock_gettime(time.CLOCK_BOOTTIME)
time.sleep(max(0, 180 - (clock() - start)))
print(clock() - start)
print(Path('/proc/meminfo').read_text(), end='')
""" % m.unlock_tick
    when, raw = m.ssh("python -I -", stdin=script.encode(), timeout=200).stdout.split("\n", 1)
    facts["seconds after unlock"] = round(float(when), 2)
    (m.evidence / "meminfo").write_text(raw)
    values = {line.split(":")[0]: int(line.split()[1]) for line in raw.splitlines()}
    facts["used MiB"] = round((values["MemTotal"] - values["MemAvailable"]) / 1024, 1)
    desktop(m)
    picture(m, "three-minutes")


@scenario
def proof_before(lab, facts):
    """Measure a 0.5.0 cold boot and memory three minutes after unlocking."""
    m = start_locked(lab, "proof-old", "proof-before", facts)
    memory(m, facts)
    m.shutdown()


def candidate(m):
    archive = subprocess.check_output(["git", "-C", REPO, "archive", "HEAD"])
    m.ssh("cd ~/old && git checkout -q -B main && git rm -qr . && tar -xf - && mv ~/kuwai ~/ready && mv ~/old ~/kuwai",
          stdin=archive, timeout=300)
    release(m, NEXT, "good")
    m.ssh("""set -e
mkdir -p ~/.config/kuwai/release-signers
cp ~/kuwai/release-signers/lab.asc ~/.config/kuwai/release-signers/
gpg --batch --with-colons --fingerprint lab@example.invalid | awk -F: '$1 == "fpr" {print $10; exit}' >~/.lab/fpr
test -s ~/.lab/fpr""")
    m.ssh("""set -e
cd /usr/local/lib/kuwai/signers
install -m644 /home/ada/kuwai/release-signers/lab.asc keys/lab.asc
cat /home/ada/.lab/fpr >>fingerprints""", root=True)


@scenario
def proof_desktop(lab, facts):
    """Update just the desktop, leaving root at 0.5.0."""
    if not lab.disk("proof-offer").exists():
        m = lab.machine("proof-old", "proof-offer.part")
        candidate(m)
        m.shutdown()
        publish(lab, "proof-offer.part", "proof-offer")
    m = start_locked(lab, "proof-offer", "proof-desktop", facts)
    update_desktop(m, facts)
    m.shutdown()
    publish(lab, "proof-desktop", "proof-pending")


def update_desktop(m, facts):
    result = m.session("kuwai update-self 2>&1", check=False, timeout=300)
    (m.evidence / "desktop.log").write_text(result.stdout)
    expect(result.returncode == 0 and version(m)[0] == NEXT[1:], "desktop did not update")
    desktop(m)
    check_root(m, BASE)
    picture(m, "desktop")
    report = m.session("kuwai system status --json").stdout
    (m.evidence / "status.json").write_text(report)
    data = json.loads(report)
    facts["drift"] = data["drifted"]
    expect(data["target"]["rev"] == NEXT and facts["drift"], "signed upgrade is not offered")


def verify_sync(m, facts):
    check_root(m, NEXT)
    report = m.session("kuwai system status --json").stdout
    (m.evidence / "synced.json").write_text(report)
    data = json.loads(report)
    expect(data["in_sync"] and data["target"]["rev"] == NEXT, "system still behind")
    facts["release"] = NEXT
    picture(m, "synced")


@scenario
def proof_command(lab, facts):
    """Upgrade root with one terminal authorization."""
    m = start_locked(lab, "proof-pending", "proof-command", facts)
    terminal_sync(m, facts)
    m.shutdown()
    publish(lab, "proof-command", "proof-new")


def terminal_sync(m, facts):
    m.ssh("printf '%%wheel ALL=(ALL:ALL) ALL\\n' >/etc/sudoers.d/10-lab", root=True)
    m.ssh("sudo -k")
    m.send((HERE / "guest/authorize.py").read_bytes(), "/home/ada/.lab/authorize.py")
    result = m.ssh("python -I ~/.lab/authorize.py", stdin=(PASSWORD + "\n").encode(), check=False, timeout=180)
    transcript = (result.stdout + result.stderr).replace(PASSWORD, "[redacted]")
    (m.evidence / "sync.log").write_text(transcript)
    facts["sudo prompts"] = transcript.count("lab authorization required")
    expect(result.returncode == 0 and facts["sudo prompts"] == 1, "command sync or prompt count failed")
    m.ssh("printf '%%wheel ALL=(ALL:ALL) NOPASSWD: ALL\\n' >/etc/sudoers.d/10-lab", root=True)
    verify_sync(m, facts)


@scenario
def proof_recheck(lab, facts):
    """Update from a new copy of 0.5.0 and measure the current commit after a cold boot."""
    m = start_locked(lab, "proof-old", "proof-recheck", facts)
    candidate(m)
    update_desktop(m, facts)
    terminal_sync(m, facts)
    m.shutdown()
    keep_before_boot(m, facts)
    boot_locked(m, facts)
    memory(m, facts)
    verify_sync(m, facts)
    m.shutdown()


@scenario
def proof_after(lab, facts):
    """Measure candidate cold boot and memory three minutes after unlocking."""
    m = start_locked(lab, "proof-new", "proof-after", facts)
    memory(m, facts)
    verify_sync(m, facts)
    m.shutdown()


def picture(m, name):
    """The guest shell masks the whole island during an ordinary screen capture."""
    cmd = m.in_session("~/.local/share/kuwai/bin/kuwai-uncover sh -c 'sleep .2; grim -'")
    shot = subprocess.run(m.ssh_command(cmd), capture_output=True, stdin=subprocess.DEVNULL, timeout=30)
    if not shot.stdout.startswith(b"\x89PNG"):
        return m.picture(name)
    path = m.evidence / (name + ".png")
    path.write_bytes(shot.stdout)
    return path


def click_sync(m):
    screen = picture(m, "software-update")
    expect(screen, "no Software Update picture")
    for mode in ("12", "11"):
        layout = sh("tesseract", screen, "stdout", "--psm", mode, "tsv")
        rows = [line.split("\t") for line in layout.splitlines()[1:]]
        matches = [row for row in rows if row[-1].strip().lower() == "sync"]
        if matches:
            break
    expect(len(matches) == 1, "expected a single Sync button")
    left, top, width, height = map(int, matches[0][6:10])
    pixels = (int(rows[0][8]), int(rows[0][9]))
    coords = ((left + width / 2) / pixels[0], (top + height / 2) / pixels[1])
    m.qmp("input-send-event", events=[dict(type="abs", data=dict(axis=a, value=round(x * 32767)))
                                      for a, x in zip("xy", coords)])
    time.sleep(0.5)
    for down in (True, False):
        m.qmp("input-send-event", events=[dict(type="btn", data=dict(button="left", down=down))])
        time.sleep(0.15)


@scenario
def proof_button(lab, facts):
    """Click the Software Update Sync button in the guest and answer the password prompt once."""
    m = start_locked(lab, "proof-old", "proof-button", facts,
                     extra=["-device", "qemu-xhci", "-device", "usb-tablet"])
    candidate(m)
    update_desktop(m, facts)
    m.session("qs ipc -p ~/.local/share/kuwai/shell call island open updates")
    time.sleep(6)
    click_sync(m)
    time.sleep(3)
    m.wait("private password layer", "hyprctl -j layers | jq -e '..|objects|select(.namespace == \"kuwai-auth\")'",
           30, session=True)
    facts["private authorization layer"] = True
    m.picture("prompt-masked")
    m.type(PASSWORD)
    m.press("ret")
    m.wait("publication", f"test $(readlink {CURRENT}) = releases/{NEXT}", 90)
    m.wait("pieces", "kuwai system status --json | jq -e '.in_sync and (.syncing | not)'", 90, session=True)
    time.sleep(3)
    verify_sync(m, facts)
    keep_before_boot(m, facts)
    m.shutdown()
    boot_locked(m, facts)
    verify_sync(m, facts)
    m.shutdown()


def keep_before_boot(m, facts):
    for name in ("lock", "unlocked", "synced"):
        path = m.evidence / (name + ".png")
        if path.exists():
            path.rename(path.with_name("before-reboot-" + path.name))
    facts["baseline lock (seconds)"] = facts.pop("power to lock (seconds)")
