"""A fake Hyprland + kuwai shell for kuwai act: a pure state reducer, a virtual clock and an event queue.

It answers the executor's backend calls (snapshot, dispatch, watch, ipc, audio, media) the way the
real desktop does, and only for the dispatch forms kuwai act emits: anything else is refused and
logged, so a test can prove nothing unexpected reached the compositor. Faults: effect delays,
event reordering, hot-unplug, windows that close (stale ids), focus theft, launches that fail
or arrive late.
"""
import hashlib
import json
import re

SEL_ADDR = r'"address:(0x[0-9a-f]+)"'


class FakeWatch:
    def __init__(self, hy):
        self.hy = hy
        self.cursor = len(hy.events)

    def __enter__(self):
        self.hy.watchers += 1
        return self

    def __exit__(self, *exc):
        self.hy.watchers -= 1
        return False

    def next(self, timeout_s, wanted=()):
        hy = self.hy
        deadline = hy.t + max(0.0, timeout_s)
        while True:
            hy._run_due()
            while self.cursor < len(hy.events):
                t, name = hy.events[self.cursor]
                if t > hy.t:
                    break
                self.cursor += 1
                if not wanted or name in wanted:
                    return name
            nxt = [p[0] for p in hy.pending] + [e[0] for e in hy.events[self.cursor:]]
            later = min([x for x in nxt if x > hy.t] or [deadline])
            if later >= deadline:
                hy.t = deadline
                hy._run_due()
                return None
            hy.t = later


