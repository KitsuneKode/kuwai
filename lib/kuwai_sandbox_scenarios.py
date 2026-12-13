#!/usr/bin/env python3
"""Real-pointer scenarios for bin/kuwai-sandbox-session.

Each scenario drives a sandbox the way a person would (the seat's one virtual
pointer: hover, click, swipe), finds its targets from the shell's own geometry
(`islandbar-<output> dump` and `find`), waits for the state the shell reports,
and keeps a grim capture of every step. It first runs the pointer self-test,
so a miss is the shell's, not the driver's.

    kuwai-sandbox-session scenario notch [--monitors SPEC | --id ID] [--output NAME] [--out DIR]
    kuwai-sandbox-session scenario bluetooth-forget [...]
    kuwai-sandbox-session scenario hover-cards [...]
    kuwai-sandbox-session scenario memory [...]
    kuwai-sandbox-session scenario dictation-stack [...]
    kuwai-sandbox-session scenario keyboard-panels [...]
    kuwai-sandbox-session scenario workspace-pills [...]
    kuwai-sandbox-session scenario panel-notch [...]
    kuwai-sandbox-session scenario mission-control [...]
    kuwai-sandbox-session scenario keyboard-walk [...]
"""
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

TOOL_ROOT = Path(__file__).resolve().parents[1]
CLI = TOOL_ROOT / "bin" / "kuwai-sandbox-session"

STAGED_BLUETOOTH = {
    "adapter": {"enabled": True, "discovering": False},
    "devices": [
        {"name": "WF-C510", "address": "AC:80:0A:11:22:44", "icon": "audio-headphones", "paired": True, "connected": False,
         "trusted": True, "batteryAvailable": False, "battery": 0, "state": 0, "pairing": False},
        {"name": "MX Master 3S", "address": "D4:1B:22:33:44:55", "icon": "input-mouse", "paired": True, "connected": True,
         "trusted": True, "batteryAvailable": False, "battery": 0, "state": 1, "pairing": False},
    ],
}


PROXIMITY_IDLE_POLL_S = 1.2


class ScenarioFailed(RuntimeError):
    pass


class Sandbox:
    def __init__(self, sid, output, out_dir):
        self.sid = sid
        self.output = output
        self.out_dir = Path(out_dir)
        self.steps = []
        self.whole = False

    def call(self, *args, timeout=60.0):
        r = subprocess.run([sys.executable, str(CLI), *[str(a) for a in args]], capture_output=True, text=True, timeout=timeout)
        try:
            return json.loads(r.stdout.strip().splitlines()[-1])
        except (ValueError, IndexError):
            return {"ok": False, "error": {"code": "bad_reply", "message": (r.stdout or r.stderr)[-300:]}}

    def ipc(self, target, fn, *args):
        reply = self.call("ipc", self.sid, target, fn, *args)
        if not reply.get("ok"):
            raise ScenarioFailed(f"ipc {target} {fn}: {reply.get('error', reply)}")
        return reply.get("out", "")

    def dump(self):
        return json.loads(self.ipc(f"islandbar-{self.output}", "dump"))

    def find(self, name):
        return [b for b in json.loads(self.ipc(f"islandbar-{self.output}", "find", name)) if b]

    def bar_origin(self):
        reply = self.call("hypr", self.sid, "layers")
        for mon, info in (reply.get("data") or {}).items():
            if mon != self.output:
                continue
            for layers in info.get("levels", {}).values():
                for layer in layers:
                    if layer.get("namespace") == "kuwai-islandbar":
                        return float(layer["x"]), float(layer["y"]), float(layer["w"]), float(layer["h"])
        raise ScenarioFailed(f"no kuwai-islandbar layer on {self.output}")

    def to_global(self, box):
        ox, oy, _w, _h = self.bar_origin()
        return ox + box[0] + box[2] / 2.0, oy + box[1] + box[3] / 2.0

    def input(self, *args):
        reply = self.call("input", self.sid, *args)
        if not reply.get("ok"):
            raise ScenarioFailed(f"input {' '.join(map(str, args))}: {reply.get('error', reply)}")
        return reply

    def move(self, x, y):
        return self.input("move", round(x, 3), round(y, 3))

    def click(self, x=None, y=None):
        return self.input("click", round(x, 3), round(y, 3)) if x is not None else self.input("click")

    def drag(self, x1, y1, x2, y2, ms):
        return self.input("drag", round(x1, 3), round(y1, 3), round(x2, 3), round(y2, 3), "--ms", ms)

    def park(self):
        ox, oy, w, _h = self.bar_origin()
        self.move(ox + w / 2.0, oy + 700)

    def capture(self, name):
        path = self.out_dir / f"{len(self.steps) + 1:02d}-{name}.png"
        if self.whole:
            reply = self.call("capture", self.sid, "--output", self.output, "--out", path)
            return str(path) if reply.get("ok") else None
        ox, oy, w, _h = self.bar_origin()
        reply = self.call("capture", self.sid, "--crop", f"{int(w)}x480+{int(ox)}+{int(oy)}", "--out", path)
        return str(path) if reply.get("ok") else None

    def wait(self, what, probe, timeout=3.0, every=0.12):
        deadline = time.monotonic() + timeout
        last = None
        while time.monotonic() < deadline:
            last = probe()
            if last:
                return last
            time.sleep(every)
        raise ScenarioFailed(f"timed out waiting for {what}")

    def step(self, name, action):
        t0 = time.monotonic()
        try:
            detail = action() or {}
            png = self.capture(name)
            self.steps.append({"step": name, "ok": True, "png": png, "ms": round((time.monotonic() - t0) * 1000), **detail})
        except ScenarioFailed as exc:
            png = self.capture(name + "-failed")
            self.steps.append({"step": name, "ok": False, "png": png, "error": str(exc)})
            raise


def _pill(sb, name):
    for p in sb.dump().get("pills", []):
        if p.get("name") == name and p.get("out") and p.get("box"):
            return p
    return None


def _stable_box(sb, read, what, timeout=4.0):
    def probe():
        a = read()
        if not a:
            return None
        time.sleep(0.25)
        b = read()
        return b if b == a else None
    return sb.wait(what, probe, timeout=timeout, every=0.05)


def _bud_point(sb, bud):
    frame = sb.dump().get("frameBox") or [bud[0] + bud[2], 0, 0, 0]
    ox, oy, _w, _h = sb.bar_origin()
    right = min(bud[0] + bud[2], frame[0])
    return ox + (bud[0] + right) / 2.0, oy + bud[1] + bud[3] / 2.0


def _at_rest(sb, timeout=25.0):
    def read():
        d = sb.dump()
        if d.get("bannerHere") or d.get("peekHere") or d.get("deviceHere") or d.get("panelHere") or d.get("hovered") or d.get("activity"):
            return None
        return d.get("frameBox")
    return _stable_box(sb, read, "the island to come to rest (no banner, card or panel)", timeout=timeout)


