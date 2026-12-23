"""One named button of the window in front, found and pressed through accessibility.

python -I kuwai_kuu_click.py find PID WIDTH HEIGHT LABEL        prints {"label", "seen"} for exactly one match
python -I kuwai_kuu_click.py press PID WIDTH HEIGHT LABEL SEEN  presses it when it is still the same button
Nothing is found in a window whose focus is unknown or protected, and a button that approves something is
never offered. `kuwai act` calls `press` only after the owner approved that exact button on the island.
"""
import hashlib
import json
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kuwai_kuu_atspi as access

CLICKS = ("click", "press", "jump", "activate", "toggle")
ROLES = {"button", "toggle", "checkbox", "radio", "link", "tab", "menuitem"}
APPROVES = re.compile(r"\b(?:approve|allow|grant|authori[sz]e|accept|trust|consent|permit|always|yes)\b", re.I)


def words(text):
    return " ".join(re.findall(r"\w+", text.casefold()))


class Finder(access.Probe):
    def __init__(self, atspi, pid, width, height, label):
        super().__init__(atspi, pid, width, height)
        self.want = words(label)
        self.exact, self.loose = [], []

    def visit(self, acc, depth, guarded, inside, urgent):
        try:
            name = self.roles.get(acc.get_role())
            if not guarded and access.ACTIONABLE.get(name) in ROLES:
                said = words(self.label(acc))
                if said == self.want:
                    self.exact.append(acc)
                elif self.want and f" {self.want} " in f" {said} ":
                    self.loose.append(acc)
        except Exception:
            self.truncated = True
        super().visit(acc, depth, guarded, inside, urgent)

    def usable(self, acc):
        state = acc.get_state_set()
        kind = self.a.StateType
        return (all(state.contains(getattr(kind, n)) for n in ("ENABLED", "SENSITIVE", "SHOWING"))
                and not state.contains(kind.DEFUNCT) and not state.contains(kind.EDITABLE) and bool(self.local(acc)))

    def resolve(self):
        self.run()
        hits = [b for b in self.exact if self.usable(b)] or [b for b in self.loose if self.usable(b)]
        if len(hits) != 1 or self.truncated or APPROVES.search(self.label(hits[0])):
            raise access.Unsafe()
        button = hits[0]
        action = button.get_action_iface()
        names = [action.get_action_name(i).casefold() for i in range(action.get_n_actions())] if action else []
        index = next((i for want in CLICKS for i, n in enumerate(names) if want in n), 0 if names == [""] else None)
        if index is None:
            raise access.Unsafe()
        label = self.label(button)
        seen = hashlib.sha256(repr((self.pid, label, button.get_role(), self.local(button), names)).encode()).hexdigest()[:24]
        return button, action, index, label, seen


def main(argv, atspi=None):
    verb, pid, width, height, label, *rest = argv
    if verb not in ("find", "press") or (verb == "press") != (len(rest) == 1) or not 0 < len(label) <= 80:
        raise ValueError("usage")
    api = atspi or access.load_atspi()
    if atspi is None:
        api.set_timeout(400, 900)
        api.init()
    _, action, index, name, seen = Finder(api, int(pid), float(width), float(height), label).resolve()
    if verb == "find":
        return {"label": name, "seen": seen}
    return {"sent": seen == rest[0] and bool(action.do_action(index))}


if __name__ == "__main__":
    try:
        print(json.dumps(main(sys.argv[1:]), ensure_ascii=False))
    except Exception:
        sys.exit(1)
