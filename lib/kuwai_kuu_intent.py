"""What an owner meant, as steps kuwai act already knows. Pure: words and a desktop in, a Reading out.

Every word must be explained by one rule. What only nearly fits becomes a question, two close
readings become a question, and talk about commands is not a command. A name or a number in the
answer was said. The scoring idea and the talk filter come from the owner's Shuush (MIT).
"""
from dataclasses import dataclass, field, replace
import difflib
import functools
import re

import kuwai_desk as deskmod

NUMBERS = {w: i for i, w in enumerate("zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen "
                                      "sixteen seventeen eighteen nineteen twenty".split())}
NUMBERS.update({w: (i + 2) * 10 for i, w in enumerate("twenty thirty forty fifty sixty seventy eighty ninety".split())})
SOUNDS = {"to": 2, "too": 2, "tree": 3, "free": 3, "for": 4, "ate": 8}
ORDINALS = {w: i + 1 for i, w in enumerate("first second third fourth fifth sixth seventh eighth ninth tenth".split())}
KINDS = {
    "terminal": ("terminal console shell command line", {"kitty", "ghostty", "alacritty", "foot", "wezterm", "konsole", "gnometerminal", "console", "ptyxis"}),
    "browser": ("browser internet web", {"chrome", "googlechrome", "chromium", "firefox", "zen", "zenbrowser", "brave", "bravebrowser", "vivaldi", "librewolf", "edge", "microsoftedge", "helium"}),
    "files": ("files file manager folder folders", {"dolphin", "nautilus", "thunar", "nemo", "pcmanfm", "files"}),
    "editor": ("editor code", {"code", "cursor", "zed", "devzedzed", "vscodium", "neovim", "kate", "sublimetext"}),
    "music": ("music player", {"spotify", "youtubemusic", "tidal", "rhythmbox", "strawberry"}),
    "mail": ("mail email inbox", {"thunderbird", "geary", "mailspring", "evolution"}),
}
KIND_WORDS = {
    "terminal": "terminal", "console": "terminal", "shell": "terminal", "command line": "terminal", "browser": "browser", "web browser": "browser",
    "internet": "browser", "file manager": "files", "files": "files", "folders": "files", "file browser": "files", "editor": "editor",
    "code editor": "editor", "music player": "music", "music app": "music", "mail": "mail", "email": "mail", "inbox": "mail",
}
PAGES = {"wifi": "wifi", "wireless": "wifi", "network": "wifi", "bluetooth": "bluetooth", "sound": "sound", "audio": "sound", "display": "displays",
         "displays": "displays", "monitor": "displays", "monitors": "displays", "screen": "displays", "keyboard": "keyboard", "shortcut": "shortcuts",
         "shortcuts": "shortcuts", "mouse": "pointer", "touchpad": "pointer", "pointer": "pointer", "power": "power", "battery": "power",
         "notification": "notifs", "notifications": "notifs", "appearance": "appearance", "font": "appearance", "fonts": "appearance",
         "dictation": "dictation", "voice": "dictation", "clock": "clock", "island": "island", "workspaces": "workspaces", "updates": "updates",
         "clipboard": "clipboard", "motion": "motion", "account": "account", "agents": "agents"}
PANELS = {"launcher": "launcher", "app launcher": "launcher", "calendar": "calendar", "agenda": "calendar", "schedule": "calendar", "agents": "agents",
          "agent list": "agents", "usage": "usage", "limits": "usage", "quota": "usage", "system": "system", "system stats": "system", "system monitor": "system",
          "notifications": "notifications", "notification": "notifications", "alerts": "notifications", "notification center": "notifications", "notification centre": "notifications",
          "controls": "controls", "quick settings": "controls", "control center": "controls", "control centre": "controls", "sound panel": "sound", "sound": "sound",
          "mixer": "sound", "clipboard": "clipboard", "clipboard history": "clipboard", "themes": "theme", "theme picker": "theme", "wallpapers": "theme",
          "updates": "updates", "power menu": "power", "timers": "timer", "timer": "timer", "media": "media", "media player": "media",
          "keyboard shortcuts": "keys", "shortcuts": "keys", "settings": "settings", "preferences": "settings", "desktops": "desktops", "meetings": "meeting", "cleanup": "cleanup"}
PANEL_SAY = {"notifications": "Your notifications.", "agents": "Your agents.", "settings": "Settings.", "calendar": "Your calendar."}

SPELL = [(re.compile(p), r) for p, r in (
    (r"[’‘`]", "'"), (r"(\d+) ?%", r"\1 percent"), (r"\bper cent\b", "percent"), (r"[^a-z0-9' .+:-]", " "), (r"(?<!\d)[.:]|[.:](?!\d)", " "), (r"(?<!\w)-|-(?!\w)", " "),
    (r"\b(do|does|did|is|are|was|were|has|have|had|would|could|should)n't\b", r"\1 not"), (r"\bcan't\b|\bcannot\b", "can not"), (r"\bwon't\b", "will not"),
    (r"\b(what|where|how|who|that|there|it|he|she)'s\b", r"\1 is"), (r"\bi'm\b", "i am"), (r"\bi've\b", "i have"), (r"\bi'd\b", "i would"), (r"\bi'll\b", "i will"),
    (r"\blet's\b", "let us"), (r"\b(they|we|you)'re\b", r"\1 are"), (r"\bfull[ -]screen\b", "fullscreen"), (r"\bwi[ -]fi\b", "wifi"), (r"\bblue tooth\b", "bluetooth"),
    (r"\bdo not disturb(?: me)?(?: mode)?\b|\bd n d\b|\bdnd mode\b", "dnd"), (r"\bt[ -]?(?:3|three)(?: code)?\b", "t3"), (r"\bwork ?spaces?\b(?= (?:\d|to\b|too\b|for\b|free\b|tree\b|\w+$))", "workspace"),
    (r"\bvirtual desktop\b", "workspace"), (r"\bcentre\b", "center"), (r"\bmaximise\b", "maximize"), (r"\s+", " "),
)]
FILLER = re.compile(
    r"\b(?:please|kindly|um+|uh+|er+|hmm+|hey kuu|okay kuu|ok kuu|kuu|right now|real quick|quickly|for me|thank you|thanks|cheers|if you can|if you could|straight away|would you mind)\b")
LEAD = re.compile(
    r"^(?:(?:okay|ok|hey|so|well|right|alright|yeah|yes|and|then|now|just|oh|actually|no|can you|could you|would you|will you|i want you to|i would like you to|"
    r"i want to|i would like to|i need to|i need you to|go ahead and|let us|you can|you could|time to|try to|help me) )+")
TAIL = re.compile(r"(?: (?:now|then|already|again please|here please|ok|okay|yeah|man|mate|buddy|instead|kuu))+$")
FIXED = re.compile(r"\b(?:no wait|wait no|oh no|no no|no sorry|sorry|actually|i mean|i meant|or rather|scratch that|make that|oops|hang on|nope|no make that)\b(?: (?:no|wait|sorry|make that|make it|i mean|actually|to))*")
TALK = re.compile(
    r"^(?:do not|never|please do not|no need|there is no need)\b"
    r"|\b(?:she|he|they|you|we|somebody|someone|everyone|nobody|who|mom|dad|boss|friend|people) (?:\w+ )?(?:said|says|told|asked|asks|thinks?|wants?|wanted|"
    r"mentioned|was|were|had|has|used|closed|opened|muted|locked|moved|went|keeps?|kept|always|should|might|did|does|likes?|hates?)\b"
    r"|\b(?:yesterday|tomorrow|last (?:week|month|year|night|time)|next (?:week|month|year|time)|later|someday|eventually|usually|sometimes|remember|back then)\b"
    r"|\bi (?:was|were|had|have|said|told|thought|think|guess|wonder|used to|already|wish|love|hate|like|remember|always|usually|might|never|closed|opened|muted|"
    r"locked|moved|went|bought|saw|read|heard)\b"
    r"|^(?:if|when|because|unless|until|whether|although|since|whenever|should|sounds|that sounds|maybe)\b|\b(?:should|shall) (?:i|we|they)\b|(?<!how )(?<!how hot )(?<!what )(?<!where )\bis (?:my|our|his|her|their)\b|\bmaybe$")