class FakeHypr:
    def __init__(self, monitors=None, model="per_screen", apps=None, locked=False, sharing="0"):
        self.t = 0.0
        self.wall0 = 1797280000000
        self.seq = 0
        self.pending = []
        self.events = []
        self.watchers = 0
        self.log = []
        self.rejected = []
        self.ipc_log = []
        self.held = {"dnd": False, "awake": False}
        self.look = "auto"
        self.timer_list = []
        self.agents_waiting = False
        self.buttons = ()
        self.pressed = []
        self.model = model
        self.effect_delay = 0.0
        self.reorder = False
        self.dispatch_cost = 0.001
        self.ipc_cost = 0.08
        self.snapshot_cost = 0.001
        self.launch_delay = {}
        self.launch_fail = set()
        self.dispatch_fail = []
        self.kuwai_lua = model != "global"
        self.shell_up = True
        self.next_addr = 0x5000
        self.next_pid = 4000
        self.mons = []
        for i, spec in enumerate(monitors or [("HEADLESS-1", 0, 0, 1920, 1080, 1.0)]):
            name, x, y, w, h, scale = spec
            self.mons.append({"id": i, "name": name, "x": x, "y": y, "width": w, "height": h, "scale": scale,
                              "focused": i == 0, "special": None})
        self.bases = {}
        internal = any(re.match(r"^(eDP|LVDS|DSI)", m["name"]) for m in self.mons)
        nxt = 1 if internal else 0
        for m in self.mons:
            if model == "global":
                self.bases[m["name"]] = 0
            elif re.match(r"^(eDP|LVDS|DSI)", m["name"]):
                self.bases[m["name"]] = 0
            else:
                self.bases[m["name"]] = nxt * 10
                nxt += 1
        self.ws = {}
        self.shown = {}
        self.prev = {}
        for i, m in enumerate(self.mons):
            wid = (self.bases[m["name"]] + 1) if model != "global" else i + 1
            self.ws[wid] = m["name"]
            self.shown[m["name"]] = wid
        self.clients = []
        self.active = None
        self.history = []
        self.session = {"v": 1, "locked": locked, "keyboard_panel": False, "open_panel": "", "theme": "kuwai-night",
                        "palette_path": "/nonexistent/palette.json", "updated_at_ms": self.wall0}
        self.sharing = sharing
        self.extra_kstate = {}
        self.app_list = list(apps if apps is not None else [
            {"id": "kitty", "name": "kitty", "startup_class": ""},
            {"id": "google-chrome", "name": "Google Chrome", "startup_class": "google-chrome"},
            {"id": "firefox", "name": "Firefox", "startup_class": "firefox"},
            {"id": "org.gnome.Nautilus", "name": "Files", "startup_class": ""},
        ])
        self.volume_state = {"level": 40, "muted": False}
        self.player = {"status": "Paused", "track": "t1"}
        self.audio = True
        self.ui_controls = []

    def emit(self, *names):
        names = list(names)
        if self.reorder:
            names.reverse()
        for n in names:
            self.events.append((self.t, n))

    def later(self, delay, fn):
        self.seq += 1
        self.pending.append((self.t + delay, self.seq, fn))
        self.pending.sort()

    def _run_due(self):
        while self.pending and self.pending[0][0] <= self.t:
            _, _, fn = self.pending.pop(0)
            fn()

    def advance(self, s):
        self.t += s
        self._run_due()

    def mon(self, name):
        return next((m for m in self.mons if m["name"] == name), None)

    def focused_mon(self):
        return next((m for m in self.mons if m["focused"]), self.mons[0] if self.mons else None)

    def client(self, addr):
        return next((c for c in self.clients if c["address"] == addr), None)

    def ws_monitor(self, wid):
        if wid in self.ws and self.mon(self.ws[wid]):
            return self.ws[wid]
        if self.model != "global":
            for name, base in self.bases.items():
                if base < wid <= base + 10 and self.mon(name):
                    return name
        fm = self.focused_mon()
        return fm["name"] if fm else None

    def _focus_mon(self, name):
        for m in self.mons:
            m["focused"] = m["name"] == name

    def _touch(self, addr):
        if addr in self.history:
            self.history.remove(addr)
        if addr:
            self.history.insert(0, addr)

    def _set_active(self, addr):
        if self.active != addr:
            self.active = addr
            self._touch(addr)
            self.emit("activewindow", "activewindowv2")

    def _last_on(self, wid):
        for a in self.history:
            c = self.client(a)
            if c and c["workspace"] == wid:
                return a
        c = next((c for c in self.clients if c["workspace"] == wid), None)
        return c["address"] if c else None

    def _show(self, mon_name, wid, focus=True):
        cur = self.shown.get(mon_name)
        if cur != wid:
            self.prev[mon_name] = cur
            self.ws[wid] = mon_name
            for other, w in list(self.shown.items()):
                if other != mon_name and w == wid:
                    self.shown[other] = self.prev.get(other) or (self.bases.get(other, 0) + 1)
            self.shown[mon_name] = wid
            self.emit("workspace", "workspacev2")
        if focus:
            was = self.focused_mon()
            self._focus_mon(mon_name)
            if not was or was["name"] != mon_name:
                self.emit("focusedmon", "focusedmonv2")
            self._set_active(self._last_on(wid))

    def _effect(self, fn):
        if self.effect_delay > 0:
            self.later(self.effect_delay, fn)
        else:
            fn()

    def has_kuwai_lua(self):
        return self.kuwai_lua

    def dispatch(self, lua):
        self.t += self.dispatch_cost
        self._run_due()
        self.log.append(lua)
        for pat in self.dispatch_fail:
            if re.search(pat, lua):
                return False
        m = re.fullmatch(r'kuwai\.desktop\((\d+), "([A-Za-z0-9_.-]+)"\)', lua)
        if m and self.kuwai_lua:
            n, name = int(m.group(1)), m.group(2)
            if not self.mon(name):
                return True
            if self.model == "desktops":
                def go():
                    for o in self.mons:
                        if o["name"] != name:
                            self._show(o["name"], self.bases[o["name"]] + n, focus=False)
                    self._show(name, self.bases[name] + n)
                self._effect(go)
            else:
                self._effect(lambda: self._show(name, self.bases[name] + n))
            return True
        m = re.fullmatch(r'kuwai\.show_ws\("([A-Za-z0-9_.-]+)", (-?\d+)\)', lua)
        if m and self.kuwai_lua:
            name, wid = m.group(1), int(m.group(2))
            if self.mon(name):
                self._effect(lambda: self._show(name, wid))
            return True
        if lua in ('hl.dsp.focus({ workspace = "previous_per_monitor" })', 'kuwai.ws_back()'):
            fm = self.focused_mon()
            p = self.prev.get(fm["name"]) if fm else None
            if p:
                self._effect(lambda: self._show(fm["name"], p))
            return True
        m = re.fullmatch(r"hl\.dsp\.focus\(\{ workspace = (-?\d+) \}\)", lua)
        if m:
            wid = int(m.group(1))
            self._effect(lambda: self._show(self.ws_monitor(wid), wid))
            return True
        m = re.fullmatch(r'hl\.dsp\.focus\(\{ monitor = "([A-Za-z0-9_.-]+)" \}\)', lua)
        if m:
            name = m.group(1)
            if not self.mon(name):
                return False
            def fmon():
                was = self.focused_mon()
                self._focus_mon(name)
                if not was or was["name"] != name:
                    self.emit("focusedmon", "focusedmonv2")
                self._set_active(self._last_on(self.shown[name]))
            self._effect(fmon)
            return True
        m = re.fullmatch(r"hl\.dsp\.focus\(\{ window = " + SEL_ADDR + r" \}\)", lua)
        if m:
            addr = m.group(1)
            if not self.client(addr):
                return False
            def fwin():
                c = self.client(addr)
                if not c:
                    return
                mon = self.ws_monitor(c["workspace"])
                self._show(mon, c["workspace"], focus=False)
                was = self.focused_mon()
                self._focus_mon(mon)
                if not was or was["name"] != mon:
                    self.emit("focusedmon", "focusedmonv2")
                self._set_active(addr)
            self._effect(fwin)
            return True
        m = re.fullmatch(r"hl\.dsp\.window\.move\(\{ window = " + SEL_ADDR + r", workspace = (-?\d+), follow = false \}\)", lua)
        if m:
            addr, wid = m.group(1), int(m.group(2))
            if not self.client(addr):
                return False
            self._effect(lambda: self._move(addr, wid))
            return True
        m = re.fullmatch(r'hl\.dsp\.window\.move\(\{ window = ' + SEL_ADDR + r', monitor = "([A-Za-z0-9_.-]+)" \}\)', lua)
        if m:
            addr, name = m.group(1), m.group(2)
            if not self.client(addr) or not self.mon(name):
                return False
            self._effect(lambda: self._move(addr, self.shown[name]))
            return True
        m = re.fullmatch(r"hl\.dsp\.window\.move\(\{ window = " + SEL_ADDR + r", x = (-?\d+), y = (-?\d+) \}\)", lua)
        if m:
            addr = m.group(1)
            c = self.client(addr)
            if not c:
                return False
            c["at"] = [int(m.group(2)), int(m.group(3))]
            self.emit("movewindowv2")
            return True
        m = re.fullmatch(r'hl\.dsp\.window\.fullscreen\(\{ mode = "(fullscreen|maximized)", window = ' + SEL_ADDR + r" \}\)", lua)
        if m:
            c = self.client(m.group(2))
            if not c:
                return False
            def fs():
                c["fullscreen"] = 0 if c["fullscreen"] else (2 if m.group(1) == "fullscreen" else 1)
                self.emit("fullscreen")
            self._effect(fs)
            return True
        m = re.fullmatch(r'hl\.dsp\.window\.float\(\{ window = ' + SEL_ADDR + r', action = "(enable|disable)" \}\)', lua)
        if m:
            c = self.client(m.group(1))
            if not c:
                return False
            def fl():
                c["floating"] = m.group(2) == "enable"
                self.emit("changefloatingmode")
            self._effect(fl)
            return True
        m = re.fullmatch(r"hl\.dsp\.window\.center\(\{ window = " + SEL_ADDR + r" \}\)", lua)
        if m:
            c = self.client(m.group(1))
            if not c:
                return False
            if c["floating"]:
                mon = self.mon(self.ws_monitor(c["workspace"]))
                lw = mon["width"] / mon["scale"]
                lh = mon["height"] / mon["scale"]
                c["at"] = [int(mon["x"] + lw / 2 - c["size"][0] / 2), int(mon["y"] + lh / 2 - c["size"][1] / 2)]
                self.emit("movewindowv2")
            return True
        if lua == 'hl.dsp.global("kuwai:clipboard")':
            self.session["open_panel"] = "" if self.session["open_panel"] == "clipboard" else "clipboard"
            self.session["keyboard_panel"] = bool(self.session["open_panel"])
            return True
        self.rejected.append(lua)
        return False

    def _move(self, addr, wid):
        c = self.client(addr)
        if not c:
            return
        c["workspace"] = wid
        self.ws.setdefault(wid, self.ws_monitor(wid))
        self.emit("movewindow", "movewindowv2")
        if self.active == addr:
            fm = self.focused_mon()
            if fm and self.shown.get(fm["name"]) != wid:
                self._set_active(self._last_on(self.shown[fm["name"]]))

    def add_window(self, cls, wid=None, title="", floating=False, size=(800, 600), focus=True):
        self.next_addr += 0x10
        self.next_pid += 1
        addr = hex(self.next_addr)
        fm = self.focused_mon()
        wid = self.shown[fm["name"]] if wid is None else wid
        self.ws.setdefault(wid, self.ws_monitor(wid))
        mon = self.mon(self.ws_monitor(wid))
        self.clients.append({"address": addr, "class": cls, "initialClass": cls, "title": title, "workspace": wid,
                             "floating": floating, "fullscreen": 0, "pid": self.next_pid,
                             "at": [mon["x"] + 10, mon["y"] + 40], "size": list(size)})
        self.emit("openwindow")
        if focus and self.shown.get(mon["name"]) == wid:
            self._focus_mon(mon["name"])
            self._set_active(addr)
        else:
            self._touch(addr)
            self.history.remove(addr)
            self.history.append(addr)
        return addr

    def close(self, addr, at=0.0):
        def go():
            c = self.client(addr)
            if not c:
                return
            self.clients.remove(c)
            if addr in self.history:
                self.history.remove(addr)
            self.emit("closewindow")
            if self.active == addr:
                fm = self.focused_mon()
                self.active = None
                self._set_active(self._last_on(self.shown[fm["name"]]) if fm else None)
        self.later(at, go) if at else go()

    def steal_focus(self, addr, at=0.0):
        def go():
            c = self.client(addr)
            if c:
                mon = self.ws_monitor(c["workspace"])
                self._show(mon, c["workspace"], focus=True)
                self._set_active(addr)
        self.later(at, go) if at else go()

    def unplug(self, name, at=0.0):
        def go():
            m = self.mon(name)
            if not m or len(self.mons) < 2:
                return
            self.mons.remove(m)
            rest = self.mons[0]
            for wid, mon in list(self.ws.items()):
                if mon == name:
                    self.ws[wid] = rest["name"]
            self.shown.pop(name, None)
            if m["focused"]:
                self._focus_mon(rest["name"])
                self._set_active(self._last_on(self.shown[rest["name"]]))
            self.emit("monitorremoved", "monitorremovedv2")
        self.later(at, go) if at else go()

    def snapshot(self):
        self.t += self.snapshot_cost
        self._run_due()
        order = {a: i for i, a in enumerate(self.history)}
        mid = {m["name"]: m["id"] for m in self.mons}
        mons = []
        for m in self.mons:
            wid = self.shown[m["name"]]
            mons.append({"id": m["id"], "name": m["name"], "description": "Fake " + m["name"], "x": m["x"], "y": m["y"],
                         "width": m["width"], "height": m["height"], "scale": m["scale"], "focused": m["focused"],
                         "activeWorkspace": {"id": wid, "name": str(wid)},
                         "specialWorkspace": {"id": 0, "name": m["special"] or ""}, "disabled": False})
        used = set(self.shown.values()) | {c["workspace"] for c in self.clients}
        wss = []
        for wid in sorted(used):
            mon = self.ws_monitor(wid)
            wss.append({"id": wid, "name": str(wid), "monitor": mon, "monitorID": mid.get(mon, -1)})
        cls = []
        for c in self.clients:
            mon = self.ws_monitor(c["workspace"])
            cls.append({"address": c["address"], "class": c["class"], "initialClass": c["initialClass"], "title": c["title"],
                        "workspace": {"id": c["workspace"], "name": str(c["workspace"])}, "monitor": mid.get(mon, -1),
                        "floating": c["floating"], "fullscreen": c["fullscreen"], "pid": c["pid"], "at": list(c["at"]),
                        "size": list(c["size"]), "focusHistoryID": order.get(c["address"], 99), "mapped": True,
                        "hidden": False, "xwayland": False, "pinned": False})
        kstate = {}
        if self.kuwai_lua:
            kstate["workspace_model"] = self.model
            for name, b in self.bases.items():
                kstate["wsbase." + name] = str(b)
        if self.sharing is not None:
            kstate["sharing"] = self.sharing
        kstate.update(self.extra_kstate)
        return {"monitors": mons, "workspaces": wss, "clients": cls,
                "activewindow": {"address": self.active} if self.active else {},
                "kstate": kstate, "session": dict(self.session) if self.shell_up else None, "now_ms": self.wall_ms()}

    def watch(self):
        return FakeWatch(self)

    def now(self):
        return self.t

    def wall_ms(self):
        return self.wall0 + int(self.t * 1000)

    def apps(self):
        return list(self.app_list)

    def shell_running(self):
        return self.shell_up

    def ipc(self, target, fn, *args):
        self.t += self.ipc_cost
        self._run_due()
        self.ipc_log.append((target, fn) + tuple(args))
        if not self.shell_up:
            return False, ""
        if target == "apps" and fn == "open":
            app = next((a for a in self.app_list if a["id"] == args[0]), None)
            if app is None:
                return True, "false\n"
            if app["id"] in self.launch_fail:
                return True, "true\n"
            cls = app.get("startup_class") or app["id"]
            self.later(self.launch_delay.get(app["id"], 0.35), lambda: self.add_window(cls, title="New " + app["name"]))
            return True, "true\n"
        if target == "island":
            if fn == "open" and args:
                self._panel(args[0])
            elif fn == "settings":
                self._panel("settings")
            elif fn == "toggle" and args:
                self._panel("" if self.session["open_panel"] == args[0] else args[0])
            elif fn == "close":
                self._panel("")
            elif fn == "state":
                return True, (self.session["open_panel"] or "none") + "\n"
            return True, ""
        if target == "center":
            if fn == "open":
                self._panel(args[0])
            elif fn == "toggle":
                self._panel("" if self.session["open_panel"] == args[0] else args[0])
            elif fn == "close":
                self._panel("")
            return True, ""
        if target == "assistant":
            self._panel({"open": "assistant", "close": ""}.get(fn, "" if self.session["open_panel"] == "assistant" else "assistant"))
            return True, ""
        if target == "lock":
            if fn == "lock":
                self.later(0.2, lambda: self.session.update(locked=True))
                return True, ""
            if fn == "state":
                return True, ("locked" if self.session["locked"] else "unlocked") + "\n"
        if (target, fn) == ("agents", "go"):
            self.agents_waiting and self._panel("agents")
            return True, ""
        if target == "ui" and fn in ("snapshot", "query"):
            return True, json.dumps(self._ui_snapshot(args[0] if args else "{}"), separators=(",", ":")) + "\n"
        return False, ""

    def _ui_snapshot(self, raw_opts):
        try:
            opts = json.loads(raw_opts) if raw_opts else {}
        except ValueError:
            opts = {}
        fmt = "json" if opts.get("format") == "json" else "compact"
        if self.session.get("locked"):
            return {"v": 1, "locked": True, "etag": "locked", "total": 0, "controls": []} if fmt == "json" else {"v": 1, "locked": True, "etag": "locked", "total": 0, "text": ""}
        panel = str(opts.get("panel") or "").strip().lower()
        needle = str(opts.get("query") or "").strip().lower()
        offset = max(0, int(opts.get("from") or 0))
        limit = max(1, min(200, int(opts.get("limit") or 50)))
        redact = bool(opts.get("redactUntrusted"))
        rows = []
        for c in self.ui_controls:
            if c.get("hidden"):
                continue
            if panel and str(c.get("panel") or "").lower() != panel:
                continue
            name_raw = str(c.get("name") or "")
            if not name_raw:
                continue
            ref = str(c.get("ref") or "")
            role = str(c.get("role") or "control")
            if needle and needle not in (ref + " " + name_raw + " " + role).lower():
                continue
            entry = {
                "ref": ref,
                "panel": str(c.get("panel") or ""),
                "role": role,
                "name": ({"untrusted": True, "withheld": "privacy"} if redact else {"untrusted": True, "text": name_raw, "truncated": False}) if c.get("untrusted") else name_raw,
                "enabled": c.get("enabled", True),
                "actions": list(c.get("actions") or []),
                "confirm": str(c.get("confirm") or ""),
                "secret": bool(c.get("secret")),
            }
            if not entry["secret"] and "value" in c:
                entry["value"] = c["value"]
            rows.append(entry)
        total = len(rows)
        page = rows[offset:offset + limit]
        more = max(0, total - (offset + len(page)))
        etag = "u1-" + hashlib.sha256(json.dumps({"total": total, "from": offset, "more": more, "items": page}, sort_keys=True, separators=(",", ":")).encode()).hexdigest()[:16]
        if opts.get("since") and opts.get("since") == etag:
            return {"v": 1, "unchanged": True, "etag": etag}
        if fmt == "json":
            res = {"v": 1, "etag": etag, "total": total, "controls": page}
        else:
            lines = []
            for e in page:
                nm = e["name"]
                nm_s = "untrusted(withheld)" if isinstance(nm, dict) and nm.get("withheld") else (f'untrusted({json.dumps(nm["text"])})' if isinstance(nm, dict) else json.dumps(nm))
                parts = [e["ref"], f'[{e["role"]}]', nm_s]
                if e["secret"]:
                    parts.append("=***")
                elif "value" in e and e["value"] not in (None, ""):
                    parts.append("=" + json.dumps(e["value"]))
                if e["actions"]:
                    parts.append("(" + ",".join(e["actions"]) + ")")
                if not e["enabled"]:
                    parts.append("disabled")
                if e["secret"]:
                    parts.append("secret")
                if e["confirm"]:
                    parts.append("confirm:" + json.dumps(e["confirm"]))
                lines.append(" ".join(parts))
            res = {"v": 1, "etag": etag, "total": total, "text": "\n".join(lines)}
        if more > 0:
            res["more"] = more
        if panel:
            res["panel"] = panel
        return res

    def _panel(self, name):
        self.session["open_panel"] = name
        self.session["keyboard_panel"] = bool(name)

    def volume(self):
        return dict(self.volume_state) if self.audio else None

    def set_volume(self, level):
        if not self.audio:
            return False
        self.volume_state["level"] = max(0, min(100, int(level)))
        return True

    def set_mute(self, on):
        if not self.audio:
            return False
        self.volume_state["muted"] = bool(on)
        return True

    def media(self):
        return dict(self.player) if self.player else None

    def media_cmd(self, cmd):
        if not self.player:
            return False
        if cmd == "play":
            self.player["status"] = "Playing"
        elif cmd == "pause":
            self.player["status"] = "Paused"
        elif cmd == "play-pause":
            self.player["status"] = "Paused" if self.player["status"] == "Playing" else "Playing"
        else:
            self.player["track"] = self.player["track"] + ("+" if cmd == "next" else "-")
        return True

    def dnd(self):
        return self.held["dnd"]

    def set_dnd(self, on):
        self.held["dnd"] = on
        return True

    def awake(self):
        return self.held["awake"]

    def set_awake(self, on):
        self.held["awake"] = on
        return True

    def appearance(self):
        return self.look

    def set_appearance(self, mode):
        self.look = mode
        return True

    def timers(self):
        return [dict(t) for t in self.timer_list]

    def start_timer(self, seconds):
        self.timer_list.append({"id": len(self.timer_list) + 100, "seconds": seconds})
        return True

    def cancel_timer(self, timer):
        before = len(self.timer_list)
        self.timer_list = [t for t in self.timer_list if t["id"] != timer]
        return len(self.timer_list) < before

    def agent_waiting(self):
        return self.agents_waiting

    def find_button(self, win, label):
        hit = next((b for b in self.buttons if b.casefold() == label.casefold()), None)
        return {"label": hit, "seen": "s1"} if win and hit else None

    def press_button(self, win, button):
        self.pressed.append((win["class"], button["label"]))
        return True