def scenario_notch(sb):
    sb.park()
    sb.ipc("test", "agentStates", "working,waiting")
    _stable_box(sb, lambda: (_pill(sb, "agents") or {}).get("box"), "the agents capsule to come out and settle", timeout=8.0)

    def notch_hover():
        frame = _at_rest(sb)
        sb.move(*sb.to_global(frame))
        d = sb.wait("the notch to report hover", lambda: (lambda d: d if d.get("hovered") else None)(sb.dump()))
        return {"frame": frame, "hovered": d["hovered"], "grown": d.get("grown")}

    def capsule_card():
        sb.park()
        _at_rest(sb)
        box = _pill(sb, "agents")["box"]
        sb.move(*sb.to_global(box))
        d = sb.wait("the agents hover card", lambda: (lambda d: d if d.get("card") == "agents" and d.get("cardBox") else None)(sb.dump()))
        return {"capsule": box, "card": d["card"], "cardBox": d["cardBox"]}

    def capsule_click():
        box = _stable_box(sb, lambda: (_pill(sb, "agents") or {}).get("box"), "the agents capsule under the pointer")
        sb.click(*sb.to_global(box))
        state = sb.wait("the agents panel to open", lambda: (lambda s: s if s.startswith("agents") else None)(sb.ipc("island", "state")), timeout=4.0)
        return {"capsule": box, "island": state}

    def swipe_up():
        sb.ipc("island", "close")
        sb.park()
        sb.wait("the panel to close", lambda: sb.ipc("island", "state") == "none", timeout=4.0)
        _at_rest(sb)
        box = _stable_box(sb, lambda: (_pill(sb, "agents") or {}).get("box"), "the agents capsule to settle after the panel")
        ox, oy, _w, _h = sb.bar_origin()
        x = ox + box[0] + box[2] / 2.0
        y_from = oy + box[1] + box[3] - 3
        sb.drag(x, y_from, x, oy, 60)
        d = sb.wait("the swiped capsule to be ignored into its bud",
                    lambda: (lambda d: d if d.get("hidden", [0])[0] >= 1 and not _pill(sb, "agents") else None)(sb.dump()), timeout=4.0)
        return {"from": [x, y_from], "to": [x, oy], "hidden": d["hidden"]}

    def bud_card():
        sb.park()
        time.sleep(PROXIMITY_IDLE_POLL_S)
        frame = _at_rest(sb)
        ox, oy, _w, _h = sb.bar_origin()
        sb.move(ox + frame[0] - 40, oy + frame[1] + frame[3] / 2.0)
        sb.wait("the left bud to show", lambda: sb.dump().get("buds", [None])[0], timeout=4.0)
        bud = _stable_box(sb, lambda: sb.dump().get("buds", [None])[0], "the left bud to settle")
        sb.move(*_bud_point(sb, bud))
        d = sb.wait("the bud's hover card", lambda: (lambda d: d if d.get("card") == "hidden-left" else None)(sb.dump()))
        return {"bud": bud, "card": d["card"], "cardBox": d.get("cardBox")}

    def bud_click():
        bud = sb.dump().get("buds", [None])[0] or sb.wait("the left bud", lambda: sb.dump().get("buds", [None])[0])
        sb.click(*_bud_point(sb, bud))
        d = sb.wait("the capsule to be restored",
                    lambda: (lambda d: d if d.get("hidden", [1])[0] == 0 and _pill(sb, "agents") else None)(sb.dump()), timeout=4.0)
        return {"bud": bud, "hidden": d["hidden"]}

    try:
        sb.step("notch-hover", notch_hover)
        sb.step("capsule-hover-card", capsule_card)
        sb.step("capsule-click-opens-panel", capsule_click)
        sb.step("swipe-up-ignores-capsule", swipe_up)
        sb.step("bud-hover-card", bud_card)
        sb.step("bud-click-restores", bud_click)
    finally:
        sb.call("ipc", sb.sid, "island", "close")
        sb.call("ipc", sb.sid, "test", "clear")
        sb.park()


def scenario_bluetooth_forget(sb):
    sb.park()
    sb.ipc("test", "bluetooth", json.dumps(STAGED_BLUETOOTH))
    target = STAGED_BLUETOOTH["devices"][0]["name"]

    def open_list():
        sb.ipc("island", "open", "bluetooth")
        row = sb.wait("the staged Bluetooth rows", lambda: sb.find(f"bt-row {target}"), timeout=4.0)
        row = _stable_box(sb, lambda: sb.find(f"bt-row {target}"), "the Bluetooth rows to settle")
        return {"row": row[0]}

    def forget():
        row = sb.find(f"bt-row {target}")[0]
        mark = sb.find(f"bt-forget {target}")[0]
        rx, ry = sb.to_global(row)
        sb.move(rx - row[2] / 4.0, ry)
        mx, my = sb.to_global(mark)
        sb.click(mx, my)
        dialog = sb.wait("the Forget confirmation dialog", lambda: sb.find("confirmation-dialog"), timeout=3.0)
        return {"forget": mark, "dialog": dialog[0]}

    try:
        sb.step("bluetooth-list", open_list)
        sb.step("forget-opens-confirmation", forget)
    finally:
        sb.call("ipc", sb.sid, "island", "close")
        sb.call("ipc", sb.sid, "test", "clear")
        sb.park()


HOVER_HOLD_S = 1.2


def _card(sb):
    d = sb.dump()
    return d.get("card") or "", d.get("cardBox")


def _holds(sb, kind, seconds=HOVER_HOLD_S):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        card, _box = _card(sb)
        if card != kind:
            raise ScenarioFailed(f"the {kind} card closed under the pointer (now {card or 'none'})")
        time.sleep(0.1)


def _walk(sb, a, b, steps, every):
    for i in range(1, steps + 1):
        sb.move(a[0] + (b[0] - a[0]) * i / steps, a[1] + (b[1] - a[1]) * i / steps)
        time.sleep(every)


def scenario_hover_cards(sb):
    def stage():
        sb.ipc("test", "quiet", "on")
        sb.ipc("test", "agentStates", "working,waiting")
        sb.ipc("test", "alert", "warn", "Disk almost full")
        _stable_box(sb, lambda: (_pill(sb, "agents") or {}).get("box"), "the agents capsule to come out and settle", timeout=8.0)
        return _stable_box(sb, lambda: (_pill(sb, "sys") or {}).get("box"), "the system capsule to come out and settle", timeout=8.0)

    def rest():
        sb.park()
        sb.wait("the hover card to close", lambda: _card(sb)[0] == "", timeout=3.0)
        _at_rest(sb)
        time.sleep(PROXIMITY_IDLE_POLL_S)

    def approach(kind, steps, every, dx=0.0, dy=120.0):
        rest()
        box = _stable_box(sb, lambda: (_pill(sb, kind) or {}).get("box"), f"the {kind} capsule")
        x, y = sb.to_global(box)
        _walk(sb, (x + dx, y + dy), (x, y), steps, every)
        sb.wait(f"the {kind} card", lambda: _card(sb)[0] == kind, timeout=2.0)
        moved = (_pill(sb, kind) or {}).get("box")
        ox, _oy, _w, _h = sb.bar_origin()
        if moved and not moved[0] <= x - ox <= moved[0] + moved[2]:
            raise ScenarioFailed(f"the {kind} capsule moved from under the pointer ({box} to {moved})")
        _holds(sb, kind)
        return {"capsule": box, "card": _card(sb)[1]}

    def pill_to_pill():
        approach("agents", 1, 0.0)
        a = sb.to_global((_pill(sb, "agents") or {})["box"])
        b = sb.to_global((_pill(sb, "sys") or {})["box"])
        _walk(sb, a, (a[0], a[1] + 60), 6, 0.02)
        _walk(sb, (a[0], a[1] + 60), (b[0], b[1] + 60), 12, 0.02)
        _walk(sb, (b[0], b[1] + 60), b, 6, 0.02)
        sb.wait("the system card", lambda: _card(sb)[0] == "sys", timeout=2.0)
        _holds(sb, "sys")
        return {"from": a, "to": b}

    def around_card():
        approach("sys", 1, 0.0)
        _kind, box = _card(sb)
        if not box:
            raise ScenarioFailed("the system card has no box")
        ox, oy, _w, _h = sb.bar_origin()
        x0, y0, w, h = ox + box[0], oy + box[1], box[2], box[3]
        here = sb.to_global((_pill(sb, "sys") or {})["box"])
        inset = 16
        for to in [(x0 + w / 2, y0 + inset), (x0 + inset, y0 + h - inset), (x0 + w - inset, y0 + h - inset), (x0 + w - inset, y0 + inset), (x0 + w / 2, y0 + h / 2)]:
            _walk(sb, here, to, 8, 0.03)
            here = to
            card, _b = _card(sb)
            if card != "sys":
                raise ScenarioFailed(f"the system card closed at {to} (now {card or 'none'})")
        _holds(sb, "sys")
        return {"card": box}

    def out_and_back():
        approach("sys", 1, 0.0)
        at = sb.to_global((_pill(sb, "sys") or {})["box"])
        sb.move(at[0] + 160, at[1] + 160)
        time.sleep(0.12)
        sb.move(*at)
        _holds(sb, "sys")
        return {"capsule": at}

    def leave_closes():
        approach("sys", 1, 0.0)
        sb.park()
        sb.wait("the card to close after the grace time", lambda: _card(sb)[0] == "", timeout=1.5)
        time.sleep(0.6)
        if _card(sb)[0]:
            raise ScenarioFailed("the card came back with the pointer away")
        return {}

    def card_arrives():
        approach("sys", 1, 0.0)
        sb.ipc("test", "card", "alarm", "Wake")
        sb.wait("the card to give way to the alarm", lambda: _card(sb)[0] == "", timeout=2.0)
        sb.ipc("test", "clear")
        sb.park()
        stage()
        return approach("sys", 1, 0.0)

    try:
        sb.park()
        sb.step("stage", lambda: {"sys": stage()})
        sb.step("straight-on", lambda: approach("sys", 1, 0.0))
        sb.step("slow-from-below", lambda: approach("sys", 24, 0.04))
        sb.step("fast-from-below", lambda: approach("sys", 3, 0.008))
        sb.step("slow-from-the-side", lambda: approach("agents", 24, 0.04, dx=-160.0, dy=0.0))
        sb.step("pill-to-pill", pill_to_pill)
        sb.step("around-inside-the-card", around_card)
        sb.step("out-and-back-within-grace", out_and_back)
        sb.step("leave-closes", leave_closes)
        sb.step("while-a-card-arrives", card_arrives)
    finally:
        sb.call("ipc", sb.sid, "test", "clear")
        sb.park()