STOP = re.compile(r"(?:(?:okay|ok|hey|kuu|no|just|please|now|that is|alright) )*(?:stop|stop everything|stop it|stop now|stop that|stop kuu|stop listening(?: to me)?|cancel everything|"
                  r"abort|halt|turn yourself off|go to sleep|that is all|that will be all|we are done|i am done|goodbye|good bye|bye|go away|stop stop|stop all of it|leave me alone)(?: (?:kuu|now|everything|please|thanks))*")
YES = frozenset("yes|yeah|yep|yup|sure|do it|go ahead|yes please|yes do it|correct|that one|that is right|right|okay|ok|confirm|please do|yes that one".split("|"))
NO = frozenset("no|nope|cancel|never mind|nevermind|forget it|leave it|none|neither|none of them|no thanks|do not|leave it alone|forget about it|no do not|not now".split("|"))
SMALL = frozenset("thanks|thank you|okay thanks|ok thanks|okay|ok|cool|nice|great|good|perfect|yeah|yes|no|hello|hi|hey|hey kuu|good job|well done|right|alright|hm|hmm".split("|"))
CLOSED = "Closing is yours: Super+Q."
REFUSALS = [(re.compile(p), say) for p, say in (
    (r"(?:shut down|shutdown|power off|turn off|restart|reboot|log out|sign out|suspend|hibernate)(?: (?:the |my |this )?(?:computer|laptop|machine|pc|system|session))?", "Power is yours: Super+Delete."),
    (r"(?:close|quit|kill|exit|shut|get rid of)(?: down)? (?!the (?:panel|menu|island|popup)\b)(?!panel\b)(?:.+)", CLOSED),
    (r"(?:send|reply|email|message|text|post|tweet|publish|submit|forward)\b.*", "Sending is yours."),
    (r"(?:delete|remove|erase|wipe|trash|empty|uninstall|format|clear)\b.*", "Deleting is yours."),
    (r"(?:buy|pay|order|purchase|book|checkout|transfer|donate|subscribe)\b.*", "Paying is yours."),
    (r"(?:approve|allow|accept|grant|authorize|authorise)\b.*", "Only you can approve that."),
    (r"(?:type|write|enter|paste|put what|insert|fill in|fill out|dictate)\b.*", "Typing is yours. Hold F9 to dictate."),
    (r"(?:run|execute|sudo|install|update|upgrade|download)\b.*", "Commands are yours to run."),
)]

PATTERNS = []


@dataclass(frozen=True)
class Reading:
    """kind: do, ask, tell, see, press, watch, no, none, stop, undo, again, leave, small"""
    kind: str
    say: str = ""
    steps: tuple = ()
    options: tuple = ()
    topic: str = ""
    query: str = ""
    words: str = ""
    near: str = ""


@dataclass
class World:
    desk: dict
    apps: list = field(default_factory=list)
    volume: dict | None = None
    defaults: dict = field(default_factory=dict)

    @property
    def window(self):
        return deskmod.client(self.desk, self.desk["focus"]["window"]) if self.desk["focus"]["window"] else None

    @property
    def windows(self):
        return [c for c in self.desk["clients"] if c["mapped"] and not c["hidden"] and c["monitor"]]


def step(action, **args):
    return {"action": action, "args": args}


def do(say, *steps):
    return Reading("do", say=say, steps=tuple(steps))


def compile_pattern(text):
    out = []
    for token in re.findall(r"\[|\]|\(|\)|\||\{\w+\}|[^\s\[\]()|{}]+", text):
        if token in "[(":
            out.append("(?:")
        elif token == "]":
            out.append(")?")
        elif token in ")|":
            out.append(token)
        elif token[0] == "{":
            out.append(rf" (?P<{token[1:-1]}>\S+(?: \S+)*?)")
        else:
            out.append(" " + re.escape(token))
    literal = len(re.findall(r"[a-z0-9']+", re.sub(r"\{\w+\}|\[[^\[\]]*\]", " ", text.split("|")[0])))
    return re.compile("".join(out)), literal


THIS = "(this window|the window|that window|this one|that one|this app|the current window|current window|this thing|this|it|that)"
GO = ("(go to|go over to|switch to|switch over to|take me to|get me to|bring me to|jump to|jump over to|hop to|hop over to|focus|focus on|show|show me|bring up|"
      "pull up|go back to|get back to|get me back to|take me back to|jump back to|switch back to|head to|head over to|change to|open|open up|move to|move over to|find me|get me|let me see|bring back)")
SCREENS = "(screen|monitor|display)"
MOVE = "(move|send|put|throw|chuck|shove|push|shift|toss|stick|drag|fling|kick|drop|place|park)"
SONG = "(song|track|tune|one)"
TUNES = "(music|song|track|playback|video|tunes|audio|tape|player|playlist)"


def rule(*patterns, weight=0):
    def keep(fn):
        for text in patterns:
            text = text.replace("<this>", THIS).replace("<go>", GO).replace("<screens>", SCREENS).replace("<move>", MOVE).replace("<song>", SONG).replace("<tunes>", TUNES)
            regex, literal = compile_pattern(text)
            PATTERNS.append((regex, literal + weight, fn, text))
        return fn
    return keep


def number(text, low=1, high=10):
    text = re.sub(r"^(?:number |the )", "", text or "")
    if text.isdigit():
        n = int(text)
    elif text in NUMBERS:
        n = NUMBERS[text]
    elif text in SOUNDS:
        n = SOUNDS[text]
    else:
        parts = text.replace("-", " ").split()
        if len(parts) == 2 and NUMBERS.get(parts[0], 0) in range(20, 100, 10) and 1 <= NUMBERS.get(parts[1], 0) <= 9:
            n = NUMBERS[parts[0]] + NUMBERS[parts[1]]
        elif text in ("a hundred", "one hundred", "hundred", "full", "max", "maximum"):
            n = 100
        else:
            return None
    return n if low <= n <= high else None


def screen(world, text):
    """The monitors `text` can mean, by name, side, place or being the other one."""
    mons = sorted(world.desk["monitors"], key=lambda m: m["x"])
    text = re.sub(r"^(?:the|my) ", "", text)
    text = re.sub(r" (?:screen|monitor|display|one|side)$", "", text)
    if text in ("other", "another", "next", "second") and len(mons) == 2 and (text != "second"):
        return [m for m in mons if not m["focused"]]
    if text in ("other", "another", "next"):
        return [m for m in mons if not m["focused"]]
    if text in ("this", "current", "same"):
        return [m for m in mons if m["focused"]]
    if text in ("left", "right"):
        return [mons[0] if text == "left" else mons[-1]] if len(mons) > 1 else []
    if text in ("middle", "center") and len(mons) == 3:
        return [mons[1]]
    if text in ("laptop", "built in", "laptop's", "small"):
        return [m for m in mons if m["internal"]]
    if text in ("external", "big", "main", "large", "bigger"):
        return [m for m in mons if not m["internal"]] if any(m["internal"] for m in mons) else []
    text = re.sub(r"^(?:screen|monitor|display|number) ", "", text)
    n = ORDINALS.get(text) or number(text)
    if n:
        return [m for m in mons if m["ordinal"] == n]
    return [m for m in mons if deskmod.norm(m["name"]) == deskmod.norm(text)]


def screen_say(world, mon):
    if len(world.desk["monitors"]) < 2:
        return ""
    if mon["internal"]:
        return "laptop screen"
    xs = sorted(m["x"] for m in world.desk["monitors"])
    return "left screen" if mon["x"] == xs[0] else "right screen" if mon["x"] == xs[-1] else mon["name"]


def entry_of(world, client):
    return next((a for a in world.apps if deskmod.window_matches(a, client)), None)


def app_say(world, client):
    entry = entry_of(world, client)
    name = (entry or {}).get("name") or client["class"].split(".")[-1].replace("-", " ").strip().title()
    return re.sub(r"[^\w .&+'-]", "", name)[:32] or "That window"


def window_say(world, client):
    mon = deskmod.monitor(world.desk, client["monitor"])
    n = client["workspace"] - mon["base"] if mon else client["workspace"]
    where = f"workspace {n}" if client["workspace"] > 0 else "hidden"
    side = screen_say(world, mon) if mon else ""
    return f"{app_say(world, client)}, {where}" + (f", {side}" if side else "")


