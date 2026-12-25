"""The one table of what kuwai act can do (actions.v1).

Every consumer reads this table: `kuwai act catalog` (with enums filled from the live desk),
`kuwai verbs --json` and `kuwai do <verb>` (the legacy verb names are aliases of actions here),
the executor's validation and policy, and the MCP server's navigation tier.
"""

CATALOG_VERSION = 1

OWNER = ("owner-voice", "owner-key")
AGENT = "agent:*"
NAV = OWNER + (AGENT,)
WAKE_ACTIONS = frozenset({
    "workspace.go", "workspace.back", "monitor.focus", "window.focus",
    "app.open", "app.focus_or_open", "origin.return", "media.control",
    "volume.set", "volume.step", "volume.mute",
})

PANELS_ISLAND = (
    "calendar", "power", "launcher", "settings", "system", "theme", "keys", "switcher", "updates",
    "media", "timer", "agents", "usage", "read", "cleanup", "meeting", "commands", "kura", "desktops",
)
PANELS_CENTER = ("notifications", "controls", "sound")
PANELS_OTHER = ("clipboard", "assistant")
PANELS = PANELS_ISLAND + PANELS_CENTER + PANELS_OTHER

MONITOR_WORDS = ("focused", "laptop", "external", "left", "right", "$origin.monitor")
WINDOW_WORDS = ("focused", "$origin.window")
MEDIA_COMMANDS = ("play", "pause", "play-pause", "next", "previous")

MONITOR_REF = {
    "description": "a monitor: its name, its place left to right (1-based), or a word",
    "oneOf": [
        {"type": "string", "x-enum": "monitors"},
        {"type": "integer", "minimum": 1, "maximum": 8},
        {"type": "string", "enum": list(MONITOR_WORDS)},
    ],
}
WORKSPACE_REF = {
    "description": "kuwai's workspace number on that monitor (1-10), or where the owner was",
    "oneOf": [
        {"type": "integer", "minimum": 1, "maximum": 10},
        {"type": "string", "enum": ["$origin.workspace"]},
    ],
}
WINDOW_REF = {
    "description": "a window: its address, a word, or the only matching window of an app",
    "oneOf": [
        {"type": "string", "pattern": "^0x[0-9a-f]{1,16}$", "x-enum": "windows"},
        {"type": "string", "enum": list(WINDOW_WORDS)},
        {"type": "object", "required": ["app"], "additionalProperties": False,
         "properties": {"app": {"type": "string", "x-enum": "apps"}}},
    ],
}
APP_REF = {"type": "string", "pattern": "^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$", "x-enum": "apps",
           "description": "a desktop entry id, without .desktop"}
PANEL_REF = {"type": "string", "enum": list(PANELS)}
ON_OFF = {"type": "string", "enum": ["on", "off", "toggle"]}
IN_PLACE = frozenset({"volume.set", "volume.step", "volume.mute", "media.control", "notify.hold", "look.appearance", "awake.hold", "timer.start"})
KUU = "agent:kuu-session"
PRESS_LABEL = {"type": "string", "minLength": 1, "maxLength": 80, "pattern": "^[^\\x00-\\x1f]+$"}
UI_FORMAT = {"type": "string", "enum": ["compact", "json"]}
UI_ETAG = {"type": "string", "pattern": "^[A-Za-z0-9_-]{1,64}$"}
UI_REF = {"type": "string", "minLength": 1, "maxLength": 128}
UI_QUERY_PROPS = {
    "panel": PANEL_REF,
    "query": {"type": "string", "maxLength": 120},
    "limit": {"type": "integer", "minimum": 1, "maximum": 200},
    "from": {"type": "integer", "minimum": 0, "maximum": 10000},
    "since": UI_ETAG,
    "format": UI_FORMAT,
}


def _obj(props=None, required=()):
    return {"type": "object", "additionalProperties": False, "properties": dict(props or {}), "required": list(required)}


def _action(id, scope, summary, args, tier, principals, undo, pre, post, timeout_ms, idempotent, events,
            reads_screen=False, sinks=(), note=""):
    return {
        "id": id, "scope": scope, "summary": summary, "args": args, "tier": tier, "principals": list(principals),
        "undo": undo, "pre": list(pre), "post": list(post), "timeout_ms": timeout_ms,
        "idempotent": idempotent, "reads_screen": reads_screen, "sinks": list(sinks),
        "events": list(events), "note": note,
    }


