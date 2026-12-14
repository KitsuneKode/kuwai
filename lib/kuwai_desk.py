"""desk.v1: one snapshot of the desktop, built from Hyprland's JSON and kuwai's own state.

Pure functions only: the live reader (kuwai_act_live) and the test simulator both hand
`build()` the same raw shapes `hyprctl -j` gives. Titles are app-supplied text and come
out wrapped as untrusted; nothing here decides anything from them.
"""
import hashlib
import json
import re

DESK_VERSION = 1
TITLE_CAP = 120
INTERNAL = ("edp", "lvds", "dsi")
MONITOR_NAME = re.compile(r"^[A-Za-z0-9_.-]{1,32}$")
ADDRESS = re.compile(r"^0x[0-9a-f]{1,16}$")
DESKTOP_ID = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$")


def untrusted(text, source, cap=TITLE_CAP):
    s = str(text or "")
    return {"untrusted": True, "source": source, "text": s[:cap], "truncated": len(s) > cap}


def is_internal(name):
    return str(name or "").lower().startswith(INTERNAL)


def _int(v, default=0):
    try:
        return int(v)
    except (TypeError, ValueError):
        return default


def _num(v, default=0.0):
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def norm(s):
    return re.sub(r"[^a-z0-9]", "", str(s or "").lower())


def entry_keys(entry):
    """The names an app's windows may carry (appmatch.mjs entryKeys, the shell's own rule)."""
    e = entry or {}
    did = re.sub(r"\.desktop$", "", str(e.get("id") or ""), flags=re.I)
    keys = [did, did.split(".")[-1], e.get("name"), e.get("startup_class")]
    out = []
    for k in keys:
        n = norm(k)
        if len(n) > 1 and n not in out:
            out.append(n)
    return out


def window_matches(entry, client):
    keys = entry_keys(entry)
    if not keys:
        return False
    names = [norm(client.get("class")), norm(client.get("initial_class"))]
    return any(n in keys for n in names if len(n) > 1)


def workspace_model(kstate):
    m = str((kstate or {}).get("workspace_model") or "")
    return m if m in ("per_screen", "desktops", "global") else "global"