def tidy(text):
    return re.sub(r"^(?:my|the|a|an|that|this|our) |(?: (?:window|app|application|program|tab|please))+$", "", re.sub(r"^(?:back )?(?:to )?", "", text)).strip()


def names(entry):
    label = " ".join(re.findall(r"[a-z0-9]+", (entry.get("name") or "").lower()))
    return set(deskmod.entry_keys(entry)), label


def strength(query, entry):
    keys, label = names(entry)
    want = deskmod.norm(query)
    if want in keys:
        return 1.0
    words, have = query.split(), label.split()
    if words and all(w in have for w in words):
        return 0.9
    if len(want) >= 4 and (any(k.startswith(want) for k in keys) or label.replace(" ", "").startswith(want)):
        return 0.85
    best = max((difflib.SequenceMatcher(None, want, k).ratio() for k in keys), default=0)
    return 0.6 if best >= 0.8 and len(want) >= 4 else 0


def family(query):
    return KIND_WORDS.get(query)


def in_family(kind, keys):
    return bool(KINDS[kind][1] & {k for k in keys})


def open_windows(world, query):
    """(strength, windows) of the open app that `query` names best."""
    kind = family(query)
    scored = []
    for c in world.windows:
        known = entry_of(world, c)
        entry = known or {"id": c["class"], "name": c["class"].split(".")[-1]}
        s = strength(query, entry)
        if not known and s < 1:
            s *= 0.95
        if kind and in_family(kind, names(entry)[0] | {deskmod.norm(c["class"])}):
            s = max(s, 0.95)
        if s:
            scored.append((s, c))
    top = max((s for s, _ in scored), default=0)
    hits = [c for s, c in scored if s == top]
    return top, sorted(hits, key=lambda c: (c["workspace"], c["address"]))


def installed(world, query):
    kind = family(query)
    scored = {}
    for a in world.apps:
        s = strength(query, a)
        if kind and in_family(kind, names(a)[0]):
            s = max(s, 0.95)
        if s:
            label = a["name"].lower()
            if label not in scored or len(a["id"]) < len(scored[label][1]["id"]):
                scored[label] = (max(s, scored.get(label, (0,))[0]), a)
    top = max((s for s, _ in scored.values()), default=0)
    hits = [a for s, a in scored.values() if s == top]
    if kind and len(hits) > 1:
        chosen = [a for a in hits if a["id"] == world.defaults.get(kind)]
        hits = chosen or hits
    return top, sorted(hits, key=lambda a: a["name"])


def ask(say, options):
    return Reading("ask", say=say, options=tuple(options[:5]))


def focus_window(world, c, say=None):
    return do(say or f"{app_say(world, c)}.", step("window.focus", window=c["address"]))


def reach(world, query, fresh=False, opening=False):
    """Go to, or open, the app `query` names; None when nothing has that name."""
    query = tidy(query)
    if not query or len(query) > 40:
        return None
    top, hits = (0, []) if fresh else open_windows(world, query)
    inst_top, inst = installed(world, query)
    if hits and top >= 0.85 and top + 0.04 >= (inst_top if inst_top > 0.9 else 0):
        away = [c for c in hits if c["address"] != world.desk["focus"]["window"]]
        if len(hits) == 1:
            return focus_window(world, hits[0])
        if len(away) == 1 and len(hits) == 2 and not opening and world.window in hits:
            return focus_window(world, away[0])
        return ask("Which one?", [replace(focus_window(world, c), words=window_say(world, c)) for c in hits])
    if inst and inst_top >= 0.85:
        def opened(a):
            return replace(do(f"Opening {a['name']}.", step("app.open", app=a["id"])), words=a["name"])
        if len(inst) > 1:
            return ask("Open which one?", [opened(a) for a in inst])
        if opening or fresh:
            return opened(inst[0])
        return ask(f"{inst[0]['name']} isn't open. Open it?", [replace(opened(inst[0]), words="Open it")])
    if hits:
        return ask("Did you mean this one?", [replace(focus_window(world, c), words=window_say(world, c)) for c in hits])
    if inst:
        return ask("Did you mean this one?", [replace(do(f"Opening {a['name']}.", step("app.open", app=a["id"])), words="Open " + a["name"]) for a in inst[:3]])
    want = query.split()
    titled = [c for c in world.windows if all(w in re.findall(r"[a-z0-9]+", c["title"]["text"].lower()) for w in want) and len(query) >= 4]
    if titled:
        return ask("Did you mean this one?", [replace(focus_window(world, c), words=window_say(world, c)) for c in titled])
    return None


def subject(world, text):
    """The window a sentence is about: the one in front, or the named app's. A Reading when it must ask."""
    if text is None or re.fullmatch(THIS, text):
        c = world.window
        return (c, None) if c else (None, Reading("no", say="No window is in front."))
    top, hits = open_windows(world, tidy(text))
    if not hits or top < 0.85:
        return None, None
    if len(hits) > 1:
        front = [c for c in hits if c["address"] == world.desk["focus"]["window"]]
        if not front:
            return None, hits
        hits = front
    return hits[0], None


def about(world, text, build):
    c, other = subject(world, text)
    if isinstance(other, list):
        return ask("Which one?", [replace(build(c), words=window_say(world, c)) for c in other])
    return other if other else build(c) if c else None


def workspace_step(world, n, mon=None, win=None):
    args = {"workspace": n, "monitor": (mon or {}).get("name") or "focused"}
    return step("workspace.go", **args)


def go_workspace(world, n, mon=None):
    side = f", {screen_say(world, mon)}" if mon and screen_say(world, mon) else ""
    return do(f"Workspace {n}{side}.", workspace_step(world, n, mon))


@rule("[<go>|on|at|to|get to|move me to] [the] (workspace|desktop|space|desk) [number] {n} [on [the] {screen}]", "[<go>|to] [the] {o} (workspace|desktop|space|desk)", "<go> number {n}", weight=2)
def _workspace(w, n=None, o=None, screen_=None):
    at = ORDINALS.get(o) if o else number(n)
    if not at:
        return None
    if screen_ is None:
        return go_workspace(w, at)
    hits = screen(w, screen_)
    return go_workspace(w, at, hits[0]) if len(hits) == 1 else None


@rule("[<go>] [the|my] {screen} (workspace|desktop|space) [number] {n}", "[on] [the|my] {screen} [show|go to|bring up|put up|open] (workspace|desktop|space) [number] {n}",
      "put [the|my] {screen} on (workspace|desktop|space) [number] {n}", "(send|move|take|switch) [the|my] {screen} to (workspace|desktop|space) [number] {n}")
def _screen_workspace(w, screen_, n):
    at, hits = number(n), screen(w, screen_)
    return go_workspace(w, at, hits[0]) if at and len(hits) == 1 and re.search(r"screen|monitor|display|laptop|external", screen_) else None


@rule("[<go>|go] [the] next (workspace|desktop|space|desk)", "[go|move|one] (workspace|desktop|space|desk) (right|forward|over)", "[go] forward (one|a) (workspace|desktop|space|desk)", weight=3)
def _next(w):
    mon = next(m for m in w.desk["monitors"] if m["focused"])
    return go_workspace(w, min(10, mon["workspace_n"] + 1)) if mon["workspace_n"] < 10 else Reading("no", say="This is the last workspace.")


@rule("[<go>|go] [the] previous (workspace|desktop|space|desk)", "(go|move) [back] one (workspace|desktop|space|desk) [back|left]", "[go] back (one|a) (workspace|desktop|space|desk)", weight=3)
def _previous(w):
    mon = next(m for m in w.desk["monitors"] if m["focused"])
    return go_workspace(w, mon["workspace_n"] - 1) if mon["workspace_n"] > 1 else Reading("no", say="This is the first workspace.")


@rule("[<go>|go back to|back to|jump back to] [the|my] last (workspace|desktop|space)", "[<go>|go] back to the (workspace|desktop|space) i was on", weight=3)
def _last(w):
    return do("Last workspace.", step("workspace.back"))


@rule("[<go>|look at|look on|focus on] [the|my] {screen}", "[<go>] (screen|monitor|display) {n}")
def _screen(w, screen_=None, n=None):
    if n is None and not re.search(r"screen|monitor|display|laptop$|external$", screen_):
        return None
    hits = screen(w, screen_ if n is None else f"screen {n}")
    if len(hits) != 1:
        return None
    return do(f"{screen_say(w, hits[0]).capitalize() or 'This screen'}.", step("monitor.focus", monitor=hits[0]["name"]))


