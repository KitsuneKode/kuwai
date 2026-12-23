"""Constrain visual answers to read-only references in the just-observed window."""
import re

BUTTON = re.compile(r"\b(button|press|click)\b", re.I)
DENIED = re.compile(r"\b(?:delet|remov|eras|destroy|purchas|pay|send|submit|install|approv|transfer|format)\w*\b", re.I)
SECRET = re.compile(r"password|passphrase|authorization|private key|bearer |api[ _-]?key|secret|one.time code", re.I)
NEGATIVE = re.compile(r"\b(?:no|zero|0) tests? passed\b|\b[1-9]\d* failures?\b|\bfailed\b|\b(?:not|never) (?:passed|succeeded)\b", re.I)
CONTROL = {"button", "toggle", "checkbox", "radio", "menuitem", "link", "tab"}
SUCCESS = {"tests passed", "build passed", "build succeeded", "test passed", "tests succeeded"}
ISLAND = "kuwai-islandbar"
REFUSED = "I don't pick out controls that delete, send, pay or install."
UNSEEN = "I don't see a visible control for that."
SEVERAL = "{} visible controls could do that. Ask for one by name."
NO_MODULE = "I don't see a missing module error in this window."
MODULES = "This window names more than one missing module. Ask me to read the error instead."
ASKS = re.compile(r"\b(?:button|control|link|tab|click|press|tap)\b|^(?:how (?:can|do) i|where (?:should|do) i|what should i) ")
HEDGE = re.compile(r"\b(?:not|never|without|except|instead|other than)\b|n't\b")
ACTIONS = {
    "retry": (r"\b(?:again|retr(?:y|ies)|re-?runs?|re-?builds?)\b", r"\b(?:retry|re-?run|rebuild|run again|try again)\b"),
    "details": (r"\b(?:details?|detailed|reports?|results?|logs?)\b", r"\b(?:details?|reports?|results?|logs?)\b"),
    "close": (r"\b(?:close[sd]?|dismiss(?:es)?)\b", r"\b(?:close|dismiss)\b"),
    "cancel": (r"\bcancels?\b", r"\bcancel\b"),
    "help": (r"\bhelp\b", r"\bhelp\b"),
    "settings": (r"\b(?:settings|preferences|options)\b", r"\b(?:settings|preferences|options)\b"),
    "copy": (r"\bcop(?:y|ies)\b", r"\bcopy\b"),
}
OBJECT = re.compile(r"\b(build|test|job|check|pipeline|deploy|suite|workflow)s?\b")
MODULE = re.compile(r"(?:what|which)(?:'s| is| was)? (?:the )?(?:(?:missing|python|node) )*(?:module|package|dependency)"
                    r"(?: is| was)?(?: missing| not found| not installed)?")
PYTHON = re.compile(r"""no module named ['"]?([A-Za-z_][\w.]{0,99})""", re.I)
NODE = re.compile(r"""cannot find (?:module|package) ['"]([@\w./-]{1,100})['"]""", re.I)
QUOTE = re.compile(r"\"([^\"]{1,200})\"|“([^”]{1,200})”|(?<!\w)'([^']{1,200})'(?!\w)")
CLAIM = re.compile(r"\bi(?: have|'ve)? (?:clicked|pressed|tapped|deleted|removed|sent|submitted|ran|opened|installed"
                   r"|approved|typed|launched)\b", re.I)
NOUN = {"menuitem": "menu item", "toggle": "switch", "radio": "option"}


def norm(text):
    return " ".join(re.findall(r"\w+", text.casefold()))


def phrase(question):
    return " ".join(question.casefold().split()).strip(" .?!")


def actions(text, side=0):
    return {name for name, rules in ACTIONS.items() if re.search(rules[side], phrase(text))}


def missing(question):
    q = phrase(question)
    return bool(MODULE.fullmatch(q) and re.search(r"missing|not found|not installed", q))


def control(question):
    return bool(actions(question)) and bool(ASKS.search(phrase(question)))


def objects(text):
    return set(OBJECT.findall(text.casefold()))


def unique(item, pool):
    return sum(i.text == item.text and i.role == item.role for i in pool) == 1


def answer(question, items):
    q = phrase(question)
    if DENIED.search(q):
        return None, REFUSED
    if missing(q):
        return module(q, items)
    wanted = actions(q)
    if len(wanted) != 1 or not control(q) or HEDGE.search(q):
        return None
    rule = ACTIONS[wanted.pop()][1]
    asked = objects(q)
    found = [i for i in items if i.role in CONTROL and i.rect and re.search(rule, phrase(i.text))
             and not (asked and objects(i.text) and not asked & objects(i.text))]
    found = [i for i in found if asked & objects(i.text)] or found
    if not found:
        return None
    if len(found) > 1:
        return None, SEVERAL.format(len(found))
    item = found[0]
    return item, f"That's the {item.text[:96]} {NOUN.get(item.role, item.role)}."


def module(q, items):
    patterns = [PYTHON] if "python" in q else [NODE] if "node" in q else [PYTHON, NODE]
    hits = [(m[1].rstrip("."), i) for i in items for p in patterns if (m := p.search(i.text))]
    names = {name for name, _ in hits}
    if not names:
        return None, NO_MODULE
    if len(names) > 1:
        return None, MODULES
    item = next((i for _, i in hits if i.rect), hits[0][1])
    return item, f"The missing module is {hits[0][0]}."


def cites(line, item, candidates):
    if CLAIM.search(line):
        return False
    for quote in QUOTE.findall(line):
        said = norm("".join(quote))
        if said and not any(said in norm(c.text) for c in candidates):
            return False
    spoken = f" {norm(line)} "
    if norm(item.text) and f" {norm(item.text)} " in spoken:
        return True
    return not any(c is not item and c.role in CONTROL and norm(c.text) and f" {norm(c.text)} " in spoken
                   for c in candidates)


def evidence(question, candidates, result, items=None):
    pick = result["evidence"]
    if type(pick) is not int or not 0 < pick <= len(candidates):
        return None
    item = candidates[pick - 1]
    if BUTTON.search(question) and item.role not in CONTROL:
        return None
    if DENIED.search(question):
        return None
    if not item.rect or not unique(item, items or candidates):
        return None
    wanted, offered = actions(question), actions(item.text, 1)
    if wanted and offered and not wanted & offered:
        return None
    if not isinstance(result.get("answer", ""), str) or not cites(result.get("answer", ""), item, candidates):
        return None
    return item


def intersects(a, b):
    x, y, w, h = a
    left, top, width, height = b
    return x < left+width and y < top+height and x+w > left and y+h > top


def unobscured(win, desk, layers):
    session = desk.get("session") or {}
    if session.get("open_panel") or session.get("keyboard_panel"):
        return False
    for c in desk["clients"]:
        if (c["address"] != win.address and c["mapped"] and not c["hidden"]
                and (c["workspace"] == win.workspace or c.get("pinned"))
                and intersects(win.frame, [*c["at"], *c["size"]])):
            return False
    monitor = layers.get(win.monitor) if isinstance(layers, dict) else None
    levels = monitor.get("levels") if isinstance(monitor, dict) else None
    if not isinstance(levels, dict):
        return False
    for level in ("2", "3"):
        for layer in levels.get(level, []):
            if not isinstance(layer, dict):
                return False
            if layer.get("namespace") == ISLAND and level == "2":
                continue
            box = [layer.get(k) for k in ("x", "y", "w", "h")]
            if any(type(n) is not int for n in box) or intersects(win.frame, box):
                return False
    return True