UI_WRITES = frozenset({"ui.set", "ui.press", "ui.act", "app.press"})
UI_ACTION = {"type": "string", "pattern": "^[a-z][a-z0-9_-]{0,31}$"}
UI_STEP = _obj({"ref": UI_REF, "action": UI_ACTION, "value": {}, "args": {"type": "object"}, "panel": PANEL_REF},
               ["ref", "action"])
UI_BATCH = _obj({"steps": {"type": "array", "minItems": 1, "maxItems": 12, "items": UI_STEP}}, ["steps"])
UI_UNDO = {"kind": "none", "how": "UI actions are not automatically undone"}
UI_NOTE = "Tier 2 requires a live island confirmation for this exact request."

NAV_UNDO = {"kind": "journal", "how": "put back the workspace each monitor showed and the focused window"}

ACTIONS = [
    _action("desk.state", "read", "Read the desktop", _obj(), 0, OWNER + ("kuu", AGENT), {"kind": "none", "how": "reads only"},
            [], [], 500, True, []),
    _action("workspace.go", "ui", "Go to workspace {workspace} on {monitor}",
            _obj({"workspace": WORKSPACE_REF, "monitor": MONITOR_REF}, ["workspace"]), 1, NAV, NAV_UNDO,
            ["unlocked", "monitor_exists"], ["workspace_shown", "monitor_focused"], 1500, True,
            ["workspacev2", "focusedmonv2", "activewindowv2"]),
    _action("workspace.back", "ui", "Go back to the previous workspace", _obj(), 1, NAV, NAV_UNDO,
            ["unlocked"], ["workspace_changed"], 1500, False, ["workspacev2", "focusedmonv2"]),
    _action("monitor.focus", "ui", "Focus {monitor}", _obj({"monitor": MONITOR_REF}, ["monitor"]), 1, NAV, NAV_UNDO,
            ["unlocked", "monitor_exists"], ["monitor_focused"], 1500, True, ["focusedmonv2", "activewindowv2"]),
    _action("window.focus", "ui", "Focus {window}", _obj({"window": WINDOW_REF}, ["window"]), 1, NAV, NAV_UNDO,
            ["unlocked", "window_exists"], ["window_focused"], 1500, True, ["activewindowv2", "workspacev2"]),
    _action("window.move_to_workspace", "mutate", "Move {window} to workspace {workspace} on {monitor}",
            _obj({"window": WINDOW_REF, "workspace": WORKSPACE_REF, "monitor": MONITOR_REF,
                  "follow": {"type": "boolean"}}, ["window", "workspace"]), 1, NAV,
            {"kind": "previous", "how": "move the window back to the workspace it was on"},
            ["unlocked", "window_exists", "monitor_exists"], ["window_on_workspace"], 1500, True,
            ["movewindowv2", "workspacev2"]),
    _action("window.move_to_monitor", "mutate", "Move {window} to {monitor}",
            _obj({"window": WINDOW_REF, "monitor": MONITOR_REF}, ["window", "monitor"]), 1, NAV,
            {"kind": "previous", "how": "move the window back to the workspace it was on"},
            ["unlocked", "window_exists", "monitor_exists"], ["window_on_monitor"], 1500, True,
            ["movewindowv2", "workspacev2"]),
    _action("window.fullscreen", "mutate", "Fullscreen {window} {state}",
            _obj({"window": WINDOW_REF, "state": ON_OFF, "mode": {"type": "string", "enum": ["fullscreen", "maximized"]}},
                 ["window"]), 1, NAV, {"kind": "previous", "how": "set it back"},
            ["unlocked", "window_exists"], ["window_fullscreen"], 1500, False, ["fullscreen", "activewindowv2"]),
    _action("window.float", "mutate", "Float {window} {state}", _obj({"window": WINDOW_REF, "state": ON_OFF}, ["window"]), 1, NAV,
            {"kind": "previous", "how": "set it back"}, ["unlocked", "window_exists"], ["window_floating"], 1500, False,
            ["changefloatingmode"]),
    _action("window.center", "mutate", "Center {window}", _obj({"window": WINDOW_REF}, ["window"]), 1, NAV,
            {"kind": "previous", "how": "move it back where it was"}, ["unlocked", "window_exists", "window_is_floating"],
            ["window_centered"], 1500, True, ["movewindowv2", "windowtitlev2"]),
    _action("app.open", "mutate", "Open {app}", _obj({"app": APP_REF}, ["app"]), 1, NAV,
            {"kind": "none", "how": "the window stays open (closing is not in phase 1); focus goes back"},
            ["unlocked", "app_installed", "shell_running"], ["app_window_appeared"], 8000, False,
            ["openwindow", "activewindowv2"]),
    _action("app.focus_or_open", "mutate", "Bring up {app}", _obj({"app": APP_REF}, ["app"]), 1, NAV,
            {"kind": "none", "how": "a window it opened stays open; focus goes back"},
            ["unlocked", "app_installed"], ["app_window_focused"], 8000, True, ["openwindow", "activewindowv2"]),
    _action("panel.open", "ui", "Open {panel}", _obj({"panel": PANEL_REF, "page": {"type": "string", "pattern": "^[a-z][a-z0-9-]{0,31}$"}},
                                                ["panel"]), 1, OWNER, {"kind": "close", "how": "close it"},
            ["unlocked", "shell_running"], ["panel_open"], 5000, True, [],
            note="panels take the keyboard: the owner's only"),
    _action("panel.toggle", "ui", "Toggle {panel}", _obj({"panel": PANEL_REF}, ["panel"]), 1, OWNER,
            {"kind": "self_inverse", "how": "toggle it again"}, ["unlocked", "shell_running"], ["panel_toggled"], 5000, False,
            [], note="panels take the keyboard: the owner's only"),
    _action("panel.close", "ui", "Close {panel}", _obj({"panel": PANEL_REF}), 1, OWNER, {"kind": "none", "how": "open it again yourself"},
            ["shell_running"], ["panel_closed"], 5000, True, []),
    _action("session.lock", "mutate", "Lock the screen", _obj(), 1, OWNER, {"kind": "none", "how": "unlocking is yours"},
            ["shell_running"], ["session_locking"], 5000, True, [], note="agents may not lock in phase 1"),
    _action("volume.set", "mutate", "Set the volume to {level}%", _obj({"level": {"type": "integer", "minimum": 0, "maximum": 100}}, ["level"]),
            1, NAV, {"kind": "previous", "how": "set the old volume back"}, ["unlocked", "audio_available"], ["volume_is"],
            1500, True, []),
    _action("volume.step", "mutate", "Change the volume by {delta}%", _obj({"delta": {"type": "integer", "minimum": -50, "maximum": 50}}, ["delta"]),
            1, NAV, {"kind": "previous", "how": "set the old volume back"}, ["unlocked", "audio_available"], ["volume_is"],
            1500, False, []),
    _action("volume.mute", "mutate", "Mute {state}", _obj({"state": ON_OFF}, ["state"]), 1, NAV,
            {"kind": "previous", "how": "set it back"}, ["unlocked", "audio_available"], ["mute_is"], 1500, False, []),
    _action("media.control", "mutate", "Media: {command}", _obj({"command": {"type": "string", "enum": list(MEDIA_COMMANDS)}}, ["command"]),
            1, NAV, {"kind": "inverse", "how": "play/pause swap back; a skipped track is not skipped back"},
            ["unlocked", "player_available"], ["media_state"], 2000, False, []),
    _action("notify.hold", "mutate", "Do not disturb {state}", _obj({"state": ON_OFF}, ["state"]), 1, NAV,
            {"kind": "previous", "how": "set it back"}, ["unlocked", "shell_running"], ["hold_is"], 3000, False, []),
    _action("look.appearance", "mutate", "Switch to {mode} mode", _obj({"mode": {"type": "string", "enum": ["dark", "light"]}}, ["mode"]), 1, NAV,
            {"kind": "previous", "how": "set the old appearance back"}, ["unlocked", "shell_running"], ["appearance_is"], 5000, True, []),
    _action("awake.hold", "mutate", "Keep the screen awake {state}", _obj({"state": ON_OFF}, ["state"]), 1, NAV,
            {"kind": "previous", "how": "set it back"}, ["unlocked", "shell_running"], ["awake_is"], 3000, False, []),
    _action("timer.start", "mutate", "Start a timer of {seconds} seconds",
            _obj({"seconds": {"type": "integer", "minimum": 5, "maximum": 86400}}, ["seconds"]), 1, NAV,
            {"kind": "previous", "how": "cancel the timer it started"}, ["unlocked", "shell_running"], ["timer_started"], 3000, False, []),
    _action("agent.go", "ui", "Go to the agent that needs you", _obj(), 1, OWNER, NAV_UNDO, ["unlocked", "shell_running", "agent_waiting"],
            ["agent_reached"], 4000, True, ["activewindowv2", "workspacev2", "focusedmonv2"], note="it may open the agents panel: the owner's only"),
    _action("origin.return", "ui", "Come back to where you were", _obj(), 1, NAV, NAV_UNDO, ["unlocked", "origin_known"],
            ["at_origin"], 1500, True, ["activewindowv2", "workspacev2", "focusedmonv2"]),
    _action("ui.snapshot", "read", "Read UI controls", _obj(UI_QUERY_PROPS), 0, OWNER + ("kuu", AGENT),
            {"kind": "none", "how": "reads only"}, ["shell_running"], [], 1000, True, []),
    _action("ui.query", "read", "Search UI controls for {query}",
            _obj(dict(UI_QUERY_PROPS, query={"type": "string", "minLength": 1, "maxLength": 120}), ["query"]),
            0, OWNER + ("kuu", AGENT), {"kind": "none", "how": "reads only"}, ["shell_running"], [], 1000, True, []),
    _action("ui.set", "mutate", "Set {ref}", _obj({"ref": UI_REF, "value": {}, "panel": PANEL_REF}, ["ref", "value"]),
            2, NAV, UI_UNDO, ["unlocked", "shell_running"], [], 30000, False, [], note=UI_NOTE),
    _action("ui.press", "mutate", "Press {ref}", _obj({"ref": UI_REF, "action": UI_ACTION, "panel": PANEL_REF}, ["ref"]),
            2, NAV, UI_UNDO, ["unlocked", "shell_running"], [], 30000, False, [], note=UI_NOTE),
    _action("ui.act", "mutate", "Change UI controls", UI_BATCH,
            2, NAV, UI_UNDO, ["unlocked", "shell_running"], [], 30000, False, [], note=UI_NOTE),
    _action("app.press", "mutate", "Press “{label}” in {window}", _obj({"window": WINDOW_REF, "label": PRESS_LABEL}, ["window", "label"]),
            2, (KUU,), {"kind": "none", "how": "what a button did in an app is not undone"},
            ["unlocked", "shell_running", "window_exists", "window_focused", "button_found"], [], 30000, False, [],
            note="Only the owner's own Kuu session may ask, only for a button of the window in front, and only the island's card can approve it."),
]