@rule("<go> [the|my] {app}", "(back to|where is) my {app}", "[can] i (need|want) [the|my|a|an] {app}", "[<go>] {app} window")
def _app(w, app):
    return reach(w, app)


@rule("(open|launch|start|fire up|run|open up|load|start up|boot up) [the|my|a|an|up] {app}", weight=2)
def _open(w, app):
    return reach(w, app, opening=True)


@rule("[open|launch|start|get me|give me|i need|i want|make] [a|an|another] (new|fresh|another|second) {app} [window]", "(open|launch|start) another {app}", weight=2)
def _fresh(w, app):
    return reach(w, app, fresh=True, opening=True) if tidy(app) not in ("workspace", "desktop", "timer", "tab") else None


def moved(w, what, say, *steps_of):
    def build(c):
        return do(f"{app_say(w, c)} {say}.", *[make(c) for make in steps_of])
    return about(w, what, build)


@rule("<move> {what} [over|on|onto|to|into|in|across] [to|onto|on] [the] (workspace|desktop|space|desk) [number] {n}", "<move> {what} [over] (to|onto|on) [number] {n}",
      "(i want|i need) {what} on (workspace|desktop|space) [number] {n}", weight=3)
def _move_workspace(w, what, n):
    at = number(n)
    if not at:
        return None
    return moved(w, what, f"is on workspace {at}", lambda c: step("window.move_to_workspace", window=c["address"], workspace=at, monitor=c["monitor"]))


@rule("<move> {what} [over|on|onto|to|across] [to|onto|on] [the] {o} (workspace|desktop|space|desk)", weight=3)
def _move_ordinal(w, what, o):
    return _move_workspace(w, what, str(ORDINALS[o])) if o in ORDINALS else None


@rule("<move> {what} [over|across] (to|on|onto) [the|my] {screen}", "{what} should be on [the|my] {screen}", "(i want|i need) {what} on [the|my] {screen}", weight=2)
def _move_screen(w, what, screen_):
    if not re.search(r"screen|monitor|display|laptop$|external$|side$|left$|right$|other one$", screen_):
        return None
    hits = screen(w, screen_)
    if len(hits) != 1:
        return None
    side = screen_say(w, hits[0]) or "that screen"
    c, _ = subject(w, what)
    if c and c["monitor"] == hits[0]["name"]:
        return Reading("no", say="It's already there.")
    return moved(w, what, f"is on the {side}", lambda c: step("window.move_to_monitor", window=c["address"], monitor=hits[0]["name"]))


@rule("[make|put|set|turn|blow|show|have] {what} [go|in|into|to|up to|up|a] (fullscreen|full size)", "(fullscreen|maximize|blow up|enlarge|expand) [{what}]", "[go|make it] fullscreen",
      "(make|have|let|blow) {what} [up] [to] (fill|take|cover|use|take up) [up] [the] (whole|entire|full) [of the] <screens>", "(make|have|let|blow) {what} [up] [to] (fill|cover|take over) [up] [the] <screens>", weight=2)
def _full(w, what=None):
    return about(w, what, lambda c: do(f"{app_say(w, c)}, full screen.", step("window.fullscreen", window=c["address"], state="on")))


@rule("(exit|leave|end|get out of|stop|turn off|come out of|no more) fullscreen", "make {what} (normal|smaller|small) [again]", "[make|put] {what} back to [the] normal [size]", weight=2)
def _unfull(w, what=None):
    return about(w, what, lambda c: do("Back to normal.", step("window.fullscreen", window=c["address"], state="off")))


@rule("(float|pop out|undock|untile) [{what}]", "(make|let|have) {what} float", "make {what} floating", weight=2)
def _float(w, what=None):
    return about(w, what, lambda c: do(f"{app_say(w, c)} floats.", step("window.float", window=c["address"], state="on")))


@rule("(tile|unfloat|dock) [{what}]", "(stop floating|put back in the tiles) [{what}]", "make {what} tiled", weight=2)
def _tile(w, what=None):
    return about(w, what, lambda c: do(f"{app_say(w, c)} is tiled.", step("window.float", window=c["address"], state="off")))


@rule("center [{what}]", "(put|move) {what} in the (middle|center) [of the screen]", weight=2)
def _center(w, what=None):
    return about(w, what, lambda c: do(f"{app_say(w, c)}, centered.", step("window.center", window=c["address"])) if c["floating"]
                 else Reading("no", say="It isn't floating. Say “float this” first."))


@rule("[<go>|show me|show|open|pull down|bring down|let me see|see|check] [the|my|all my|me my] {panel} [panel|menu|list]", weight=1)
def _panel(w, panel):
    name = PANELS.get(panel)
    return do(PANEL_SAY.get(name, f"{panel.capitalize()}."), step("panel.open", panel=name)) if name else None


@rule("[<go>|change] [the|my] {page} (settings|preferences|options)", "[<go>] settings for [the|my] {page}", "[<go>] settings [and] {page}", weight=2)
def _page(w, page):
    name = PAGES.get(page)
    return do(f"{page.capitalize()} settings.", step("panel.open", panel="settings", page=name)) if name else None


@rule("[<go>] [the|my] settings [app|page]", weight=3)
def _settings(w):
    return do("Settings.", step("panel.open", panel="settings"))


@rule("(connect to|join) [the|a] wifi", weight=2)
def _wifi(w):
    return _page(w, "wifi")


@rule("(close|hide|dismiss|shut) [the|this|that] (panel|menu|popup|island|launcher|settings|notifications)", weight=5)
def _close_panel(w):
    return do("Closed.", step("panel.close"))


@rule("lock", "lock [up] [the|my|this] (screen|computer|laptop|machine|pc|desktop|session|it)", "(i am|we are) (stepping away|heading out|leaving|going out|off) lock (it|up|the screen|the machine|the computer)", weight=3)
def _lock(w):
    return do("Locking.", step("session.lock"))


def level(w, delta, say):
    v = w.volume
    if not v:
        return Reading("no", say="No sound output here.")
    to = max(0, min(100, v["level"] + delta))
    return do(f"Volume {to}%.", step("volume.step", delta=delta))


LOUD = "[the|my] (volume|sound|audio|music|speakers|it|this|that)"


@rule("[make <this>|a bit|a little|a lot] louder [please]", f"(turn|crank|bump) {LOUD} up [a bit|a little|a notch|some|more]", f"turn up {LOUD} [a bit|a little|a notch|some]", "volume up", f"(raise|increase|boost) {LOUD} [a bit|a little]",
      "(it is|this is|that is|the music is|the volume is) (too|so|very|a bit|really) (quiet|low|soft)", "i can not hear [it|this|that|anything|a thing]", "i can (barely|hardly) hear [it|this|that|anything]", weight=2)
def _louder(w):
    return level(w, 10, "up")


@rule("[make <this>|a bit|a little|a lot] (quieter|softer) [please]", f"(turn|bring) {LOUD} down [a bit|a little|a notch|some|more]", f"turn down {LOUD} [a bit|a little|a notch|some]", "volume down", f"(lower|decrease|reduce) {LOUD} [a bit|a little]",
      "(it is|this is|that is|the music is|the volume is) (too|so|very|a bit|really|way too) (loud|noisy)", "too loud", weight=2)
def _quieter(w):
    return level(w, -10, "down")


@rule("[set|turn|put|bring|change|make] [the|my] (volume|sound|audio|music) [up|down] [to|at] {n} [percent]", "[turn|set|put] (it|the volume|volume|the sound) (up|down) to {n} [percent]", "{n} percent volume", "volume {n} [percent]", weight=2)
def _volume(w, n):
    at = number(n, 0, 100)
    if at is None:
        at = {"half": 50, "halfway": 50, "a quarter": 25, "quarter": 25}.get(n)
    if at is None or n in SOUNDS:
        return None
    return do(f"Volume {at}%.", step("volume.set", level=at))


@rule("(half|50) volume", "[set|put|turn] [the] volume [to|at] half", weight=4)
def _half(w):
    return do("Volume 50%.", step("volume.set", level=50))


@rule("(max|full|maximum) volume", "[turn|set] [the] volume [all the way|right] (up all the way|to max|to maximum|to full)", weight=4)
def _max(w):
    return do("Volume 100%.", step("volume.set", level=100))


