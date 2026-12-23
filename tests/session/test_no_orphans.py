"""A helper that streams, or waits for an answer, ends with whoever started it."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
STREAMS = re.compile(r'"(?:subscribe|monitor|watch|--watch|--serve|--stream|--follow|-F|agent)"|while (?::|true);|sleep infinity|"-w", "-a"')
ONE_SHOT = {("shell/services/Crashes.qml", "pollProc"), ("shell/shell.qml", "reaper")}
BUILT = {("shell/services/Running.qml", "one"): ("shell/services/running.mjs", "stopCommand"),
         ("shell/services/KuuLive.qml", "proc"): ("shell/services/kuu.mjs", "command")}
LISTENERS = re.compile(r"\b(?:gdbus monitor|busctl (?:--\S+ )*monitor|dbus-monitor|pactl subscribe|udevadm monitor|nmcli monitor|playerctl \S.*--follow|socat -u|systemd-inhibit --what)")


def processes(text):
    for found in re.finditer(r"\b(?:Process|StreamWatch)\s*\{", text):
        depth, at = 1, found.end()
        while depth and at < len(text):
            depth += {"{": 1, "}": -1}.get(text[at], 0)
            at += 1
        yield text.count("\n", 0, found.start()) + 1, text[found.start():at]


def unguarded(text):
    for line, block in processes(text):
        name = re.search(r"\bid:\s*(\w+)", block)
        name = name[1] if name else ""
        set_later = " ".join(re.findall(rf"\b{name}\.command = .*", text)) if name else ""
        command = " ".join(re.findall(r"\bcommand: [^\n]*(?:\n[^\n]*){0,14}", block)) + set_later
        if ("SplitParser" in block or STREAMS.search(command)) and "pdeathsig" not in command:
            yield line, name


def test_the_shells_streaming_helpers_end_with_it():
    left = [f"{path.relative_to(ROOT)}:{line} {name}"
            for path in sorted((ROOT / "shell").rglob("*.qml"))
            for line, name in unguarded(path.read_text())
            if (str(path.relative_to(ROOT)), name) not in {*ONE_SHOT, *BUILT}]
    assert left == [], "start these with setpriv --pdeathsig KILL --"
    for module, builder in BUILT.values():
        body = (ROOT / module).read_text().split(f"function {builder}(", 1)[1].split("\n}", 1)[0]
        assert "--pdeathsig" in body, f"{builder} in {module} builds a command that outlives the shell"


def test_a_helpers_own_listener_ends_with_it():
    left = []
    for path in sorted([*(ROOT / "bin").iterdir(), *(ROOT / "lib").rglob("*.py"), *(ROOT / "lib").rglob("*.sh")]):
        if not path.is_file() or path.name in ("kuwai-check", "kuwai-ctl"):
            continue
        for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
            if LISTENERS.search(line) and "pdeathsig" not in line and not line.lstrip().startswith("#"):
                left.append(f"{path.relative_to(ROOT)}:{number} {line.strip()[:90]}")
    assert left == [], "start these with setpriv --pdeathsig KILL --"


def test_the_check_sees_a_missing_guard():
    bare = 'Process {\n    id: tail\n    command: ["pactl", "subscribe"]\n}'
    assert list(unguarded(bare)) == [(1, "tail")]
    assert not list(unguarded(bare.replace('["pactl"', '["setpriv", "--pdeathsig", "KILL", "--", "pactl"')))
    later = 'Process { id: worker; stdout: SplitParser {} }\nfunction go() { worker.command = [bin, "get"]; }'
    assert list(unguarded(later)) == [(1, "worker")]
    assert LISTENERS.search("exec 3< <(gdbus monitor --session)")
