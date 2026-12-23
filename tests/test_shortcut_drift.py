"""Every global shortcut the Hyprland config sends (`kuwai("x")`, `dsp.global("kuwai:x")`)
has a `GlobalShortcut { name: "x" }` in the shell to answer it, and the shell names no
global that nothing sends, apart from the few listed here with why."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

SENT_ELSEWHERE = {
    "blank": "bound from the owner's user.lua, outside the repo",
    "switch-cancel": "left for a binding of the owner's own; nothing in hypr/ sends it",
}

CALL = re.compile(r'\bkuwai\(\s*"([\w-]+)"\s*\)')
GLOBAL = re.compile(r'\bglobal\(\s*"kuwai:([\w-]+)"\s*\)')
SWITCH = re.compile(r'\bsw\(\s*"([\w-]+)"')
PREFIXED = re.compile(r'\bglobal\(\s*"kuwai:([\w-]+)"\s*\.\.')
LIVE_PREFIX = re.compile(r'\bkuwai\(\s*"(live-)"\s*\.\.')
LIVE_WHICH = re.compile(r'\b(?:live\(|unless_live\(.*,)\s*"([\w-]+)"\s*\)')
SHORTCUT = re.compile(r'GlobalShortcut\s*\{[^{}]*?\bname:\s*"([\w-]+)"', re.S)


def sent():
    names = {}
    for path in sorted((ROOT / "hypr").rglob("*.lua")):
        text = path.read_text()
        found = set(CALL.findall(text)) | set(GLOBAL.findall(text))
        prefixes = PREFIXED.findall(text)
        if prefixes:
            found |= {p + s for p in prefixes for s in SWITCH.findall(text)}
        for prefix in set(LIVE_PREFIX.findall(text)):
            found |= {prefix + which for which in LIVE_WHICH.findall(text)}
        for name in found:
            names.setdefault(name, set()).add(str(path.relative_to(ROOT)))
    return names


def answered():
    names = {}
    for path in sorted((ROOT / "shell").rglob("*.qml")):
        for name in SHORTCUT.findall(path.read_text()):
            names.setdefault(name, set()).add(str(path.relative_to(ROOT)))
    return names


def test_the_scan_sees_the_known_shortcuts():
    out, shell = sent(), answered()
    for name in ("launcher", "caffeine", "caffeine-stay", "overview", "overview-back", "switch-next", "switch-app-prev", "dismiss", "keys-open", "live-next", "live-cancel"):
        assert name in out, f"{name} is no longer found in hypr/: the scan is stale"
        assert name in shell, f"{name} is no longer found in shell/: the scan is stale"


def test_every_sent_shortcut_has_a_shell_answer():
    missing = {name: sorted(where) for name, where in sent().items() if name not in answered()}
    assert not missing, f"hypr/ sends globals the shell never answers: {missing}"


def test_every_shell_shortcut_is_sent_or_explained():
    out = sent()
    unused = {name: sorted(where) for name, where in answered().items() if name not in out and name not in SENT_ELSEWHERE}
    assert not unused, f"shell/ answers globals nothing in hypr/ sends: {unused}"
    stale = sorted(name for name in SENT_ELSEWHERE if name not in answered())
    assert not stale, f"SENT_ELSEWHERE lists globals the shell no longer has: {stale}"


def test_each_global_has_one_answer():
    doubled = {name: sorted(where) for name, where in answered().items() if len(where) > 1}
    assert not doubled, f"a global answered from two places: {doubled}"