@rule("(mute|silence) [the|my|all] [volume|sound|audio|speakers|music|it|everything|this]", "(turn|switch|shut|cut) [the] (sound|audio|volume|speakers) off", "(turn|switch|shut) off [the] (sound|audio|volume|speakers)", "no sound", weight=2)
def _mute(w):
    return do("Muted.", step("volume.mute", state="on"))


@rule("unmute [the|my] [volume|sound|audio|speakers|music|it|everything]", "(turn|switch|put|bring) [the] (sound|audio|volume|speakers) back on", "(turn|switch) [the] (sound|audio) on", "[bring|get] [the] sound back", weight=3)
def _unmute(w):
    return do("Sound on.", step("volume.mute", state="off"))


@rule("(pause|stop|halt|hold) [the|my|this|that] <tunes> [for a (second|bit|minute|moment)]", "pause", "pause (it|this|that) [for a (second|bit|minute|moment)]", weight=3)
def _pause(w):
    return do("Paused.", step("media.control", command="pause"))


@rule("(play|resume|continue|unpause|start|carry on with|keep playing|go on with) [the|my|some|this|that] <tunes>", "(play|resume|unpause|keep playing|carry on playing)", weight=3)
def _play(w):
    return do("Playing.", step("media.control", command="play"))


@rule("(skip|next|skip to the next|play the next|go to the next|play another|another|next please) [the|this|that] <song>", "skip [it|this|that]", "[<go>|play] [the] next <song>",
      "(play|put on) something else", "i do not like this <song>", "(skip|next) <song> please", weight=4)
def _skip(w):
    return do("Next track.", step("media.control", command="next"))


@rule("[play|go to|go back to|back to|put on|play me] [the|that] (previous|last) <song> [again]", "go back (a|one) <song>", weight=4)
def _back(w):
    return do("Previous track.", step("media.control", command="previous"))


@rule("[turn on|turn|switch on|enable|start|set|go on|put on|put me on|go to] dnd [on]", "(stop bothering|do not bother|do not interrupt|stop interrupting) me [for a while|for a bit|now]", "(silence|mute|hold|stop|pause|block|snooze|turn off|no more) [the|my|all|all my|any] (notifications|alerts|pings) [for a while|for a bit|for now]",
      "do not let [my|the|any] (notifications|alerts|messages|pings) (bother|disturb|interrupt) me [for a while|for a bit|now]", "i need (to focus|quiet|some quiet)", "[turn on|start] focus mode", weight=4)
def _hold(w):
    return do("Do not disturb is on.", step("notify.hold", state="on"))


@rule("(turn off|switch off|disable|stop|end|leave|exit|cancel) dnd", "turn dnd off", "(let|allow) [my|the] notifications [through|in|again|back] [again]", "(let|allow) [my|the] notifications (through|in) [again]", "(unmute|unblock|resume|turn on|bring back|turn back on|allow) [my|the] (notifications|alerts|pings) [again]",
      "turn [my|the] (notifications|alerts) back on", weight=5)
def _unhold(w):
    return do("Notifications are back.", step("notify.hold", state="off"))


@rule("[switch to|go|turn on|use|change to|make it|make everything|set] [the] dark [mode|theme|colors] [on]", "make (it|everything|the screen|the desktop) dark", weight=3)
def _dark(w):
    return do("Dark.", step("look.appearance", mode="dark"))


@rule("[switch to|go|turn on|use|change to|make it|make everything|set] [the] light [mode|theme|colors] [on]", "make (it|everything|the screen|the desktop) light", "turn off [the] dark mode", weight=3)
def _light(w):
    return do("Light.", step("look.appearance", mode="light"))


@rule("(keep|leave) [the|my] (screen|computer|laptop|display|machine) (awake|on|up) [for now]", "(keep it awake|stay awake|do not sleep|do not go to sleep|caffeine|caffeine on|turn on caffeine|do not let (it|the screen) sleep)", "do not let [the|my] (screen|computer|laptop) (sleep|go to sleep|turn off)", weight=5)
def _awake(w):
    return do("Staying awake.", step("awake.hold", state="on"))


@rule("(let [the|my] (screen|computer|laptop) sleep|let it sleep|caffeine off|turn off caffeine|you can sleep [now]|stop keeping (it|the screen) awake)", weight=5)
def _asleep(w):
    return do("It can sleep again.", step("awake.hold", state="off"))


UNITS = {"second": 1, "seconds": 1, "minute": 60, "minutes": 60, "min": 60, "mins": 60, "hour": 3600, "hours": 3600}


@rule("[set|start|make|give me|put on|run] [me] [a|an|the] {n} (minute|minutes|min|mins) timer", "[set|start|make|give me|put on] [me] [a|the] timer [for|of|to] {n} {unit}", "(wake|ping|tell|remind|alert) me in {n} {unit}", weight=3)
def _timer(w, n, unit="minutes"):
    if unit not in UNITS:
        return None
    if n in ("half an", "half a") or n == "half":
        count, seconds = 0.5, int(UNITS[unit] * 0.5)
    else:
        n = {"a": "one", "an": "one", "a couple of": "two"}.get(n, n)
        count = number(n, 1, 600)
        seconds = (count or 0) * UNITS[unit]
    if not 5 <= seconds <= 86400:
        return None
    minutes = seconds // 60
    span = f"{seconds} seconds" if seconds < 60 else f"{minutes // 60} hour{'s' if minutes >= 120 else ''}" if seconds % 3600 == 0 else f"{minutes} minute{'s' if minutes > 1 else ''}"
    return do(f"Timer set, {span}.", step("timer.start", seconds=seconds))


@rule("take me (back to|to) where i was", "(go|get|come|put me|bring me|take me) back [to where i was|here|there] [a second ago|before|earlier]", "[go] back where i was", "where was i", weight=4)
def _origin(w):
    return Reading("back")


@rule("(take me|go|bring me|jump|get me) (to|to the) (agent|one|window) (that|who|which) (needs|is waiting for|is asking for|wants) me", "(go to|show me) what needs me", "take me there [please]", "attend [to it]", weight=6)
def _agent_go(w):
    return do("Here it is.", step("agent.go"))


@rule("[<go>|show me|what are] [all] [my|the] agents [doing] [panel|list]", weight=4)
def _agents_panel(w):
    return do("Your agents.", step("panel.open", panel="agents"))


def tell(topic, *patterns, weight=4):
    rule(*patterns, weight=weight)(lambda w: Reading("tell", topic=topic))


tell("agents", "(which|what) (agents|agent|one|ones) (need|needs|want|wants) (me|help|attention|input|my attention)", "[are|is] [any|any of|one of] [my|the] agents (stuck|waiting|blocked|done|finished) [on me|for me]",
     "(do|does) (any|any of my|my|the|any of the) (agents|agent) need (me|help|anything|attention)", "who needs me", "how are [my|the] agents [doing|getting on|going]", "what are [my|the] agents (doing|up to|working on)", "[agent|agents] status",
     "is (anyone|anything|anybody) waiting [for|on] me", "what needs me", "(check|check on) [my|the] agents", weight=7)
tell("notifications", "what did i miss", "(did|have) i (miss|missed|get) (anything|something|any messages|any notifications)", "(do i have|are there|any|have i got) [any] [new|unread] (notifications|messages|alerts) [for me]", "(read|read out|read me|tell me) [my|the|out my] [new|latest|last|unread] (notifications|notification|messages|alerts)",
     "what [are|were] [my|the] [new|latest|last] (notifications|alerts)", "(what is|is there anything) new", "what was that [notification|sound|alert]", weight=7)