MEMORY_PANELS = ("calendar", "power", "launcher", "settings", "system", "theme", "keys", "switcher", "updates", "media",
                 "cleanup", "agents", "usage", "notifications", "controls", "welcome", "read", "meeting", "dictation", "commands")
MEMORY_WARM_ROUNDS = 2
MEMORY_ROUNDS = 3
MEMORY_PANEL_GROWTH_MB = 8.0
MEMORY_NOTES = 120
MEMORY_NOTE_SIDE = 256
MEMORY_NOTE_GROWTH_MB = 16.0


def shell_pid(sid):
    for d in Path("/proc").iterdir():
        if not d.name.isdigit():
            continue
        try:
            if (d / "comm").read_text().strip() != "qs":
                continue
            env = (d / "environ").read_bytes().split(b"\0")
        except OSError:
            continue
        if f"KUWAI_SANDBOX_SESSION={sid}".encode() in env:
            return int(d.name)
    raise ScenarioFailed(f"no shell process in sandbox {sid}")


def shell_memory_mb(pid):
    total = 0
    with open(f"/proc/{pid}/smaps_rollup", encoding="utf-8") as f:
        for line in f:
            key, _, rest = line.partition(":")
            if key in ("Anonymous", "Swap"):
                total += int(rest.split()[0])
    return round(total / 1024.0, 1)


def _settled_memory(sb, pid):
    for _ in range(2):
        sb.ipc("test", "collect")
        time.sleep(1.0)
    return shell_memory_mb(pid)