BY_ID = {a["id"]: a for a in ACTIONS}

NEVER = ("shell", "exec", "hyprctl dispatch/eval/keyword/kill", "raw Lua", "typing text", "closing windows",
         "approving an agent's tool call", "changing policy, leases or the audit log", "payments", "sending messages")

VERBS = [
    ("open-launcher", "open launcher", "panel.open", {"panel": "launcher"}),
    ("open-settings", "open settings", "panel.open", {"panel": "settings"}),
    ("show-shortcuts", "show shortcuts", "panel.open", {"panel": "settings", "page": "shortcuts"}),
    ("show-system", "show system", "panel.open", {"panel": "system"}),
    ("show-calendar", "show calendar", "panel.open", {"panel": "calendar"}),
    ("show-displays", "show displays", "panel.open", {"panel": "settings", "page": "displays"}),
    ("open-controls", "open controls", "panel.toggle", {"panel": "controls"}),
    ("show-sound", "show sound", "panel.toggle", {"panel": "sound"}),
    ("open-notifications", "notifications", "panel.toggle", {"panel": "notifications"}),
    ("open-clipboard", "clipboard", "panel.toggle", {"panel": "clipboard"}),
    ("open-agents", "open agents", "panel.open", {"panel": "agents"}),
    ("open-usage", "open usage", "panel.open", {"panel": "usage"}),
    ("open-media", "open media", "panel.open", {"panel": "media"}),
    ("open-themes", "open themes", "panel.open", {"panel": "theme"}),
    ("open-updates", "open updates", "panel.open", {"panel": "updates"}),
    ("close-panel", "close panel", "panel.close", {}),
    ("lock-screen", "lock screen", "session.lock", {}),
]
VERB_BY_ID = {v[0]: v for v in VERBS}