tell("song", "what [song|track|music|tune] is (this|that|playing|on) [song|now|right now]", "what is [this|that] (song|track|playing|music) [called]", "what is playing [now]", "who (is this|sings this|is singing|is playing) [by]", "what [song|track] is playing", "what is the name of this <song>", weight=7)
tell("volume", "what is [my|the] volume [at|on|level]", "how loud is it", "what volume [is it|am i|are we] [at|on]", "is (it|the sound) muted", weight=7)
tell("time", "what time is it", "what is the time", "[tell me] the time", "do you have the time", weight=7)
tell("date", "what (day|date) is it [today]", "what is (today|the date|today's date|the day) [today]", "what day is [it] today", weight=7)
tell("open", "(what is|what do i have|what have i got|what apps are|which apps are|what windows are|which windows are|what is all) (open|running) [right] [now]", "(list|show me) [my|the|all] [open] (windows|apps)", "what can you see", weight=7)
tell("where", "(where am i|which workspace is this|which workspace am i on|what workspace is this|what workspace am i on)", weight=7)
tell("timers", "(how long|how much time) [is] [left] [on] [the|my] [timer] [left|have i got]", "(what|any) timers [are] [running]", "how much is left on [the|my] timer", weight=7)
tell("battery", "(how much battery|what is my battery|how is [the|my] battery|battery) [do i have] [left|at|level|doing]", weight=7)
tell("help", "what can (i|you) (say|do|ask) [here|to you|for you|for me]", "help [me]", "(show|give) me [the|some] (commands|examples)", "what (commands|things) (can i say|are there|do you know)", "how does this work", weight=7)
tell("status", "(status|what are you doing|where were we|what are you watching)", weight=7)


@rule("(tell me|let me know|ping me|notify me|say something) when (an|one of my|any|the|my|my next|one) (agent|agents) (finishes|finish|is done|are done|is finished|needs me|need me|stops)", "watch my agents", weight=8)
def _watch_agents(w):
    return Reading("watch", topic="agents")


@rule("(undo|undo that|undo it|undo this|take that back|put it back|put that back|put them back|reverse that|revert that|go back on that|change it back|undo the last thing|undo what you did|never mind undo that|wrong undo that|that was wrong|that is wrong|not that)", weight=9)
def _undo(w):
    return Reading("undo")


@rule("(do that again|do it again|again|once more|one more time|same again|repeat that|repeat|do the same again|and again|more|a bit more|do that one more time)", weight=9)
def _again(w):
    return Reading("again")


SEE = {
    "what's the error": ["(what is|what was) (this|that|the|my) (error|problem|failure|issue) [message] [here|about|saying]", "what (went|goes|has gone|is|was) wrong [here|with this|with it|there]", "(why did|why has) (this|it|that) (fail|failed|break|crash|crashed) [here]",
                         "(read|read me|read out|show me|tell me) [me] (the|this|that) (error|error message|problem|failure)", "what (failed|broke|happened) [here]", "what does (this|the|that) error (say|mean)", "what is (this|that|the) (red|warning) [text] [here]"],
    "explain this error": ["explain (this|the|that|it) [error|failure|problem] [to me]", "what does (this|that|the) error mean", "why (is|am i seeing|do i get|did i get) (this|that|the|this not working) [error]", "how do i fix (this|that|it) [error]"],
    "read this window": ["read (this|it|that|the screen|the window|this window|this page|the page|this screen|what is on screen|this to me|it to me)", "(what does|what do) (this|the|that) (window|page|screen|say) [say] [here]", "what is on [the|my|this] (screen|window|page)", "what is (this|this window|this page) [about|saying|showing]",
                         "what am i looking at", "(summarize|sum up) (this|the) (window|page|screen)"],
    "what changed": ["what (changed|is different|is new) [here|on screen|in this window]"],
}
for topic, patterns in SEE.items():
    rule(*patterns, weight=6)(lambda w, topic=topic: Reading("see", query=topic))


@rule("(where is|point at|point to|show me|find|highlight|locate|where do i find) [the|a] {what} (button|link|field|tab|checkbox|menu|control|option|box|switch)", weight=6)
def _where(w, what):
    return Reading("see", query="point at " + what)


@rule("(show me|tell me) where (to|i can|i should|do i) {what}", "(where|how) (do|can|should|would) i {what}", weight=3)
def _where_to(w, what):
    return Reading("point", query=what)


@rule("(point at|point to|highlight|locate) [the] {what}", weight=1)
def _point(w, what):
    return Reading("see", query="point at " + what)


@rule("(press|click|push|hit|tap|click on|select|choose|activate|tick) [the|on|on the] {what} [button|link|tab|checkbox|option|one]", weight=1)
def _press(w, what):
    return Reading("press", query=what)


def keys(names_):
    return {("screen_" if k == "screen" else k): v for k, v in names_.items() if v is not None}


def plain(text):
    text = " ".join(str(text or "").lower().split())
    for pattern, new in SPELL:
        text = pattern.sub(new, text)
    return text.strip(" .'-")


def spoken(text):
    text = " ".join(FILLER.sub(" ", text).split())
    for _ in range(3):
        cut = TAIL.sub("", LEAD.sub("", text + " ").strip())
        if cut == text:
            break
        text = cut
    return text


def whole(text, world):
    """Every rule that explains all of `text`, best first; the same answer once."""
    found = []
    for i, (regex, weight, fn, _) in enumerate(PATTERNS):
        m = regex.fullmatch(" " + text)
        if not m:
            continue
        got = fn(world, **keys(m.groupdict()))
        if got:
            slots = sum(len(v.split()) for v in m.groupdict().values() if v)
            found.append((weight * 2 - slots * 3 + len(text.split()), -i, got))
    found.sort(key=lambda f: (-f[0], -f[1]))
    out = []
    for score, _, got in found:
        if all((got.kind, got.steps, got.query, got.topic) != (g.kind, g.steps, g.query, g.topic) for _, g in out):
            out.append((score, got))
    return out


def settle(found):
    if not found:
        return None
    top, best = found[0]
    close = [r for s, r in found if top - s < 1 and r.kind == "do"]
    if best.kind == "do" and len(close) > 1:
        return ask("Which one?", [replace(r, words=r.words or r.say.rstrip(".")) for r in close])
    return best


def one(text, world):
    return settle(whole(text, world))


def refused(text):
    return next((Reading("no", say=say) for regex, say in REFUSALS if regex.fullmatch(text)), None)


JOIN = re.compile(r" (?:and then|then|after that|and after that|and also|and|plus) ")


def chain(text, world):
    cuts = list(JOIN.finditer(text))
    for cut in cuts:
        first = one(spoken(text[:cut.start()]), world)
        if not first or first.kind != "do":
            continue
        rest = spoken(text[cut.end():])
        second = one(rest, world) or chain(rest, world)
        if second and second.kind == "do":
            return Reading("do", say=f"{first.say} {second.say}", steps=first.steps + second.steps)
        if cut is cuts[-1]:
            return Reading("none", say=f"I got “{spoken(text[:cut.start()])}”, not the rest. Nothing changed.")
    return None


def corrected(text, world):
    cuts = list(FIXED.finditer(text)) or list(re.finditer(r"\b(?:uh|um|no|wait|er)\b", text))
    if not cuts or cuts[-1].start() == 0:
        return None
    left, right = spoken(text[:cuts[-1].start()].strip()), spoken(text[cuts[-1].end():].strip())
    if not right:
        return None
    got = one(right, world)
    if got and got.kind in ("do", "ask", "tell", "see", "stop", "undo"):
        return got
    words = left.split()
    for keep in range(len(words) - 1, 0, -1):
        got = one(" ".join(words[:keep]) + " " + right, world)
        if got and got.kind == "do":
            return got
    return None


@functools.cache
def vocabulary():
    words = set()
    for _, _, _, text in PATTERNS:
        words.update(re.findall(r"[a-z']+", re.sub(r"\{\w+\}", " ", text)))
    for table in (PAGES, PANELS, KIND_WORDS, NUMBERS, ORDINALS, SOUNDS, UNITS):
        for name in table:
            words.update(name.split())
    return frozenset(words | {"left", "right", "laptop", "external", "other", "half"})


def nearly(text, world):
    """One near-miss spelling mended, or one unknown word left out; whatever it gives is only a question."""
    known = vocabulary() | {w for a in world.apps for w in names(a)[1].split()} | {w for c in world.windows for w in re.findall(r"[a-z0-9]+", c["class"].lower())}
    words = text.split()
    odd = [i for i, word in enumerate(words) if word not in known and not word.isdigit()]
    if not 0 < len(odd) <= 2 or len(words) > 12:
        return None
    mended, dropped = list(words), 0
    for i in odd:
        close = difflib.get_close_matches(words[i], known, 1, 0.75) if len(words[i]) > 3 else []
        if close:
            mended[i] = close[0]
        else:
            mended[i], dropped = "", dropped + 1
    if dropped > 1 or (dropped and len(words) < 4):
        return None
    got = one(" ".join(w for w in mended if w), world)
    if not got or got.kind not in ("do", "tell", "see"):
        return None
    if got.kind != "do":
        return got if not dropped else None
    return ask("Did you mean this?", [replace(got, words=got.words or guess(got))])