def monitor_base(kstate, name, model, shown=None):
    """The first id of a monitor's block of ten; from kuwai's state, else from what it shows."""
    if model == "global":
        return 0
    v = (kstate or {}).get("wsbase." + str(name))
    if v is not None and str(v).isdigit():
        return int(v)
    if isinstance(shown, int) and shown > 0:
        return ((shown - 1) // 10) * 10
    return 0


def privacy_flags(session, kstate, extra=None):
    """Each flag is True, False or None (unknown). Unknown counts as set wherever it gates."""
    extra = extra or {}
    locked = session.get("locked") if isinstance(session, dict) and isinstance(session.get("locked"), bool) else None
    sharing = (kstate or {}).get("sharing")
    share = True if sharing == "1" else False if sharing == "0" else None
    secret = extra.get("secret_field")
    take = extra.get("private_take")
    flags = {
        "locked": locked,
        "share_active": share,
        "secret_field": secret if isinstance(secret, bool) else None,
        "private_take": take if isinstance(take, bool) else None,
    }
    flags["unknown"] = sorted(k for k, v in flags.items() if v is None)
    flags["any"] = any(v is not False for k, v in flags.items() if k not in ("unknown",))
    return flags


def screen_readable(privacy):
    return all(privacy.get(k) is False for k in ("locked", "share_active", "secret_field", "private_take"))


def stored_shots_readable(privacy):
    return privacy.get("locked") is False and privacy.get("share_active") is False


def build(raw):
    """desk.v1 from {"monitors", "workspaces", "clients", "activewindow", "kstate", "session", "now_ms", "privacy"}."""
    kstate = raw.get("kstate") or {}
    model = workspace_model(kstate)
    mons_raw = [m for m in (raw.get("monitors") or []) if isinstance(m, dict) and not m.get("disabled")]
    ordered = sorted(mons_raw, key=lambda m: (_num(m.get("x")), _num(m.get("y")), str(m.get("name") or "")))
    by_id = {}
    monitors = []
    for i, m in enumerate(ordered, 1):
        name = str(m.get("name") or "")
        if not MONITOR_NAME.match(name):
            continue
        by_id[_int(m.get("id"), -1)] = name
        aws = m.get("activeWorkspace") or {}
        sws = m.get("specialWorkspace") or {}
        wid = _int(aws.get("id"))
        base = monitor_base(kstate, name, model, wid)
        scale = _num(m.get("scale"), 1.0) or 1.0
        monitors.append({
            "name": name,
            "ordinal": i,
            "description": untrusted(m.get("description"), "monitor-edid", 80),
            "internal": is_internal(name),
            "x": _int(m.get("x")), "y": _int(m.get("y")),
            "width": _int(m.get("width")), "height": _int(m.get("height")), "scale": round(scale, 4),
            "logical": [round(_int(m.get("width")) / scale), round(_int(m.get("height")) / scale)],
            "focused": bool(m.get("focused")),
            "workspace": wid,
            "workspace_n": (wid - base) if 0 < wid - base <= 10 else None,
            "special": str(sws.get("name") or "") or None,
            "base": base,
        })
    mon_names = [m["name"] for m in monitors]
    clients = []
    for c in raw.get("clients") or []:
        if not isinstance(c, dict):
            continue
        addr = str(c.get("address") or "").lower()
        if not ADDRESS.match(addr):
            continue
        ws = c.get("workspace") or {}
        clients.append({
            "address": addr,
            "class": str(c.get("class") or ""),
            "initial_class": str(c.get("initialClass") or ""),
            "app_id": str(c.get("class") or c.get("initialClass") or ""),
            "workspace": _int(ws.get("id")),
            "workspace_name": str(ws.get("name") or ""),
            "monitor": by_id.get(_int(c.get("monitor"), -1)),
            "floating": bool(c.get("floating")),
            "fullscreen": _int(c.get("fullscreen")),
            "pinned": bool(c.get("pinned")),
            "hidden": bool(c.get("hidden")),
            "mapped": c.get("mapped") is not False,
            "pid": _int(c.get("pid"), -1),
            "xwayland": bool(c.get("xwayland")),
            "at": [_int(v) for v in (c.get("at") or [0, 0])[:2]],
            "size": [_int(v) for v in (c.get("size") or [0, 0])[:2]],
            "focus_order": _int(c.get("focusHistoryID"), 99),
            "title": untrusted(c.get("title"), "window-title"),
        })
    clients.sort(key=lambda c: (c["focus_order"], c["address"]))
    workspaces = []
    for w in raw.get("workspaces") or []:
        if not isinstance(w, dict):
            continue
        wid = _int(w.get("id"))
        mname = str(w.get("monitor") or "")
        if mname not in mon_names:
            mname = by_id.get(_int(w.get("monitorID"), -1))
        mon_entry = next((m for m in monitors if m["name"] == mname), None)
        base = mon_entry["base"] if mon_entry else 0
        workspaces.append({
            "id": wid,
            "name": str(w.get("name") or ""),
            "monitor": mname,
            "n": (wid - base) if 0 < wid - base <= 10 else None,
            "special": wid < 0 or str(w.get("name") or "").startswith("special:"),
            "windows": sum(1 for c in clients if c["workspace"] == wid),
        })
    workspaces.sort(key=lambda w: w["id"])
    aw = raw.get("activewindow") or {}
    focused_addr = str(aw.get("address") or "").lower() if isinstance(aw, dict) else ""
    if not ADDRESS.match(focused_addr) or not any(c["address"] == focused_addr for c in clients):
        focused_addr = None
    fmon = next((m for m in monitors if m["focused"]), None)
    session = raw.get("session") if isinstance(raw.get("session"), dict) else None
    desk = {
        "v": DESK_VERSION,
        "taken_at_ms": _int(raw.get("now_ms")),
        "workspace_model": model,
        "monitors": monitors,
        "workspaces": workspaces,
        "clients": clients,
        "focus": {
            "monitor": fmon["name"] if fmon else None,
            "workspace": fmon["workspace"] if fmon else None,
            "workspace_n": fmon["workspace_n"] if fmon else None,
            "window": focused_addr,
        },
        "session": session,
        "privacy": privacy_flags(session, kstate, raw.get("privacy")),
    }
    desk["rev"] = rev(desk)
    return desk


def rev(desk):
    """A short hash of the desk's structure (never its text): what changed:true compares."""
    shape = {
        "m": [(m["name"], m["x"], m["y"], m["width"], m["height"], m["workspace"], m["special"], m["focused"]) for m in desk["monitors"]],
        "c": [(c["address"], c["workspace"], c["monitor"], c["floating"], c["fullscreen"]) for c in desk["clients"]],
        "f": desk["focus"],
        "model": desk["workspace_model"],
    }
    return hashlib.sha256(json.dumps(shape, sort_keys=True, separators=(",", ":")).encode()).hexdigest()[:16]


def origin(desk):
    """Where the owner is now: what $origin binds to."""
    f = desk["focus"]
    return {"monitor": f["monitor"], "workspace": f["workspace"], "workspace_n": f["workspace_n"],
            "window": f["window"], "at_ms": desk["taken_at_ms"], "rev": desk["rev"]}


def for_principal(desk, principal):
    """What an outside agent may read: titles go while any privacy flag is set or unknown."""
    if not str(principal or "").startswith("agent:"):
        return desk
    out = dict(desk)
    if desk["privacy"]["any"]:
        out["clients"] = [dict(c, title={"untrusted": True, "source": "window-title", "withheld": "privacy"}) for c in desk["clients"]]
        out["monitors"] = [dict(m, description={"untrusted": True, "source": "monitor-edid", "withheld": "privacy"}) for m in desk["monitors"]]
    return out


def monitor(desk, name):
    return next((m for m in desk["monitors"] if m["name"] == name), None)


def client(desk, addr):
    return next((c for c in desk["clients"] if c["address"] == addr), None)


def shown(desk):
    return {m["name"]: m["workspace"] for m in desk["monitors"]}