def _send_notes(sid, count, side, tag):
    try:
        import gi
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio, GLib
    except (ImportError, ValueError) as exc:
        raise ScenarioFailed(f"sending notifications needs PyGObject (python-gobject): {exc}")
    from kuwai_sandbox_session import sandbox_base_dir
    rt = sandbox_base_dir(os.environ) / sid
    bus = Gio.DBusConnection.new_for_address_sync(f"unix:path={rt / 'bus'}",
        Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
    for k in range(count):
        row = bytes((x * 7 + k) & 255 for x in range(side * 4))
        image = GLib.Variant("(iiibiiay)", (side, side, side * 4, True, 8, 4, row * side))
        bus.call_sync("org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify",
                      GLib.Variant("(susssasa{sv}i)", (f"Chat {k % 5}", 0, "", f"{tag} {k}", f"Message {k}", [], {"image-data": image}, 4000)),
                      None, Gio.DBusCallFlags.NONE, 5000, None)
    bus.close_sync(None)


def scenario_memory(sb):
    pid = shell_pid(sb.sid)
    S = sb.output
    seen = {}

    def cycle():
        for panel in MEMORY_PANELS:
            sb.ipc("test", "preview", panel, S)
            time.sleep(0.5)
            sb.ipc("island", "close")
            time.sleep(0.2)
        sb.ipc(f"islandbar-{S}", "hover", "glance")
        time.sleep(0.5)
        sb.ipc(f"islandbar-{S}", "hover", "full")
        time.sleep(0.5)
        sb.ipc(f"islandbar-{S}", "hover", "off")
        sb.ipc("test", "peek", S, "long", "expanded")
        time.sleep(0.5)
        sb.ipc("test", "card", "alarm", "Wake")
        time.sleep(0.5)
        sb.ipc("test", "clear")
        sb.ipc("test", "quiet", "on")

    def warm():
        for _ in range(MEMORY_WARM_ROUNDS):
            cycle()
        seen["warm"] = _settled_memory(sb, pid)
        return {"mb": seen["warm"]}

    def panels():
        for _ in range(MEMORY_ROUNDS):
            cycle()
        mb = _settled_memory(sb, pid)
        grew = round(mb - seen["warm"], 1)
        if grew > MEMORY_PANEL_GROWTH_MB:
            raise ScenarioFailed(f"{MEMORY_ROUNDS} more rounds of every panel grew the shell {grew} MB ({seen['warm']} → {mb}; want ≤ {MEMORY_PANEL_GROWTH_MB})")
        seen["panels"] = mb
        return {"mb": mb, "grew_mb": grew}

    def notes():
        sb.ipc("notifs", "clear")
        before = _settled_memory(sb, pid)
        _send_notes(sb.sid, MEMORY_NOTES, MEMORY_NOTE_SIDE, "memory")
        time.sleep(8.0)
        mb = _settled_memory(sb, pid)
        grew = round(mb - before, 1)
        raw = round(MEMORY_NOTES * MEMORY_NOTE_SIDE * MEMORY_NOTE_SIDE * 4 / 1048576.0, 1)
        if grew > MEMORY_NOTE_GROWTH_MB:
            raise ScenarioFailed(f"{MEMORY_NOTES} notifications with {MEMORY_NOTE_SIDE}² images grew the shell {grew} MB ({before} → {mb}; their images are {raw} MB; want ≤ {MEMORY_NOTE_GROWTH_MB})")
        return {"mb": mb, "grew_mb": grew, "images_mb": raw}

    try:
        sb.step("warm", warm)
        sb.step("panels", panels)
        sb.step("notifications", notes)
    finally:
        sb.call("ipc", sb.sid, "notifs", "clear")
        sb.call("ipc", sb.sid, "island", "close")
        sb.call("ipc", sb.sid, "test", "clear")


VOX_QML = Path(os.environ.get("KUWAI_VOXTYPE_QML") or Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "voxtype/quickshell")
VOX_STYLE = Path(os.environ.get("KUWAI_VOXTYPE_STYLE") or Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "voxtype/osd/kitsune-hud")
VOX_SURFACES = ("voxtype-osd", "kuwai.voxtarget")
UNDER_RING = ("kuwai.voxtarget", "kuwai.wallpaper", "kuwai.wallpaper-video", "kuwai.wallpaper-shader",
              "kuwai.wallfx", "kuwai.scrim")


def _levels(sb):
    reply = sb.call("hypr", sb.sid, "layers")
    out = {}
    for mon, info in (reply.get("data") or {}).items():
        if mon != sb.output:
            continue
        for level, layers in info.get("levels", {}).items():
            for i, layer in enumerate(layers):
                out[layer.get("namespace")] = (int(level), i)
    return out


def _island_over_vox(sb, what):
    def probe():
        lv = _levels(sb)
        bar = lv.get("kuwai-islandbar")
        drawn = {ns: lv[ns] for ns in VOX_SURFACES if ns in lv}
        if not bar or any(ns not in drawn for ns in VOX_SURFACES):
            return None
        kuwai = [at for ns, at in lv.items() if ns.startswith("kuwai") and ns not in UNDER_RING]
        return {"levels": lv} if all(bar > at for at in drawn.values()) and all(at > drawn["kuwai.voxtarget"] for at in kuwai) else None
    try:
        return sb.wait(what, probe, timeout=4.0, every=0.2)
    except ScenarioFailed:
        raise ScenarioFailed(f"{what}: kuwai is not above the dictation surfaces, or the ring never came ({_levels(sb)})")


RING_INK = 60


def _ringed(px):
    r, g, b = px[:3]
    return max(r, g, b) > 90 and max(r, g, b) - min(r, g, b) > RING_INK


def _ring_over_island(sb, png):
    from PIL import Image
    mon = next(m for m in (sb.call("hypr", sb.sid, "monitors").get("data") or []) if m.get("name") == sb.output)
    scale = float(mon.get("scale") or 1)
    ox, oy, _w, _h = sb.bar_origin()
    fx, fy, fw, fh = sb.dump().get("frameBox") or [0, 0, 0, 0]
    if fw <= 0 or fh <= 0:
        raise ScenarioFailed("the island isn't showing over the fullscreen window")
    img = Image.open(png).convert("RGB")
    x0 = int((ox - mon["x"] + fx + 6) * scale)
    x1 = int((ox - mon["x"] + fx + fw - 6) * scale)
    rows = range(0, int(4 * scale))
    over = sum(1 for y in rows for x in range(x0, x1) if _ringed(img.getpixel((x, y))))
    beside = sum(1 for y in rows for x in range(int(8 * scale), max(int(8 * scale) + 1, x0 - int(40 * scale))) if _ringed(img.getpixel((x, y))))
    return over, beside


def _stage_voxtype(sb):
    if not (VOX_QML / "OsdSurface.qml").is_file():
        raise ScenarioFailed(f"voxtype's Quickshell UI isn't installed ({VOX_QML}); set KUWAI_VOXTYPE_QML to its folder")
    from kuwai_sandbox_session import sandbox_base_dir
    base = sandbox_base_dir(os.environ)
    home, rt = base / f"{sb.sid}.d" / "home", base / sb.sid
    shutil.copytree(VOX_QML, home / ".local/share/voxtype/quickshell", dirs_exist_ok=True)
    style = {"style": "kitsune-hud", "layout": "custom", "position": "bottom-center"}
    if (VOX_STYLE / "KitsuneHud.qml").is_file():
        shutil.copytree(VOX_STYLE, home / ".config/voxtype/osd/kitsune-hud", dirs_exist_ok=True)
        style["custom_qml"] = "/home/sbx/.config/voxtype/osd/kitsune-hud/KitsuneHud.qml"
        style["package_dir"] = "/home/sbx/.config/voxtype/osd/kitsune-hud"
    (rt / "voxtype").mkdir(parents=True, exist_ok=True)
    (rt / "voxtype/quickshell-style.json").write_text(json.dumps(style) + "\n", encoding="utf-8")
    (rt / "voxtype/state").write_text("idle", encoding="utf-8")
    poke = rt / "quickshell/by-pid/0"
    poke.mkdir(parents=True, exist_ok=True)
    time.sleep(1.5)
    poke.rmdir()
    reply = sb.call("wait", sb.sid, "--log", "voxtype host: drawing", "--timeout", "10")
    if not reply.get("ok"):
        raise ScenarioFailed(f"the shell didn't host voxtype's UI: {reply.get('error', reply)}")
    return rt


def _write(path, text):
    tmp = path.with_suffix(".t")
    tmp.write_text(text, encoding="utf-8")
    tmp.replace(path)


def scenario_dictation_stack(sb):
    rt = _stage_voxtype(sb)
    win = sb.call("launch", sb.sid, "--", "kitty", "--title", "take", "sh", "-c", "sleep 600")
    if not win.get("ok"):
        raise ScenarioFailed(f"no window to dictate into: {win.get('error', win)}")
    S = sb.output

    def take():
        _write(rt / "voxtype/target_window", json.dumps({"address": win["address"], "class": win.get("class", "kitty")}) + "\n")
        time.sleep(0.3)
        _write(rt / "voxtype/state", "recording")
        return _island_over_vox(sb, "a take on a window")

    def panel():
        sb.ipc("test", "preview", "controls", S)
        found = _island_over_vox(sb, "a take with a panel open")
        frame = _stable_box(sb, lambda: sb.dump().get("frameBox"), "the panel to settle")
        bottom = frame[1] + frame[3]

        def seated():
            wish = json.loads((rt / "kuwai/voxtype-pill.json").read_text(encoding="utf-8") or "{}")
            return (wish.get("under") or {}).get(S, -1) >= bottom
        sb.wait(f"the pill's seat to be under the open panel (bottom {bottom})", seated, timeout=3.0)
        sb.ipc("island", "close")
        return found

    def peek():
        sb.ipc("test", "peek", S, "short")
        found = _island_over_vox(sb, "a take with a notification peeking")
        sb.ipc("test", "clear")
        sb.ipc("test", "quiet", "on")
        return found

    def toast():
        _send_notes(sb.sid, 1, 16, "dictation")
        time.sleep(1.0)
        return _island_over_vox(sb, "a take with a notification arriving")

    def film():
        _write(rt / "voxtype/state", "idle")
        sb.wait("the ring to go after the take", lambda: "kuwai.voxtarget" not in _levels(sb), timeout=6.0, every=0.3)
        sb.input("key", "SUPER+F")
        sb.wait("the window to go fullscreen", lambda: any(c.get("address") == win["address"] and c.get("fullscreen") for c in (sb.call("hypr", sb.sid, "clients").get("data") or [])), timeout=3.0)
        sb.ipc("test", "card", "alarm", "Wake")
        sb.wait("the island to lift over the fullscreen window", lambda: _levels(sb).get("kuwai-islandbar", (0, 0))[0] == 3, timeout=3.0)
        _write(rt / "voxtype/state", "recording")
        sb.wait("the ring over the fullscreen window", lambda: _levels(sb).get("kuwai.voxtarget", (0, 0))[0] == 3, timeout=4.0)
        time.sleep(1.2)
        shot = sb.out_dir / "film-probe.png"
        if not sb.call("capture", sb.sid, "--output", sb.output, "--out", shot).get("ok"):
            raise ScenarioFailed("no capture of the fullscreen take")
        over, beside = _ring_over_island(sb, shot)
        if not beside:
            raise ScenarioFailed("the ring isn't drawn along the fullscreen window's top edge, so the island check proves nothing")
        if over:
            raise ScenarioFailed(f"the ring draws over the island lifted over a fullscreen window ({over} pixels)")
        sb.ipc("test", "clear")
        sb.ipc("test", "quiet", "on")
        sb.input("key", "SUPER+F")
        return {"levels": _levels(sb), "ring_beside": beside}

    def rest():
        _write(rt / "voxtype/state", "idle")

        def back():
            lv = _levels(sb)
            return {"levels": lv} if lv.get("kuwai-islandbar", (9, 0))[0] == 2 else None
        return sb.wait("the island back on the Top layer once the take is gone", back, timeout=20.0, every=0.5)

    try:
        sb.step("take", take)
        sb.step("take-panel", panel)
        sb.step("take-peek", peek)
        sb.step("take-toast", toast)
        sb.step("take-film", film)
        sb.step("rest", rest)
    finally:
        _write(rt / "voxtype/state", "idle")
        sb.call("ipc", sb.sid, "notifs", "clear")
        sb.call("ipc", sb.sid, "island", "close")
        sb.call("ipc", sb.sid, "test", "clear")


KEYBOARD_PANELS = (
    {"name": "launcher", "chord": "SUPER+A", "types": True, "fresh": True, "closes": ("toggle", "esc", "click")},
    {"name": "settings", "chord": "SUPER+CTRL+I", "types": True, "fresh": False, "closes": ("toggle", "esc")},
    {"name": "theme", "chord": "SUPER+SHIFT+T", "types": False, "fresh": False, "closes": ("toggle", "esc")},
    {"name": "clipboard", "chord": "SUPER+V", "types": True, "fresh": True, "closes": ("toggle", "esc")},
)


def _panel_keys(sb, panel):
    if panel["name"] == "clipboard":
        return json.loads(sb.ipc("clipshelf", "keys"))
    keys = sb.dump().get("keys") or {}
    return keys if keys.get("inside") else {}


def _panel_open(sb, panel):
    if panel["name"] == "clipboard":
        return bool(_panel_keys(sb, panel).get("active"))
    return sb.ipc("island", "state").split(" ")[0] == panel["name"]


def _takes_keyboard(sb, panel, how):
    keys = sb.wait(f"the {panel['name']} to take the keyboard ({how})", lambda: (lambda k: k if k.get("active") else None)(_panel_keys(sb, panel)), timeout=3.0)
    if not panel["types"]:
        return {"focus": keys.get("item")}
    sb.input("text", "kb")
    typed = sb.wait(f"typing to reach the {panel['name']}'s field ({how})", lambda: (lambda k: k if k.get("editing") and k.get("chars", 0) >= 2 else None)(_panel_keys(sb, panel)), timeout=2.0)
    if panel["fresh"] and typed.get("chars") != 2:
        raise ScenarioFailed(f"the {panel['name']} kept its last search under the caret ({how}): typing added to it instead of replacing it")
    return {"focus": typed.get("item"), "chars": typed.get("chars")}


def _close_panel(sb, panel, how):
    if how == "toggle":
        sb.input("key", panel["chord"])
    elif how == "click":
        ox, oy, w, _h = sb.bar_origin()
        sb.click(ox + w + 40, oy + 700)
    else:
        for _ in range(3):
            sb.input("key", "Escape")
            time.sleep(0.25)
            if not _panel_open(sb, panel):
                break
    sb.wait(f"the {panel['name']} to close ({how})", lambda: not _panel_open(sb, panel), timeout=3.0)


def scenario_keyboard_panels(sb):
    sb.park()
    sb.call("launch", sb.sid, "--class", "kitty", "--", "kitty", "--title", "focus-under", "sh", "-c", "sleep 600")
    sb.park()
    try:
        for panel in KEYBOARD_PANELS:
            for how in panel["closes"]:
                def open_first(panel=panel, how=how):
                    sb.input("key", panel["chord"])
                    return _takes_keyboard(sb, panel, "opened")

                def reopen(panel=panel, how=how):
                    _close_panel(sb, panel, how)
                    sb.input("key", panel["chord"])
                    return _takes_keyboard(sb, panel, f"reopened after {how}")

                sb.step(f"{panel['name']}-open", open_first)
                sb.step(f"{panel['name']}-reopen-after-{how}", reopen)
                _close_panel(sb, panel, "toggle")
                sb.park()
    finally:
        sb.call("ipc", sb.sid, "island", "close")
        sb.park()


def _hypr(sb, what):
    reply = sb.call("hypr", sb.sid, what)
    if not reply.get("ok"):
        raise ScenarioFailed(f"hypr {what}: {reply.get('error', reply)}")
    return reply.get("data")


def _seat(sb):
    mons = [m for m in _hypr(sb, "monitors") or [] if not m.get("disabled")]
    win = _hypr(sb, "activewindow") or {}
    return {
        "focused": next((m["name"] for m in mons if m.get("focused")), None),
        "shown": {m["name"]: (m.get("activeWorkspace") or {}).get("id") for m in mons},
        "special": {m["name"]: m["specialWorkspace"]["name"] for m in mons if (m.get("specialWorkspace") or {}).get("name")},
        "keys": (win.get("workspace") or {}).get("id"),
        "boxes": {m["name"]: (m["x"], m["y"], m["width"] / m["scale"], m["height"] / m["scale"]) for m in mons},
    }


def _seat_becomes(sb, what, want, timeout=3.0):
    seen = {}

    def probe():
        seen.update(_seat(sb))
        return seen if want(seen) else None
    try:
        found = sb.wait(what, probe, timeout=timeout, every=0.15)
    except ScenarioFailed:
        raise ScenarioFailed(f"{what}: got focused={seen.get('focused')} shown={seen.get('shown')} keys={seen.get('keys')} special={seen.get('special')}")
    return {k: v for k, v in found.items() if k != "boxes"}


def _click_pill(on, name):
    frame = on.dump().get("frameBox") or [0, 0, 0, 0]
    ox, oy, _w, _h = on.bar_origin()
    on.move(ox + frame[0] + frame[2] + 30, oy + frame[1] + frame[3] / 2.0)

    def read():
        found = on.find(name)
        return found[0] if found else None
    box = _stable_box(on, read, f"the {name} pill on {on.output} to come out and settle")
    on.move(*on.to_global(box))
    box = _stable_box(on, read, f"the {name} pill on {on.output} to stay under the pointer")
    on.click(*on.to_global(box))
    return box


def scenario_workspace_pills(sb):
    seat = _seat(sb)
    outs = sorted(seat["boxes"], key=lambda o: (o != sb.output, o))
    if len(outs) < 2:
        raise ScenarioFailed("workspace-pills needs two screens (--monitors dual)")
    a, b = outs[0], outs[1]
    on = {a: sb, b: Sandbox(sb.sid, b, sb.out_dir)}
    base = {o: ((seat["shown"][o] or 1) - 1) // 10 * 10 for o in (a, b)}

    def body(o):
        x, y, w, h = _seat(sb)["boxes"][o]
        on[o].move(x + w / 2.0, y + h * 0.6)

    def windows():
        for o in (a, b):
            body(o)
            _seat_becomes(sb, f"{o} to take focus under the pointer", lambda s, o=o: s["focused"] == o)
            sb.call("launch", sb.sid, "--class", "kitty", "--", "kitty", "--title", f"pills-{o}", "sh", "-c", "sleep 600")
        return _seat_becomes(sb, "a window on each screen's first workspace", lambda s: s["keys"] == base[b] + 1)

    def go(o, ws, what, want):
        def act():
            box = _click_pill(on[o], f"ws-{ws}")
            return {"pill": box, **_seat_becomes(sb, what, want)}
        return act

    def lands(o, ws, keys=None):
        return lambda s: s["focused"] == o and s["shown"][o] == ws and o not in s["special"] and (keys is None or s["keys"] == keys)

    sb.step("windows", windows)
    sb.step("pill-a-other", go(a, base[a] + 3, f"workspace {base[a] + 3} on {a}", lands(a, base[a] + 3)))
    sb.step("pill-b-other", go(b, base[b] + 2, f"workspace {base[b] + 2} on {b}", lands(b, base[b] + 2)))
    sb.step("pill-a-back", go(a, base[a] + 1, f"workspace {base[a] + 1} on {a} with its window's keys", lands(a, base[a] + 1, base[a] + 1)))
    sb.step("pill-b-back", go(b, base[b] + 1, f"workspace {base[b] + 1} on {b} with its window's keys", lands(b, base[b] + 1, base[b] + 1)))
    sb.step("pill-a-current", go(a, base[a] + 1, f"the current pill on {a} to bring the keys back from {b}", lands(a, base[a] + 1, base[a] + 1)))
    sb.step("pill-b-current", go(b, base[b] + 1, f"the current pill on {b} to bring the keys back from {a}", lands(b, base[b] + 1, base[b] + 1)))

    def special():
        body(a)
        _seat_becomes(sb, f"{a} to take focus under the pointer", lambda s: s["focused"] == a)
        sb.input("key", "SUPER+S")
        _seat_becomes(sb, f"the scratchpad to open on {a}", lambda s: a in s["special"])
        return go(a, base[a] + 1, f"the current pill on {a} to close the scratchpad", lands(a, base[a] + 1, base[a] + 1))()

    sb.step("pill-closes-scratchpad", special)

    def dot():
        shown = _seat(sb)["shown"][b]
        box = _click_pill(on[a], f"wsdot-{shown}")
        return {"dot": box, **_seat_becomes(sb, f"{b}'s dot on {a}'s island to go to {b}", lands(b, shown, shown))}

    sb.step("dot-other-screen", dot)


NOTCH_PANELS = ("meeting", "agents", "notifications", "calendar")
NOTCH_HOLD_S = 1.2


def _island_state(sb):
    return sb.ipc("island", "state").split(" ")[0]


def scenario_panel_notch(sb):
    sb.park()
    sb.ipc("test", "agentStates", "working,waiting")
    sb.ipc("test", "meeting", "recording", "Release sync")
    try:
        for panel in NOTCH_PANELS:
            def open_and_enter(panel=panel):
                sb.park()
                sb.wait("the island to have no panel", lambda: _island_state(sb) == "none", timeout=4.0)
                sb.ipc("test", "preview", panel, sb.output)
                sb.wait(f"the {panel} panel to open", lambda: _island_state(sb) == panel, timeout=4.0)
                frame = _stable_box(sb, lambda: sb.dump().get("frameBox"), f"the {panel} panel to settle")
                ox, oy, _w, _h = sb.bar_origin()
                sb.move(ox + frame[0] + frame[2] / 2.0, oy + frame[1] + frame[3] * 0.6)
                sb.wait(f"the {panel} panel to report hover", lambda: sb.dump().get("hovered"))
                return {"frame": frame}

            def rest_on_notch(panel=panel):
                band = sb.wait("the notch's close band", lambda: (sb.find("notchBand") or [None])[0])
                x, y = sb.to_global(band)
                _ox, oy, _w, _h = sb.bar_origin()
                for where, at in (("its middle", y), ("the screen's edge", oy + band[1] + 1)):
                    sb.move(x, at)
                    time.sleep(NOTCH_HOLD_S)
                    d = sb.dump()
                    state = _island_state(sb)
                    if state != panel:
                        raise ScenarioFailed(f"the {panel} panel closed under a pointer resting on the notch at {where} (island: {state}, grown: {d.get('grown')})")
                    if not d.get("hovered"):
                        raise ScenarioFailed(f"the notch at {where} over the open {panel} panel took the hover from the island")
                return {"band": band, "hovered": d.get("hovered")}

            def close_from_notch(panel=panel):
                band = (sb.find("notchBand") or [None])[0]
                if not band:
                    raise ScenarioFailed("no close band over the notch")
                sb.click(*sb.to_global(band))
                sb.wait(f"the {panel} panel to close", lambda: _island_state(sb) == "none", timeout=4.0)
                time.sleep(NOTCH_HOLD_S)
                d = sb.dump()
                if d.get("grown") or d.get("near"):
                    raise ScenarioFailed(f"closing the {panel} panel from the notch grew the island again under the pointer")
                return {"grown": d.get("grown"), "near": d.get("near")}

            sb.step(f"{panel}-open", open_and_enter)
            sb.step(f"{panel}-pointer-on-notch-holds", rest_on_notch)
            sb.step(f"{panel}-notch-click-closes-to-rest", close_from_notch)
    finally:
        sb.call("ipc", sb.sid, "island", "close")
        sb.call("ipc", sb.sid, "test", "clear")
        sb.park()


def _overview(sb):
    return json.loads(sb.ipc("overview", "state"))


def _overview_settled(sb, what, want=lambda d: True, timeout=3.0):
    def probe():
        d = _overview(sb)
        return d if d.get("open") and d.get("settled") and d.get("here") and want(d) else None
    return sb.wait(what, probe, timeout=timeout)


def _overview_closed(sb, what, timeout=3.0):
    sb.wait(what, lambda: not _overview(sb).get("open"), timeout=timeout)


def _active(sb):
    return (_hypr(sb, "activewindow") or {}).get("address", "")


def _client(sb, address):
    return next((c for c in _hypr(sb, "clients") or [] if c.get("address") == address), None)


def _active_becomes(sb, what, address, timeout=3.0):
    seen = {}

    def probe():
        seen["active"] = _active(sb)
        return seen["active"] == address
    try:
        sb.wait(what, probe, timeout=timeout, every=0.15)
    except ScenarioFailed:
        raise ScenarioFailed(f"{what}: the active window is {seen.get('active') or 'none'}, not {address}")
    return {"active": address}


def _box_point(sb, box, part=0.4):
    mon = next(m for m in _hypr(sb, "monitors") or [] if m.get("name") == sb.output)
    return mon["x"] + box[0] + box[2] / 2.0, mon["y"] + box[1] + box[3] * part


def _card_box(d, address):
    return next((s["box"] for s in d.get("shown", []) if s["address"] == address and s.get("box")), None)


def scenario_mission_control(sb):
    sb.whole = True
    mon = next(m for m in _hypr(sb, "monitors") or [] if m.get("name") == sb.output)
    sb.move(mon["x"] + mon["width"] / mon["scale"] / 2.0, mon["y"] + mon["height"] / mon["scale"] * 0.6)
    made = {}
    for name in ("mc-a", "mc-b", "mc-c", "mc-min"):
        reply = sb.call("launch", sb.sid, "--class", "kitty", "--", "kitty", "-o", "confirm_os_window_close=0", "--title", name, "sh", "-c", "sleep 600")
        if not reply.get("ok"):
            raise ScenarioFailed(f"launch {name}: {reply.get('error', reply)}")
        made[name] = reply["address"]
    sb.input("key", "SUPER+O")
    sb.wait("mc-min to be minimized", lambda: ((_client(sb, made["mc-min"]) or {}).get("workspace") or {}).get("name") == "special:minimized")
    times = []

    def open_overview(want=lambda d: True, what="Mission Control to open and settle"):
        before = _active(sb)
        sb.input("key", "SUPER+TAB")
        d = _overview_settled(sb, what, want)
        times.append(d.get("openMs"))
        return before, d

    def opens():
        before, d = open_overview()
        if d["picked"] != before:
            raise ScenarioFailed(f"Mission Control opened with {d['picked']} picked, not the active window {before}")
        names = [s.get("name") for s in d["spaces"]]
        if "special:minimized" not in names:
            raise ScenarioFailed(f"no Minimized space in the strip: {names}")
        return {"openMs": d["openMs"], "shown": len(d["shown"]), "keys": d.get("keys")}

    def arrows_and_enter():
        d = _overview_settled(sb, "Mission Control to be open")
        first = d["picked"]
        sb.input("key", "Left")
        d = sb.wait("Left to pick another window", lambda: (lambda o: o if o["picked"] and o["picked"] != first else None)(_overview(sb)))
        sb.input("key", "Return")
        _overview_closed(sb, "Enter to close Mission Control")
        return {"picked": d["picked"], **_active_becomes(sb, "Enter to focus the picked window", d["picked"])}

    def esc_keeps_focus():
        before, _d = open_overview()
        sb.input("key", "Right")
        sb.input("key", "Escape")
        _overview_closed(sb, "Esc to close Mission Control")
        return _active_becomes(sb, "Esc to leave the focus where it was", before)

    def super_cycles():
        before, _d = open_overview()
        sb.input("key", "SUPER+TAB")
        d = sb.wait("a second Super+Tab to cycle", lambda: (lambda o: o if o.get("cycled") and o["picked"] != before else None)(_overview(sb)))
        sb.input("key", "Super_L")
        _overview_closed(sb, "letting go of Super to close Mission Control")
        return {"picked": d["picked"], **_active_becomes(sb, "letting go of Super to focus the cycled pick", d["picked"])}

    def typing_filters():
        open_overview()
        sb.input("text", "mc-b")
        d = sb.wait("typing to filter to one window", lambda: (lambda o: o if o["filter"] == 4 and len(o["shown"]) == 1 else None)(_overview(sb)))
        if d["shown"][0]["address"] != made["mc-b"]:
            raise ScenarioFailed(f"typing mc-b kept {d['shown'][0]['address']}, not {made['mc-b']}")
        sb.input("key", "Escape")
        d = sb.wait("Esc to clear the filter and stay open", lambda: (lambda o: o if o["open"] and o["filter"] == 0 else None)(_overview(sb)))
        sb.input("key", "Escape")
        _overview_closed(sb, "a second Esc to close Mission Control")
        return {"shown": len(d["shown"])}

    def shift_moves():
        _before, d = open_overview()
        address, ws = d["picked"], next(s["ws"] for s in d["shown"] if s["address"] == d["picked"])
        sb.input("key", "SHIFT+Right")
        sb.wait("Shift+Right to move the window to the next space", lambda: (_client(sb, address) or {}).get("workspace", {}).get("id") not in (None, ws))
        moved = _client(sb, address)["workspace"]["id"]
        sb.input("key", "SHIFT+Left")
        sb.wait("Shift+Left to bring it back", lambda: (_client(sb, address) or {}).get("workspace", {}).get("id") == ws)
        if not _overview(sb).get("open"):
            raise ScenarioFailed("moving a window closed Mission Control")
        sb.input("key", "Escape")
        _overview_closed(sb, "Esc to close Mission Control")
        return {"from": ws, "to": moved}

    def hover_and_click():
        _before, d = open_overview()
        target = next(s["address"] for s in d["shown"] if s["address"] != d["picked"] and s.get("box"))
        x, y = _box_point(sb, _card_box(d, target))
        sb.move(x - 40, y - 40)
        sb.move(x, y)
        sb.wait("hovering a card after moving to pick it", lambda: _overview(sb)["picked"] == target)
        sb.click(x, y)
        _overview_closed(sb, "a click on a card to close Mission Control")
        return {"clicked": target, **_active_becomes(sb, "a click to focus the clicked card", target)}

    def drag_to_new_space():
        _before, d = open_overview()
        address = made["mc-c"]
        box, plus = _card_box(d, address), d.get("plus")
        if not box or not plus:
            raise ScenarioFailed(f"no card for mc-c ({box}) or no + tile ({plus}) to drag to")
        x1, y1 = _box_point(sb, box)
        x2, y2 = _box_point(sb, plus, 0.5)
        ws = _client(sb, address)["workspace"]["id"]
        sb.drag(x1, y1, x2, y2, 450)
        sb.wait("dropping a card on + to move it to a new space", lambda: (_client(sb, address) or {}).get("workspace", {}).get("id") not in (None, ws))
        moved = _client(sb, address)["workspace"]["id"]
        sb.wait("the drop to keep Mission Control open", lambda: _overview(sb).get("open"))
        return {"to": moved}

    def middle_click_closes():
        d = _overview_settled(sb, "Mission Control to be open", lambda o: _card_box(o, made["mc-a"]))
        x, y = _box_point(sb, _card_box(d, made["mc-a"]))
        sb.move(x - 40, y - 40)
        sb.move(x, y)
        sb.wait("the pointer to count as moved", lambda: _overview(sb).get("pointerMoved"))
        sb.input("click", round(x, 3), round(y, 3), "--button", "middle")
        sb.wait("a middle-click to close mc-a", lambda: _client(sb, made["mc-a"]) is None)
        if not _overview(sb).get("open"):
            raise ScenarioFailed("closing a window closed Mission Control")
        sb.input("key", "Escape")
        _overview_closed(sb, "Esc to close Mission Control")
        return {}

    def minimized_restores():
        open_overview()
        for _ in range(4):
            if _overview(sb)["zone"] == "spaces":
                break
            sb.input("key", "Up")
        for _ in range(8):
            o = _overview(sb)
            if next((s for s in o["spaces"] if s["id"] == o["view"] and s.get("name") == "special:minimized"), None):
                break
            sb.input("key", "Right")
        sb.input("key", "Down")
        sb.wait("Down to pick the minimized window", lambda: _overview(sb)["picked"] == made["mc-min"])
        sb.input("key", "Return")
        _overview_closed(sb, "Enter to close Mission Control")
        done = _active_becomes(sb, "Enter on a minimized window to bring it back with focus", made["mc-min"])
        where = (_client(sb, made["mc-min"]) or {}).get("workspace", {}).get("name")
        if str(where).startswith("special:"):
            raise ScenarioFailed(f"the restored window stayed on {where}")
        return {"to": where, **done}

    try:
        sb.step("opens-on-the-active-window", opens)
        sb.step("arrows-then-enter-focus", arrows_and_enter)
        sb.step("esc-keeps-focus", esc_keeps_focus)
        sb.step("super-tab-cycles-release-goes", super_cycles)
        sb.step("typing-filters", typing_filters)
        sb.step("shift-arrows-move", shift_moves)
        sb.step("hover-then-click-goes", hover_and_click)
        sb.step("drag-onto-plus", drag_to_new_space)
        sb.step("middle-click-closes", middle_click_closes)
        sb.step("minimized-restores", minimized_restores)
        sb.steps.append({"step": "open-times", "ok": True, "png": sb.steps[0]["png"], "openMs": times})
    finally:
        if _overview(sb).get("open"):
            sb.input("key", "Escape")
            sb.input("key", "Escape")
WALK_PANELS = (
    {"name": "launcher", "chord": "SUPER+A"},
    {"name": "settings", "chord": "SUPER+CTRL+I", "act": ("Down", None)},
    {"name": "theme", "chord": "SUPER+SHIFT+T", "act": ("Right", None)},
    {"name": "keys", "chord": "SUPER+slash"},
    {"name": "notifications", "chord": "SUPER+N"},
    {"name": "controls", "chord": "SUPER+CTRL+space"},
    {"name": "agents", "chord": "SUPER+SHIFT+N", "act": ("ALT+3", "system")},
    {"name": "calendar", "chord": "SUPER+ALT+C", "act": ("CTRL+Tab", None)},
    {"name": "power", "chord": "SUPER+BACKSPACE"},
    {"name": "updates", "chord": "SUPER+CTRL+SHIFT+U"},
    {"name": "clipboard", "chord": "SUPER+V"},
)
WALK_TABS = 10
TYPED_TITLE = "keys-back:"


def _focus_now(sb, panel):
    if panel["name"] == "clipboard":
        k = json.loads(sb.ipc("clipshelf", "keys"))
        return k.get("focus") or {}, k
    d = sb.dump()
    return d.get("focus") or {}, d.get("keys") or {}


def _good_stop(where, focus):
    if not focus.get("name"):
        raise ScenarioFailed(f"{where}: the focused control has no name")
    if not focus.get("shown"):
        raise ScenarioFailed(f"{where}: focus is on something not shown ({focus.get('name')})")
    if not focus.get("ring"):
        raise ScenarioFailed(f"{where}: no focus ring on {focus.get('name')}")


def _window_title(sb):
    for c in _hypr(sb, "clients") or []:
        if c.get("class") == "kitty":
            return c.get("title_untrusted") or c.get("title") or ""
    return ""


def _keys_back_to_window(sb, panel, n):
    word = f"k{n}"
    sb.input("text", word)
    sb.input("key", "Return")
    sb.wait(f"typing to reach the window under the {panel['name']} after it closed", lambda: _window_title(sb) == TYPED_TITLE + word, timeout=3.0)
    return {"window": TYPED_TITLE + word}


def _walk_panel(sb, panel, n):
    def opened():
        sb.input("key", panel["chord"])
        sb.wait(f"the {panel['name']} to open", lambda: _panel_open(sb, panel), timeout=3.0)
        _, keys = sb.wait(f"the {panel['name']} to take the keyboard", lambda: (lambda f, k: (f, k) if k.get("active") and f.get("name") else None)(*_focus_now(sb, panel)), timeout=3.0)
        focus, _ = _focus_now(sb, panel)
        _good_stop(f"{panel['name']} on opening", focus)
        return {"first": focus.get("name"), "item": keys.get("item")}

    def tabbed():
        names = []
        for i in range(WALK_TABS):
            sb.input("key", "Tab")
            time.sleep(0.12)
            focus, keys = _focus_now(sb, panel)
            if not keys.get("active"):
                raise ScenarioFailed(f"{panel['name']}: Tab {i + 1} took the keyboard away from the panel")
            _good_stop(f"{panel['name']} after Tab {i + 1}", focus)
            names.append(focus.get("name"))
        if len(names) >= 3 and len(set(names)) >= 3:
            sb.input("key", "SHIFT+Tab")
            time.sleep(0.12)
            back, _ = _focus_now(sb, panel)
            if back.get("name") != names[-2]:
                raise ScenarioFailed(f"{panel['name']}: Shift+Tab from {names[-1]!r} went to {back.get('name')!r}, not {names[-2]!r}")
        return {"stops": names}

    def acted():
        key, then = panel["act"]
        sb.input("key", key)
        if then:
            sb.wait(f"{key} to switch the island to {then}", lambda: sb.ipc("island", "state").split(" ")[0] == then, timeout=3.0)
        time.sleep(0.15)
        focus, keys = _focus_now(sb, panel)
        if not keys.get("active"):
            raise ScenarioFailed(f"{panel['name']}: {key} lost the keyboard")
        if focus.get("name"):
            _good_stop(f"{panel['name']} after {key}", focus)
        return {"key": key, "focus": focus.get("name")}

    def closed():
        presses = 0
        for _ in range(5):
            sb.input("key", "Escape")
            presses += 1
            time.sleep(0.25)
            if not _panel_open(sb, panel):
                break
        sb.wait(f"Esc to close the {panel['name']}", lambda: not _panel_open(sb, panel), timeout=3.0)
        return {"escapes": presses, **_keys_back_to_window(sb, panel, n)}

    sb.step(f"{panel['name']}-open", opened)
    sb.step(f"{panel['name']}-tab-walk", tabbed)
    if panel.get("act"):
        sb.step(f"{panel['name']}-act", acted)
    sb.step(f"{panel['name']}-esc-gives-keys-back", closed)


def scenario_keyboard_walk(sb):
    sb.park()
    script = f'while IFS= read -r l; do printf "\\033]2;{TYPED_TITLE}%s\\007" "$l"; done'
    sb.call("launch", sb.sid, "--class", "kitty", "--", "kitty", "sh", "-c", script)
    sb.wait("the window under the panels", lambda: _window_title(sb) != "", timeout=8.0)
    sb.park()
    try:
        for n, panel in enumerate(WALK_PANELS):
            _walk_panel(sb, panel, n)
            sb.park()
    finally:
        sb.call("ipc", sb.sid, "island", "close")
        sb.park()


SCENARIOS = {
    "notch": scenario_notch,
    "bluetooth-forget": scenario_bluetooth_forget,
    "hover-cards": scenario_hover_cards,
    "memory": scenario_memory,
    "dictation-stack": scenario_dictation_stack,
    "keyboard-panels": scenario_keyboard_panels,
    "workspace-pills": scenario_workspace_pills,
    "panel-notch": scenario_panel_notch,
    "mission-control": scenario_mission_control,
    "keyboard-walk": scenario_keyboard_walk,
}

SCENARIO_MONITORS = {"workspace-pills": "dual", "mission-control": "dual"}


def cache_root():
    from kuwai_sandbox_session import cache_root as root
    return root()


def run(name, sid=None, monitors=None, worktree=".", output=None, out_dir=None, keep=False):
    if name not in SCENARIOS:
        return {"ok": False, "error": {"code": "no_such_scenario", "message": f"no scenario {name!r}", "hint": "one of: " + ", ".join(sorted(SCENARIOS))}}
    started = None
    probe = Sandbox(sid or "", output or "", out_dir or ".")
    if not sid:
        reply = probe.call("start", "--worktree", worktree, "--monitors", monitors or SCENARIO_MONITORS.get(name, "single"), timeout=120.0)
        if not reply.get("ok"):
            return {"ok": False, "scenario": name, "error": reply.get("error", reply)}
        sid = started = reply["id"]
    try:
        status = probe.call("hypr", sid, "monitors")
        mons = [m for m in (status.get("data") or []) if not m.get("disabled")]
        if not output:
            output = mons[0]["name"] if mons else "HEADLESS-1"
        scale = next((m.get("scale") for m in mons if m.get("name") == output), None)
        if out_dir is None:
            out_dir = cache_root() / "captures" / f"{name}-{sid}-{time.strftime('%Y%m%d-%H%M%S')}"
        out = Path(out_dir)
        out.mkdir(parents=True, exist_ok=True)
        sb = Sandbox(sid, output, out)
        sb.call("ipc", sid, "test", "quiet", "on")
        selftest = sb.call("selftest", sid, "--output", output)
        result = {"scenario": name, "id": sid, "output": output, "scale": scale, "out": str(out),
                  "pointer": {"ok": selftest.get("ok"), "max_err": selftest.get("max_err")}}
        if not selftest.get("ok"):
            result.update(ok=False, error={"code": "pointer_off_target", "message": "the pointer self-test failed; the scenario would not be meaningful"},
                          selftest=selftest)
            return result
        try:
            SCENARIOS[name](sb)
            result["ok"] = True
        except ScenarioFailed as exc:
            result.update(ok=False, error={"code": "scenario_failed", "message": str(exc)})
        result["steps"] = sb.steps
        (out / "result.json").write_text(json.dumps(result, indent=1) + "\n", encoding="utf-8")
        return result
    finally:
        if started and not keep:
            probe.call("stop", started)