def guess(reading):
    return reading.say.rstrip(".") or "Yes"


LIGHT = frozenset("""a an the to of for in at on onto over into can could please will would you me my i we it is be ok okay so now just like bit little some here there with and then right hey want need let
get got have go going do does thing one also back us as by much quite really too very maybe actually well way use these those are yes yeah only itself kind second sec moment minute this that window app
should make made put give show see take bring pull come ahead try again computer up down out off first properly completely while more few notch am not no all any everything anything something""".split())
MOVES = frozenset("move send put throw chuck shove push shift toss stick drag fling kick drop bump place park belongs goes belong carry have want".split())
GOES = frozenset("go switch jump focus hop head look change visit swap flip open take bring get show following move see land".split())
OPENS = frozenset("open launch start fire bring pull show see need load run boot check switch jump go focus want front back look where up get to find give let view pop today".split())
LOUDNESS = frozenset("volume sound audio speakers speaker loudness".split())
TUNE = frozenset("music song track playback playing video tunes tune playlist".split())
PINGS = frozenset("notifications notification pings ping alerts interruptions popups popup messages".split())
PLACES = frozenset("workspace desktop space desk".split())
TUBES = frozenset("screen monitor display".split())
KINDS_OF = [
    ("next workspace", ({"next", "following", "forward", "after"}, PLACES), GOES),
    ("previous workspace", ({"previous", "prior", "before", "backward", "backwards"}, PLACES), GOES),
    ("last workspace", ({"last", "was", "came", "earlier"}, PLACES), GOES),
    ("next track", ({"next", "skip", "another", "different"}, TUNE), {"play", "change", "ahead"}),
    ("next track", ({"skip"},), {"ahead", "past", "next"}),
    ("previous track", ({"previous", "last", "before", "earlier", "back", "rewind"}, TUNE), {"play", "replay", "again", "go"}),
    ("pause", ({"pause", "stop", "halt", "hold", "cut"}, TUNE), {"for"}),
    ("play", ({"play", "resume", "unpause", "continue", "carry", "start"}, TUNE), {"again", "back"}),
    ("volume up", ({"louder", "boost", "crank"},), LOUDNESS | {"raise", "increase", "enough", "higher", "music"}),
    ("volume up", ({"raise", "increase", "crank", "up", "higher", "more", "bump", "boost"}, LOUDNESS), {"turn"}),
    ("volume up", ({"quiet", "low", "soft", "faint"}, LOUDNESS | {"too", "so"}), {"it", "way", "is"}),
    ("volume down", ({"quieter", "softer", "loud", "loudly", "blasting"},), LOUDNESS | {"noise", "ears", "lower", "music"}),
    ("volume down", ({"lower", "decrease", "reduce", "down", "less", "drop"}, LOUDNESS), {"turn", "bring"}),
    ("mute", ({"mute", "silence", "shush", "hush"},), LOUDNESS | {"kill", "off", "speakers"}),
    ("mute", ({"kill", "off", "cut", "no", "shut", "stop"}, LOUDNESS), {"turn", "switch"}),
    ("unmute", ({"unmute", "unsilence"},), LOUDNESS | {"turn"}),
    ("unmute", ({"back", "restore"}, {"on", "restore"}, LOUDNESS), {"turn", "switch"}),
    ("turn on dnd", ({"silence", "mute", "stop", "pause", "block", "no", "more", "hold", "quiet", "without", "not"}, PINGS), {"bother", "bothering", "disturb", "mode", "more"}),
    ("turn off dnd", ({"unmute", "allow", "enable", "back", "resume", "through"}, PINGS), {"turn", "start", "getting", "done", "focusing"}),
    ("turn on dnd", ({"quiet", "focus"}, {"mode", "time"}), {"turn", "enable", "start", "switch"}),
    ("fullscreen", ({"fullscreen", "maximize"},), {"borders", "blow", "expand", "fill", "whole", "entire", "stretch"}),
    ("fullscreen", ({"whole", "entire", "fill", "full"}, TUBES), {"blow", "expand", "stretch", "cover", "occupy"}),
    ("float this", ({"float", "floating", "undock", "loose"},), {"free", "freely", "instead", "rest", "over"}),
    ("tile this", ({"tile", "tiled", "tiling", "unfloat"},), {"dock"}),
    ("center this", ({"center", "middle"},), {"dead", "sit"} | MOVES),
    ("lock the screen", ({"lock", "secure"},), TUBES | {"stepping", "away", "heading", "leaving", "machine", "pc", "laptop", "system", "desktop", "lunch", "coffee", "brb", "afk", "session", "break", "desk", "before", "leave"}),
    ("dark mode", ({"dark", "darker"}, {"mode", "theme", "look", "colors"}), {"switch", "turn", "change"}),
    ("light mode", ({"light", "lighter"}, {"mode", "theme", "look", "colors"}), {"switch", "turn", "change"}),
    ("show notifications", (PINGS, {"show", "see", "check", "open", "new", "unread", "missed", "miss"}), {"what", "did", "are", "list", "panel"}),
    ("open clipboard", ({"clipboard", "copied"}, {"show", "open", "earlier", "before", "history", "recently", "things", "stuff", "see", "clipboard"}), {"what", "did", "list", "previously"}),
    ("open settings", ({"settings", "preferences"},), {"where", "system", "open"}),
    ("open wifi settings", ({"wifi", "wireless"},), {"connect", "networks", "network", "list", "internet", "connection", "settings", "panel", "which", "menu"}),
    ("open bluetooth settings", ({"bluetooth"},), {"devices", "device", "panel", "settings", "connect", "headphones", "menu", "pair"}),
    ("open agents", ({"agents"},), {"doing", "running", "what", "panel", "list", "progress", "check"}),
    ("open usage", ({"usage", "limits", "quota"},), {"tokens", "left", "remaining", "how", "panel", "used", "ai", "credits", "claude", "codex"}),
    ("open system", ({"cpu", "vitals", "memory", "ram", "temperature", "temps", "system"},), {"stats", "load", "usage", "panel", "health", "how", "hot", "machine", "resources", "status", "free", "running", "monitor"}),
    ("open calendar", ({"calendar", "agenda", "schedule"},), {"today", "what", "tomorrow", "look", "events", "day", "week", "panel"}),
    ("open themes", ({"theme", "themes", "wallpaper"}, {"change", "picker", "different", "switch", "pick", "open"}), set()),
    ("open the launcher", ({"launcher"},), {"menu", "search", "open"}), ("open the launcher", ({"menu"}, {"app", "apps"}), {"open"}),
    ("close the panel", ({"close", "hide", "away", "dismiss"}, {"panel", "popup", "menu", "overlay"}), {"go", "out", "way"}),
]
DESK_N = (re.compile(r"\b(?:workspace|desktop|space|desk)(?: number)? (\w+(?: \w+)?)\b()"), re.compile(r"\b()(?:number )?(\w+) (?:workspace|desktop|space|desk)\b"))
SCREEN_AT = re.compile(r"\b(?:the |my )?((?:left|right|other|laptop|external|big|main|middle|first|second|third|small)(?: (?:screen|monitor|display|one|side))?|(?:screen|monitor|display) (?:number )?(?:\w+))\b")


def weigh(words, groups, extra):
    content = [w for w in words if w not in LIGHT or any(w in g for g in groups)]
    if not content or not all(any(w in g for w in words) for g in groups):
        return 0
    known = set().union(*groups) | extra
    return sum(w in known for w in content) / len(content)