def panel_call(action, args):
    """How a panel action reaches the shell: ("ipc", target, fn, *args) or ("global", name)."""
    panel = args.get("panel", "")
    page = args.get("page", "")
    if action == "session.lock":
        return ("ipc", "lock", "lock")
    if action == "panel.close" and not panel:
        return ("ipc", "island", "close")
    if panel == "clipboard":
        return ("global", "kuwai:clipboard")
    if panel == "assistant":
        return ("ipc", "assistant", {"panel.open": "open", "panel.toggle": "toggle", "panel.close": "close"}[action])
    if panel in PANELS_CENTER:
        if action == "panel.close":
            return ("ipc", "center", "close")
        return ("ipc", "center", "open" if action == "panel.open" else "toggle", panel, "voice")
    if action == "panel.close":
        return ("ipc", "island", "close")
    if action == "panel.open" and panel == "settings" and page:
        return ("ipc", "island", "settings", page)
    return ("ipc", "island", "open" if action == "panel.open" else "toggle", panel)


def verbs_doc(scoped=False):
    """The legacy `kuwai verbs --json` document, generated from VERBS."""
    out = []
    for vid, phrase, action, args in VERBS:
        call = panel_call(action, args)
        if call[0] == "ipc":
            row = {"id": vid, "phrase": phrase, "target": call[1], "args": list(call[2:])}
        else:
            row = {"id": vid, "phrase": phrase, "target": "hyprland", "args": ["global", call[1]]}
        row["action"] = action
        row["action_args"] = dict(args)
        if scoped:
            row["scope"] = BY_ID[action]["scope"]
        out.append(row)
    doc = {"v": 1, "verbs": out}
    if scoped:
        doc["actions"] = [{"id": a["id"], "scope": a["scope"]} for a in ACTIONS]
    return doc


def _fill(schema, enums):
    if isinstance(schema, list):
        return [_fill(s, enums) for s in schema]
    if not isinstance(schema, dict):
        return schema
    out = {}
    for k, v in schema.items():
        out[k] = _fill(v, enums)
    src = schema.get("x-enum")
    if src and src in enums and "enum" not in schema:
        out["enum"] = list(enums[src])
    return out


def catalog_doc(enums=None, principal=None, max_tier=3):
    """actions.v1: the catalog, with x-enum slots filled from live values when given."""
    enums = enums or {}
    acts = []
    for a in ACTIONS:
        if a["tier"] > max_tier:
            continue
        if principal and not principal_allowed(a, principal):
            continue
        row = dict(a)
        del row["scope"]
        row["args"] = _fill(a["args"], enums)
        acts.append(row)
    return {"v": CATALOG_VERSION, "actions": acts, "never": list(NEVER),
            "aliases": [{"verb": v[0], "phrase": v[1], "action": v[2], "args": v[3]} for v in VERBS]}


def _brief(name, schema, required):
    """One argument in a word or two: its name when that is explained once for all, else what it takes."""
    shared = {"workspace": WORKSPACE_REF, "monitor": MONITOR_REF, "window": WINDOW_REF, "app": APP_REF}
    if name not in shared:
        takes = "|".join(schema["enum"]) if "enum" in schema else schema["type"]
        if "minimum" in schema:
            takes = f"{schema['minimum']}..{schema['maximum']}"
        name = f"{name}={takes}"
    return name if required else f"[{name}]"


def catalog_text(desk_enums, principal, query=""):
    """What an agent may put in a plan, each thing said once. Apps are only named when asked for: there can be hundreds."""
    lines = []
    for a in ACTIONS:
        if a["tier"] == 1 and principal_allowed(a, principal):
            args = [_brief(k, v, k in a["args"]["required"]) for k, v in a["args"]["properties"].items()]
            lines.append(" ".join([a["id"], *args]))
    apps = desk_enums["apps"]
    found = [i for i in apps if query.casefold() in i.casefold()] if query else []
    lines += [
        "workspace: 1-10 on that monitor, or $origin.workspace",
        "monitor: " + ", ".join([*desk_enums["monitors"], "1-8 from the left", *MONITOR_WORDS]),
        "window: an address from desk_state, " + ", ".join(WINDOW_WORDS) + ', or {"app": app}',
        "app: " + (", ".join(found[:40]) + (f" and {len(found) - 40} more" if len(found) > 40 else "") if found
                   else f"{'none has that in its id, ' if query else ''}{len(apps)} are installed, find their ids with query"),
    ]
    return "\n".join(lines)


def principal_kind(principal):
    if principal in OWNER or principal == "kuu":
        return principal
    if isinstance(principal, str) and principal.startswith("agent:"):
        return AGENT
    return ""


def principal_allowed(action, principal):
    return principal in action["principals"] or principal_kind(principal) in action["principals"]