def loose_place(text, world):
    """A workspace or a screen named anywhere in the sentence, when every other word is about going or moving."""
    n = mon = None
    rest = text
    for m in (m for regex in DESK_N for m in regex.finditer(text)):
        word = m[1] or m[2]
        n = ORDINALS.get(word.split()[0]) or number(word) or number(word.split()[0])
        if n:
            tail = " ".join(word.split()[1:]) if m[1] and not number(word) else ""
            rest = text[:m.start()] + " " + tail + " " + text[m.end():]
            break
    m = SCREEN_AT.search(rest)
    if m and re.search(r"screen|monitor|display|laptop|external", m[1]):
        hits = screen(world, m[1])
        if len(hits) == 1:
            mon, rest = hits[0], rest[:m.start()] + " " + rest[m.end():]
    if not n and not mon:
        return 0, None
    words = rest.split()
    moving = bool(MOVES & set(words)) and bool({"this", "it", "window", "that"} & set(words)) or bool({"belongs", "belong"} & set(words))
    left = [w for w in words if w not in LIGHT and w not in GOES and not (moving and w in MOVES)]
    if left:
        return (0.7 if len(left) == 1 else 0), one(f"move this to workspace {n}" if moving and n else f"move this to {mon['name'].lower()} screen" if moving else f"workspace {n}" if n else "", world)
    if moving:
        return 1, _move_workspace(world, "this", str(n)) if n else moved(world, "this", f"is on the {screen_say(world, mon) or 'other screen'}", lambda c: step("window.move_to_monitor", window=c["address"], monitor=mon["name"]))
    return 1, go_workspace(world, n, mon) if n else do(f"{screen_say(world, mon).capitalize()}.", step("monitor.focus", monitor=mon["name"]))


def loose_app(text, world):
    """An open or installed app named anywhere, when every other word is about opening."""
    words = text.split()
    for size in (3, 2, 1):
        for i in range(len(words) - size + 1):
            name = " ".join(words[i:i + size])
            if size == 1 and (name in LIGHT or name in OPENS):
                continue
            entry = next((a for a in world.apps if strength(name, a) >= 1), None)
            if not (entry or family(name)):
                continue
            rest = words[:i] + words[i + size:]
            if all(w in LIGHT or w in OPENS for w in rest) and (set(rest) & OPENS or not rest):
                if {"new", "fresh", "another", "more"} & set(rest):
                    return reach(world, name, fresh=True, opening=True)
                return reach(world, name, opening="open" in rest or "launch" in rest or "start" in rest)
    return None


def loosely(text, world):
    """The sentence scored against each kind of command by how many of its meaningful words that explains."""
    words = text.split()
    if len(words) > 14 or NOT.search(text):
        return None
    place, got = loose_place(text, world)
    scored = [(place, got)] if got and got.kind in ("do", "no") else []
    for phrase, groups, extra in KINDS_OF:
        s = weigh(words, groups, extra)
        if s >= 0.6:
            reading = one(phrase, world)
            if reading and all(reading.steps != r.steps for _, r in scored):
                scored.append((s, reading))
    if not scored:
        return loose_app(text, world)
    scored.sort(key=lambda x: -x[0])
    top = scored[0][0]
    close = [r for s, r in scored if top - s < 0.12]
    if top == 1 and len(close) == 1:
        return close[0]
    close = [r for r in close if r.kind == "do"][:3]
    if not close or top < 0.6:
        return None
    return ask("Did you mean this?" if len(close) == 1 else "Which one?", [replace(r, words=r.words or guess(r)) for r in close])


NOT = re.compile(r"\b(?:not|never|without|except|unless|do not|did not)\b")
THEN = re.compile(r"(?:and |but )?(?:then|after that|next|also|plus)\b")
LEAVE = re.compile(r"(?:nah|nope|no|never mind|leave (?:it|that|them)|forget (?:it|that)|do not)\b")


def clauses(words, world):
    """What was asked, when only one part of a sentence with commas asks for something."""
    parts = [p for p in (spoken(re.sub(r"^first ", "", plain(x))) for x in re.split(r"[,.;!?]\s+", words)) if p]
    if any(LEAVE.match(p) for p in parts[1:]):
        return Reading("leave")
    if not 1 < len(parts) <= 3 or any(TALK.search(p) and not one(p, world) for p in parts):
        return None
    got = [one(p, world) or loosely(p, world) for p in parts]
    said = [plain(x) for x in re.split(r"[,.;!?]\s+", words) if plain(x)]
    lost = [raw for raw in said if not (one(spoken(raw), world) or loosely(spoken(raw), world))]
    if any(FIXED.match(raw) or NOT.search(raw) for raw in lost):
        return None
    does = []
    for g in got:
        if g and g.kind == "do" and all(g.steps != d.steps for d in does):
            does.append(g)
    if does and lost and any(THEN.match(raw) for raw in said):
        return Reading("none", say=f"I got “{parts[got.index(does[0])]}”, not the rest. Nothing changed.")
    if len(does) > 1 and all(g and g.kind == "do" for g in got):
        return Reading("do", say=" ".join(g.say for g in does), steps=sum((g.steps for g in does), ()))
    if len(does) == 1 and all(g is None or g.kind in ("do", "tell", "small") for g in got):
        return does[0]
    return None


HINTS = [("workspace", "workspace three"), ("window screen monitor move put send", "put this on the other screen"), ("volume sound loud quiet music song", "turn it down"),
         ("dark light theme look", "dark mode"), ("timer minute minutes remind", "timer for ten minutes"), ("error problem wrong broken fail", "what is this error"),
         ("agent agents claude codex", "which agents need me"), ("notification notifications message messages", "what did I miss"), ("open start launch app", "open the browser"),
         ("click press button", "press Retry")]


def hint(text):
    said = set(text.split())
    best = max(HINTS, key=lambda h: len(said & set(h[0].split())))
    return best[1] if said & set(best[0].split()) else "what can I say"


NEEDS = [(re.compile(r"(?:.* )?(?:to|on|onto) (?:the |a )?(?:workspace|desktop)|(?:workspace|desktop)"), "Which workspace?", "workspace"),
         (re.compile(r"(?:set|start|make) (?:me )?(?:a |the )?timer|timer"), "For how long?", "timer for"),
         (re.compile(r"(?:open|launch|switch to|go to|start)"), "Open what?", "open")]


NAMED = re.compile(r"(?:open|open up|launch|start|switch to|go to|take me to|bring up|focus|get me to) (?:up )?(?:the |my |an? )?([a-z0-9][a-z0-9+' -]{1,30})")


def unknown(text):
    m = NAMED.fullmatch(text)
    return Reading("no", say=f"I can't find “{m[1]}” here.") if m and len(m[1].split()) <= 3 else None


def read(words, world, before=""):
    """The Reading of one finished sentence. `before` is what an open question is still waiting to hear."""
    raw = plain(words)
    if not raw:
        return Reading("small")
    if STOP.fullmatch(raw):
        return Reading("stop")
    text = spoken(raw)
    if raw in NO or text in NO:
        return Reading("leave")
    if before:
        got = one(f"{before} {text}", world)
        if got and got.kind == "do":
            return got
    if raw in SMALL or not text or text in SMALL:
        return Reading("small")
    for candidate in dict.fromkeys((LEAD.sub("", " ".join(FILLER.sub(" ", raw).split())), text, raw)):
        got = one(candidate, world)
        if got:
            return got
    fixed = corrected(raw, world)
    if fixed:
        return fixed
    joined = chain(text, world)
    if joined:
        return joined
    parted = clauses(words.lower(), world)
    if parted:
        return parted
    if TALK.search(raw):
        return Reading("none", topic="talk")
    for regex, say, start in NEEDS:
        if regex.fullmatch(text):
            return Reading("ask", say=say, query=start if start != "workspace" or not re.match(MOVE.strip("()").replace("|", r"\b|"), text) else text)
    sure = loosely(text, world)
    if sure and sure.kind == "do":
        return sure
    return refused(text) or sure or nearly(text, world) or unknown(text) or Reading("none", near=hint(text))


def pick(words, options):
    """Which option of an open question `words` chooses: an index, None for no answer, -1 for no."""
    text = plain(words)
    if text in NO:
        return -1
    if text in YES:
        return 0 if len(options) == 1 else None
    m = re.fullmatch(r"(?:the |number |option )*(\w+)(?: one| option)?", text)
    if m:
        n = ORDINALS.get(m[1]) or (len(options) if m[1] in ("last", "bottom") else 1 if m[1] == "top" else None)
        if n is None and m[1] != "other":
            n = number(m[1], 1, 5)
        if n:
            return n - 1 if n <= len(options) else None
    want = set(tidy(text).split())
    hits = [i for i, o in enumerate(options) if want and want <= set(re.findall(r"[a-z0-9]+", o.lower()))]
    return hits[0] if len(hits) == 1 else None
