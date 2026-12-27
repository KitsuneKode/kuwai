"""kuwai act: typed, verified desktop actions (plan.v1 in, result.v1 out).

The safety is here, never in whoever wrote the plan: every step is checked against the
catalog (kuwai_act_catalog), the live desk (kuwai_desk), the principal's tier and the privacy
flags; then each step runs snapshot, pre, act, wait for Hyprland's event, post. A post that
fails puts back what the plan changed. Words like "laptop" or "$origin.window" are resolved
when the plan is made, so "come back here" means where the owner was when they spoke.
"""
import fcntl
import hashlib
import json
import os
import re
import secrets
import stat
import sys
import time
from collections import deque
from contextlib import contextmanager
from functools import partial
from pathlib import Path

import kuwai_act_catalog as cat
import kuwai_desk as deskmod

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "bin"))
from kuwai_redact import SECRET_TOKEN

KEEP_AUDIT = 500
PLAN_VERSION = 1
RESULT_VERSION = 1
PLAN_TTL_MS = 10 * 60 * 1000
MAX_STEPS = 6
KEEP_PLANS = 200
AGENT_PER_S = 2
AGENT_PER_MIN = 30
FAILS_TO_PAUSE = 3
LEASE_MAX_S = 30 * 60
AGENT_NAME = re.compile(r"^agent:[a-z0-9][a-z0-9_.-]{0,31}$")
PLAN_ID = re.compile(r"^[0-9a-f]{12}$")
LUA_SAFE = re.compile(r"^[A-Za-z0-9_.:-]{1,48}$")

SAY = {
    "ask": "Which one did you mean?",
    "bad_request": "That request isn't a plan I can read.",
    "too_many_steps": "That's more steps than I'll do at once.",
    "unknown_action": "I don't know how to do that.",
    "bad_args": "Something in that step doesn't fit.",
    "bad_principal": "I don't know who's asking.",
    "principal_not_allowed": "That isn't something you can ask for here.",
    "kuu_suggests_only": "Kuu can suggest that, not do it.",
    "denied": "The request was declined.",
    "locked": "Unlock the screen first.",
    "confirmation_queue_full": "Too many requests are waiting.",
    "needs_confirmation": "That needs your yes first.",
    "refused": "I won't do that.",
    "wake_capped": "Hold the key for that one.",
    "lease_required": "An agent needs your permission to drive the desktop.",
    "lease_paused": "An agent's permission is paused after failed steps.",
    "rate_limited": "Slow down: too many actions in a row.",
    "privacy_locked": "Not while the screen is locked.",
    "privacy_sharing": "Not while your screen may be shared.",
    "privacy_withheld": "Held back for privacy.",
    "no_such_monitor": "I can't find that screen.",
    "no_such_window": "I can't find that window.",
    "no_such_app": "That app isn't installed.",
    "no_such_button": "I can't find one button with that name.",
    "no_origin": "I don't know where you were.",
    "no_audio": "There's no sound output to change.",
    "no_player": "Nothing is playing.",
    "no_shell": "kuwai's shell isn't running.",
    "not_floating": "That window isn't floating.",
    "pre_failed": "Things changed before I could do that.",
    "post_failed": "That didn't take, so I put things back.",
    "act_failed": "That didn't go through, so I put things back.",
    "no_such_plan": "I can't find that plan.",
    "expired": "That plan is too old; make it again.",
    "already_applied": "That plan already ran.",
    "nothing_to_undo": "There's nothing to undo.",
    "changed": "The desktop changed since that plan; here's the new one.",
}


CREDENTIAL = re.compile(
    r"sk-ant-|eyJhbGci|bearer\s+|windsurf_api_key|refresh[_-]?token|t3[_-]?token|"
    r"(?:password|passwd|api[_-]?key|authorization|access[_-]?token|token)[\"']?\s*[:=]", re.I)
SECRET_KEY = re.compile(r"password|passwd|authorization|(?:windsurf_)?api[_-]?key|(?:refresh|access|t3)?[_-]?token", re.I)


def redact(value):
    if isinstance(value, str):
        return "[secret removed]" if CREDENTIAL.search(value) or SECRET_TOKEN.search(value) else value
    if isinstance(value, list):
        return [redact(item) for item in value]
    if isinstance(value, dict):
        return {redact(k): redact(v) for k, v in value.items()
                if not SECRET_KEY.fullmatch(k) and not (value.get("secret") is True and k == "value")}
    return value


class ActError(Exception):
    def __init__(self, code, step=None, detail=None):
        super().__init__(code)
        self.code = code
        self.step = step
        self.detail = detail

    def doc(self):
        code = self.code if self.code in SAY else "refused"
        d = {"code": code, "say": SAY[code]}
        if type(self.step) is int:
            d["step"] = self.step
        if self.detail:
            d["detail"] = redact(self.detail)
        return d

    def result(self):
        return {"v": RESULT_VERSION, "ok": False, "error": self.doc()}


class Ask(ActError):
    def __init__(self, field, candidates):
        super().__init__("ask")
        self.field = field
        self.candidates = candidates

    def doc(self):
        return dict(super().doc(), field=redact(self.field), candidates=redact(self.candidates))

    def result(self):
        return dict(super().result(), status="ask")


class Denied(ActError):
    """A fresh policy check stopped execution before the next effect."""


def canon(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=True)


def digest(obj):
    return hashlib.sha256(canon(obj).encode()).hexdigest()[:16]


def lua_str(s):
    s = str(s)
    if not LUA_SAFE.match(s):
        raise ActError("bad_args", detail="unsafe value")
    return '"' + s + '"'


def lua_addr(a):
    a = str(a)
    if not deskmod.ADDRESS.match(a):
        raise ActError("no_such_window")
    return '"address:' + a + '"'


def lua_int(n, lo=-1000000, hi=1000000):
    if isinstance(n, bool) or not isinstance(n, int) or not lo <= n <= hi:
        raise ActError("bad_args", detail="not a number in range")
    return str(n)


AUDIT_SCOPES = {a["id"]: a["scope"] for a in cat.ACTIONS}
AUDIT_SCOPES.update({"buckets": "read", "bucket_done": "mutate", "desktop.access": "ui", "desktop.change": "ui", "lease_grant": "mutate", "lease_revoke": "mutate", "undo": "mutate",
                     "apply": "mutate", "plan": "read", "catalog": "read", "unknown": "mutate"})


def audit_rows(fields):
    ts = fields.get("ts")
    if type(ts) is not int or not 0 <= ts < 10**16:
        return
    caller = fields.get("caller", fields.get("principal"))
    if not isinstance(caller, str) or not re.fullmatch("agent:[0-9a-f]{16}", caller):
        caller = cat.principal_kind(caller) or "unknown"
    phase = fields.get("phase")
    reason = fields.get("reason") or fields.get("why")
    if reason is not None and (not isinstance(reason, str) or reason not in SAY):
        reason = "refused"
    outcome = fields.get("outcome")
    if outcome not in ("requested", "approved", "executed", "denied", "failed"):
        if phase == "plan":
            outcome = "requested"
        elif fields.get("ok") is True or phase in ("lease_grant", "lease_revoke"):
            outcome = "approved"
        else:
            outcome = "denied"
    actions = fields.get("actions")
    if not isinstance(actions, list):
        actions = [fields.get("verb") or fields.get("action") or phase]
    for verb in actions[:MAX_STEPS]:
        if not isinstance(verb, str) or verb not in AUDIT_SCOPES:
            verb = "unknown"
        row = {"ts": ts, "verb": verb, "scope": AUDIT_SCOPES[verb], "caller": caller,
               "outcome": outcome, "reason": reason}
        hashed = fields.get("args_hash")
        if isinstance(hashed, str) and re.fullmatch("[0-9a-f]{16}", hashed):
            row.update(action=verb, args_hash=hashed, ok=outcome in ("approved", "executed"), why=reason)
        yield row


class Store:
    """Plans, the undo journal, leases, rate counters and the audit log, all 0600 under the state folder."""

    def __init__(self, state_dir):
        self.dir = Path(state_dir)
        self.plans = self.dir / "act" / "plans"
        self.audit_path = self.dir / "act-audit.jsonl"
        self.journal_path = self.dir / "act-journal.jsonl"
        self.leases_path = self.dir / "act" / "leases.json"
        self.rate_path = self.dir / "act" / "rate.json"

    def _ensure(self):
        self.dir.mkdir(mode=0o700, parents=True, exist_ok=True)
        for d in (self.dir / "act", self.plans):
            d.mkdir(mode=0o700, exist_ok=True)
            fd = os.open(d, os.O_DIRECTORY | os.O_RDONLY | os.O_NOFOLLOW)
            try:
                os.fchmod(fd, 0o700)
            finally:
                os.close(fd)

    def _write(self, path, doc):
        self._ensure()
        self._replace(path, canon(doc) + "\n")

    def _replace(self, path, text):
        tmp = path.with_name("." + path.name + "." + secrets.token_hex(4))
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        try:
            with os.fdopen(fd, "w") as f:
                f.write(text)
            os.replace(tmp, path)
        finally:
            tmp.unlink(missing_ok=True)

    def _read(self, path, default=None):
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
            with os.fdopen(fd, "rb") as stream:
                info = os.fstat(fd)
                if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
                    return default
                return json.load(stream)
        except (OSError, ValueError, RecursionError):
            return default

    @contextmanager
    def locked(self):
        self._ensure()
        lock = os.open(self.dir / "act", os.O_DIRECTORY | os.O_RDONLY | os.O_NOFOLLOW)
        try:
            fcntl.flock(lock, fcntl.LOCK_EX)
            yield
        finally:
            os.close(lock)

    def save_plan(self, plan):
        self._write(self.plans / (plan["plan_id"] + ".json"), plan)
        self._prune()

    def load_plan(self, plan_id):
        if not isinstance(plan_id, str) or not PLAN_ID.fullmatch(plan_id):
            return None
        plan = self._read(self.plans / (plan_id + ".json"))
        if isinstance(plan, dict) and plan.get("v") == PLAN_VERSION and plan.get("plan_id") == plan_id:
            return plan
        return None

    def claim(self, plan_id, now_ms):
        with self.locked():
            plan = self.load_plan(plan_id)
            if plan is None:
                raise ActError("no_such_plan")
            if plan.get("status") != "planned":
                raise ActError("already_applied")
            created = plan.get("created_ms")
            if type(created) is not int or not 0 <= now_ms - created <= PLAN_TTL_MS:
                raise ActError("expired")
            self.save_plan(dict(public_plan(plan), status="applying"))
            return plan

    def _prune(self):
        try:
            files = sorted(self.plans.glob("*.json"), key=lambda p: p.stat().st_mtime)
        except OSError:
            return
        for p in files[:-KEEP_PLANS]:
            try:
                p.unlink()
            except OSError:
                pass

    def recent_plans(self, n=20):
        try:
            files = sorted(self.plans.glob("*.json"), key=lambda p: p.stat().st_mtime, reverse=True)
        except OSError:
            return []
        out = []
        for p in files:
            d = self._read(p)
            if isinstance(d, dict):
                out.append(d)
        out = [d for d in out if d.get("v") == PLAN_VERSION and type(d.get("updated_ms", d.get("created_ms"))) is int]
        out.sort(key=lambda d: d.get("updated_ms", d.get("created_ms")), reverse=True)
        return out[:n]

    def _entries(self, path):
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        except FileNotFoundError:
            return
        with os.fdopen(fd, "rb") as f:
            for line in f:
                try:
                    fields = json.loads(line)
                except (ValueError, RecursionError):
                    continue
                if isinstance(fields, dict):
                    yield fields

    def audit_entries(self, limit=KEEP_AUDIT):
        rows = (row for fields in self._entries(self.audit_path) for row in audit_rows(fields))
        return list(deque(rows, maxlen=limit))

    def audit(self, **fields):
        principal = fields.pop("principal", None)
        if principal is not None:
            fields["caller"] = "agent:" + digest(principal) if cat.principal_kind(principal) == cat.AGENT else principal
        with self.locked():
            entries = self.audit_entries()
            entries.extend(audit_rows(fields))
            self._replace(self.audit_path, "".join(canon(row) + "\n" for row in entries[-KEEP_AUDIT:]))

    def journal(self, **fields):
        with self.locked():
            entries = deque(self._entries(self.journal_path), maxlen=KEEP_AUDIT)
            entries.append(fields)
            self._replace(self.journal_path, "".join(canon(redact(row)) + "\n" for row in entries))

    def leases(self):
        d = self._read(self.leases_path, {})
        rows = d.get("leases") if isinstance(d, dict) and d.get("v") == 1 else None
        if not isinstance(rows, list):
            return []
        return [row for row in rows if isinstance(row, dict) and type(row.get("expires_ms")) is int
                and type(row.get("granted_ms")) is int and 0 < row["expires_ms"] - row["granted_ms"] <= LEASE_MAX_S * 1000
                and isinstance(row.get("id"), str) and re.fullmatch("[0-9a-f]{8}", row["id"])
                and isinstance(row.get("principal"), str) and AGENT_NAME.fullmatch(row["principal"])
                and type(row.get("fails")) is int and row["fails"] >= 0 and type(row.get("paused")) is bool
                and isinstance(row.get("scope"), list)]

    def save_leases(self, leases):
        self._write(self.leases_path, {"v": 1, "leases": leases})

    def rate(self):
        d = self._read(self.rate_path, {})
        return d if isinstance(d, dict) else {}

    def save_rate(self, d):
        self._write(self.rate_path, d)


def valid_principal(p):
    return p in cat.OWNER or p == "kuu" or bool(AGENT_NAME.match(str(p or "")))


def live_lease(store, principal, now_ms, scope="nav"):
    for l in store.leases():
        if l.get("principal") == principal and scope in (l.get("scope") or []) and l["granted_ms"] <= now_ms < l["expires_ms"]:
            return l
    return None


def policy(action, principal, desk, wake=False, store=None, now_ms=0, lease_id=None):
    """None when the principal may run this action now, else the reason code."""
    if not valid_principal(principal):
        return "bad_principal"
    tier = action["tier"]
    if tier >= 3:
        return "refused"
    if principal == "kuu" and (tier >= 1 or action["reads_screen"]):
        return "kuu_suggests_only"
    if not cat.principal_allowed(action, principal):
        return "principal_not_allowed"
    if tier >= 2 and action["id"] not in cat.UI_WRITES:
        return "needs_confirmation"
    if wake and action["id"] not in cat.WAKE_ACTIONS:
        return "wake_capped"
    priv = desk["privacy"]
    is_agent = principal.startswith("agent:")
    if tier >= 1 and priv["locked"] is not False:
        return "locked" if action["id"] in cat.UI_WRITES else "privacy_locked"
    if tier >= 1 and is_agent and priv["share_active"] is not False:
        return "privacy_sharing"
    if action["reads_screen"] and not deskmod.screen_readable(priv):
        return "privacy_withheld"
    if is_agent and (tier >= 1 or action["reads_screen"]):
        lease = live_lease(store, principal, now_ms) if store else None
        if not lease or (lease_id is not None and lease.get("id") != lease_id):
            return "lease_required"
        if lease.get("paused"):
            return "lease_paused"
    return None


def _monitor_ref(ref, desk, origin):
    mons = desk["monitors"]
    if isinstance(ref, bool):
        raise ActError("bad_args")
    if isinstance(ref, int):
        hits = [m for m in mons if m["ordinal"] == ref]
    elif ref == "focused":
        hits = [m for m in mons if m["focused"]]
    elif ref == "$origin.monitor":
        hits = [m for m in mons if m["name"] == (origin or {}).get("monitor")]
        if not hits:
            raise ActError("no_origin")
    elif ref in ("laptop", "external"):
        hits = [m for m in mons if m["internal"] == (ref == "laptop")]
    elif ref in ("left", "right"):
        edge = min if ref == "left" else max
        x = edge(m["x"] for m in mons) if len(mons) > 1 else None
        hits = [m for m in mons if m["x"] == x]
    elif isinstance(ref, str) and deskmod.MONITOR_NAME.fullmatch(ref):
        hits = [m for m in mons if m["name"] == ref]
    else:
        raise ActError("bad_args")
    if not hits:
        raise ActError("no_such_monitor")
    if len(hits) > 1:
        raise Ask("monitor", [{"id": m["name"], "label": m["name"]} for m in hits])
    return hits[0]["name"]


def _app_target(entry, desk):
    hits = [c for c in desk["clients"] if deskmod.window_matches(entry, c)]
    if len(hits) > 1:
        choices = []
        for c in sorted(hits, key=lambda c: c["address"]):
            mon = deskmod.monitor(desk, c["monitor"])
            n = c["workspace"] - mon["base"] if mon else c["workspace"]
            label = f'{entry["id"]} · Workspace {n}'
            if mon:
                label += f' · {mon["name"]}'
            choices.append({"id": c["address"], "label": label, "monitor": c["monitor"], "workspace": c["workspace"]})
        labels = [c["label"] for c in choices]
        if len(set(labels)) < len(labels):
            for choice in choices:
                choice["label"] += " · " + choice["id"]
        raise Ask("window", choices)
    return hits[0]["address"] if hits else None


def _window_ref(ref, desk, origin, apps):
    if isinstance(ref, dict):
        if set(ref) != {"app"}:
            raise ActError("bad_args")
        addr = _app_target(_app_ref(ref["app"], apps), desk)
        if addr is None:
            raise ActError("no_such_window")
        return addr
    if ref == "$last.window":
        return "$last.window"
    if ref == "focused":
        addr = desk["focus"]["window"]
    elif ref == "$origin.window":
        addr = (origin or {}).get("window")
        if not addr:
            raise ActError("no_origin")
    elif isinstance(ref, str) and deskmod.ADDRESS.match(ref):
        addr = ref
    else:
        raise ActError("bad_args")
    if not addr or deskmod.client(desk, addr) is None:
        raise ActError("no_such_window")
    return addr


def _app_ref(ref, apps):
    if not isinstance(ref, str) or not deskmod.DESKTOP_ID.match(ref):
        raise ActError("bad_args")
    want = re.sub(r"\.desktop$", "", ref)
    entry = next((a for a in apps if a["id"] == want), None)
    if entry is None:
        raise ActError("no_such_app")
    return entry


def _workspace_id(n, mon_name, desk):
    if desk["workspace_model"] == "global":
        return n
    m = deskmod.monitor(desk, mon_name)
    return (m["base"] if m else 0) + n


def _check_args(action, args):
    schema = action["args"]
    if not isinstance(args, dict):
        raise ActError("bad_args")
    extra = set(args) - set(schema["properties"])
    if extra:
        raise ActError("bad_args", detail="unknown argument")
    for k in schema["required"]:
        if k not in args:
            raise ActError("bad_args", detail="missing argument")
    for k, v in args.items():
        spec = schema["properties"][k]
        if "enum" in spec and v not in spec["enum"]:
            raise ActError("bad_args", detail="not one of the choices")
        if spec.get("type") == "object" and not isinstance(v, dict):
            raise ActError("bad_args")
        if spec.get("type") == "array":
            if not isinstance(v, list) or not spec["minItems"] <= len(v) <= spec["maxItems"]:
                raise ActError("bad_args")
            for step in v:
                _check_args({"args": spec["items"]}, step)
                if ("value" in step and "args" in step) or (step["action"] == "set" and "value" not in step
                                                           and "value" not in step.get("args", {})):
                    raise ActError("bad_args")
        if spec.get("type") == "integer" and (isinstance(v, bool) or not isinstance(v, int)
                                              or not spec.get("minimum", v) <= v <= spec.get("maximum", v)):
            raise ActError("bad_args", detail="number out of range")
        if spec.get("type") == "boolean" and not isinstance(v, bool):
            raise ActError("bad_args")
        if spec.get("type") == "string":
            if not isinstance(v, str):
                raise ActError("bad_args")
            if "minLength" in spec and len(v) < spec["minLength"]:
                raise ActError("bad_args")
            if "maxLength" in spec and len(v) > spec["maxLength"]:
                raise ActError("bad_args")
            if "pattern" in spec and not re.match(spec["pattern"], v):
                raise ActError("bad_args")


def _step_action(step):
    if not isinstance(step, dict) or set(step) - {"action", "args"}:
        raise ActError("bad_request")
    action = cat.BY_ID.get(step.get("action")) if isinstance(step.get("action"), str) else None
    if action is None:
        raise ActError("unknown_action")
    return action


def resolve_step(step, desk, origin, apps):
    """A step's arguments as the desk names them (monitor names, workspace ids, addresses, desktop ids)."""
    action = _step_action(step)
    args = step.get("args") or {}
    _check_args(action, args)
    aid = action["id"]
    r = {}
    if "monitor" in args:
        r["monitor"] = _monitor_ref(args["monitor"], desk, origin)
    if "window" in args:
        r["window"] = _window_ref(args["window"], desk, origin, apps)
    if "workspace" in args:
        w = args["workspace"]
        if w == "$origin.workspace":
            if not origin or origin.get("workspace") is None:
                raise ActError("no_origin")
            r["id"] = int(origin["workspace"])
            r.setdefault("monitor", origin.get("monitor"))
        elif isinstance(w, int) and not isinstance(w, bool) and 1 <= w <= 10:
            r["n"] = w
            if "monitor" in r:
                r["id"] = _workspace_id(w, r["monitor"], desk)
            elif desk["workspace_model"] != "global":
                hits = [ws for ws in desk["workspaces"] if ws["n"] == w and not ws["special"] and ws["monitor"]]
                if len(hits) > 1:
                    raise Ask("workspace", [{"id": ws["id"], "monitor": ws["monitor"],
                                             "label": f'Workspace {w} · {ws["monitor"]}'} for ws in hits])
        else:
            raise ActError("bad_args")
    if "app" in args:
        e = _app_ref(args["app"], apps)
        r["app"] = e["id"]
        r["app_name"] = e.get("name") or e["id"]
        if aid == "app.focus_or_open":
            target = _app_target(e, desk)
            if target:
                r["window"] = target
    for k in ("panel", "page", "state", "mode", "level", "delta", "command", "follow", "seconds", "label",
              "query", "limit", "from", "since", "format", "ref", "value", "action", "steps"):
        if k in args:
            r[k] = args[k]
    if aid in ("ui.snapshot", "ui.query"):
        r.setdefault("format", "compact")
    if aid == "window.fullscreen":
        r.setdefault("state", "toggle")
        r.setdefault("mode", "fullscreen")
    if aid in ("window.float",):
        r.setdefault("state", "toggle")
    if aid == "window.move_to_workspace":
        r.setdefault("follow", False)
    if aid == "origin.return":
        if not origin or not origin.get("monitor"):
            raise ActError("no_origin")
        r.update({"monitor": origin["monitor"], "id": origin.get("workspace"), "window": origin.get("window")})
    return {"action": aid, "args": args, "resolved": r, "tier": action["tier"]}


def summary(resolved_step, desk, apps):
    action = cat.BY_ID[resolved_step["action"]]
    r = resolved_step["resolved"]
    def show_window(a):
        if a == "$last.window":
            return "that window"
        c = deskmod.client(desk, a) if a else None
        return (c["class"] or "a window") if c else "a window"
    vals = {
        "workspace": r.get("n") if r.get("n") is not None else r.get("id"),
        "monitor": r.get("monitor") or "this screen",
        "window": show_window(r.get("window")),
        "app": r.get("app_name") or r.get("app"),
        "panel": r.get("panel"),
        "state": r.get("state", ""),
        "level": r.get("level"),
        "delta": r.get("delta"),
        "command": r.get("command"),
        "query": r.get("query"),
        "ref": r.get("ref"),
        "action": r.get("action"),
        "mode": r.get("mode"),
        "seconds": r.get("seconds"),
        "label": r.get("label"),
    }
    return action["summary"].format(**{k: ("" if v is None else v) for k, v in vals.items()}).replace("  ", " ").strip()


def bind_origin(given, desk):
    """$origin: the caller's (taken when the owner started speaking) if it still names this desk, else now."""
    if isinstance(given, dict) and given.get("monitor"):
        mon = given.get("monitor")
        if deskmod.monitor(desk, mon) is None:
            raise ActError("no_origin")
        win = given.get("window")
        if win is not None and not (isinstance(win, str) and deskmod.ADDRESS.match(win)):
            raise ActError("bad_request")
        ws = given.get("workspace")
        if ws is not None and (isinstance(ws, bool) or not isinstance(ws, int)):
            raise ActError("bad_request")
        return {"monitor": mon, "workspace": ws, "workspace_n": given.get("workspace_n"),
                "window": win if win and deskmod.client(desk, win) else None,
                "at_ms": int(given.get("at_ms") or desk["taken_at_ms"]), "rev": str(given.get("rev") or "")[:16],
                "given": True}
    o = deskmod.origin(desk)
    o["given"] = False
    return o


def make_plan(request, desk, apps, store=None, now_ms=None):
    """plan.v1 from a request; raises ActError when any step can't run."""
    if not isinstance(request, dict) or request.get("v", 1) != PLAN_VERSION:
        raise ActError("bad_request")
    allowed = {"v", "principal", "steps", "origin", "wake", "lease", "ref"}
    if set(request) - allowed:
        raise ActError("bad_request", detail="unknown field")
    principal = request.get("principal")
    if not valid_principal(principal):
        raise ActError("bad_principal")
    steps = request.get("steps")
    if not isinstance(steps, list) or not steps:
        raise ActError("bad_request")
    if len(steps) > MAX_STEPS:
        raise ActError("too_many_steps")
    now_ms = desk["taken_at_ms"] if now_ms is None else now_ms
    origin = bind_origin(request.get("origin"), desk)
    lease_id = request.get("lease")
    if principal.startswith("agent:") and lease_id is None:
        lease = live_lease(store, principal, now_ms) if store else None
        lease_id = (lease or {}).get("id", "")
    out = []
    for i, s in enumerate(steps):
        try:
            why = policy(_step_action(s), principal, desk, bool(request.get("wake")), store, now_ms, lease_id)
            if why:
                raise ActError(why)
            rs = resolve_step(s, desk, origin, apps)
        except ActError as e:
            e.step = i
            raise
        rs["i"] = i
        rs["summary"] = summary(rs, desk, apps)
        rs["undo"] = cat.BY_ID[rs["action"]]["undo"]["kind"]
        out.append(rs)
    plan = {
        "v": PLAN_VERSION,
        "plan_id": secrets.token_hex(6),
        "created_ms": now_ms,
        "principal": principal,
        "wake": bool(request.get("wake")),
        "origin": origin,
        "tier": max(s["tier"] for s in out),
        "steps": out,
        "summary": [s["summary"] for s in out],
        "desk_rev": desk["rev"],
        "status": "planned",
        "request": {k: v for k, v in request.items() if k in ("v", "principal", "steps", "wake", "ref")},
    }
    if principal.startswith("agent:") and plan["tier"] >= 1:
        plan["request"]["lease"] = lease_id
    plan["hash"] = digest({"p": principal, "o": {k: origin.get(k) for k in ("monitor", "workspace", "window")},
                           "s": [(s["action"], s["resolved"]) for s in out]})
    return plan


def public_plan(plan):
    if plan["tier"] != 2:
        return plan

    def mask(step):
        if step["action"] not in cat.UI_WRITES:
            return step
        return dict(step, **{key: {} for key in ("args", "resolved") if key in step})

    return dict(plan, steps=[mask(s) for s in plan["steps"]],
                request=dict(plan["request"], steps=[mask(s) for s in plan["request"]["steps"]]))


def predicate(name, r, desk, ctx, backend):
    """Each pre/post predicate the catalog names, over a fresh desk."""
    mon = r.get("monitor") or ctx.get("monitor_at_act")
    win = ctx.get("window") or r.get("window")
    c = deskmod.client(desk, win) if win and win != "$last.window" else None
    if name == "unlocked":
        return desk["privacy"]["locked"] is False
    if name == "monitor_exists":
        return not r.get("monitor") or deskmod.monitor(desk, r["monitor"]) is not None
    if name == "window_exists":
        return c is not None
    if name == "window_is_floating":
        return c is not None and c["floating"]
    if name == "app_installed":
        return any(a["id"] == r.get("app") for a in ctx.get("apps") or [])
    if name == "shell_running":
        return backend.shell_running()
    if name == "audio_available":
        return backend.volume() is not None
    if name == "player_available":
        return backend.media() is not None
    if name == "origin_known":
        o = ctx.get("origin") or {}
        return deskmod.monitor(desk, o.get("monitor")) is not None or bool(o.get("window") and deskmod.client(desk, o["window"]))
    if name == "workspace_shown":
        want = ctx.get("want_id")
        if desk["workspace_model"] == "global" and not ctx.get("monitor_given"):
            return desk["focus"]["workspace"] == want
        return deskmod.shown(desk).get(mon) == want
    if name == "monitor_focused":
        if desk["workspace_model"] == "global" and not ctx.get("monitor_given"):
            return True
        return desk["focus"]["monitor"] == mon
    if name == "workspace_changed":
        before = ctx.get("before_shown") or {}
        m = ctx.get("monitor_at_act")
        return deskmod.shown(desk).get(m) != before.get(m) or desk["focus"]["monitor"] != m
    if name == "window_focused":
        return desk["focus"]["window"] == win
    if name == "window_on_workspace":
        return c is not None and c["workspace"] == ctx.get("want_id")
    if name == "window_on_monitor":
        return c is not None and c["monitor"] == mon
    if name == "window_fullscreen":
        want = ctx.get("want_state")
        return c is not None and ((c["fullscreen"] != 0) == want)
    if name == "window_floating":
        return c is not None and c["floating"] == ctx.get("want_state")
    if name == "window_centered":
        if c is None:
            return False
        m = deskmod.monitor(desk, c["monitor"])
        if m is None:
            return False
        cx = c["at"][0] + c["size"][0] / 2
        mx = m["x"] + m["logical"][0] / 2
        return abs(cx - mx) <= 24
    if name == "app_window_appeared":
        hit = _app_window(desk, ctx, new_only=True)
        if hit is None:
            brought = _app_window(desk, ctx, focused_only=True)
            hit = brought if brought and brought["address"] != (ctx.get("before_focus") or {}).get("window") else None
        if hit:
            ctx["last_window"] = hit["address"]
            ctx["window"] = hit["address"]
        return hit is not None
    if name == "app_window_focused":
        hit = _app_window(desk, ctx, focused_only=True)
        if hit and r.get("window") and hit["address"] != r["window"]:
            return False
        if hit:
            ctx["last_window"] = hit["address"]
            ctx["window"] = hit["address"]
        return hit is not None
    if name == "panel_open":
        return _panel_state(desk) == _panel_key(r.get("panel"))
    if name == "panel_toggled":
        return _panel_state(desk) != ctx.get("before_panel")
    if name == "panel_closed":
        now = _panel_state(desk)
        p = r.get("panel")
        return now != _panel_key(p) if p else now in ("", None)
    if name == "session_locking":
        ok, out = backend.ipc("lock", "state")
        return ok and out.strip() in ("locked", "locking")
    if name == "volume_is":
        v = backend.volume()
        return v is not None and abs(v["level"] - ctx["want_level"]) <= 1
    if name == "mute_is":
        v = backend.volume()
        return v is not None and v["muted"] == ctx["want_state"]
    if name == "media_state":
        m = backend.media()
        if m is None:
            return False
        cmd = r.get("command")
        before = ctx.get("before_media") or {}
        if cmd == "play":
            return m["status"] == "Playing"
        if cmd == "pause":
            return m["status"] != "Playing"
        if cmd == "play-pause":
            return m["status"] != before.get("status")
        return m["track"] != before.get("track")
    if name == "hold_is":
        return backend.dnd() == ctx["want_state"]
    if name == "awake_is":
        return backend.awake() == ctx["want_state"]
    if name == "appearance_is":
        return backend.appearance() == r["mode"]
    if name == "timer_started":
        new = [t for t in backend.timers() if t["id"] not in ctx["before_timers"]]
        ctx["timer"] = new[0]["id"] if new else None
        return bool(new)
    if name == "agent_waiting":
        return backend.agent_waiting()
    if name == "agent_reached":
        return desk["focus"] != ctx.get("before_focus") or _panel_state(desk) == "agents" or backend.agent_waiting() is False
    if name == "button_found":
        ctx["button"] = backend.find_button(c, r["label"])
        return ctx["button"] is not None
    if name == "at_origin":
        o = ctx.get("origin") or {}
        ow = o.get("window")
        if ow and deskmod.client(desk, ow):
            return desk["focus"]["window"] == ow
        return desk["focus"]["monitor"] == o.get("monitor") and (o.get("workspace") is None or deskmod.shown(desk).get(o["monitor"]) == o["workspace"])
    raise ActError("bad_args", detail="unknown predicate")


def _app_window(desk, ctx, new_only=False, focused_only=False):
    entry = next((a for a in ctx.get("apps") or [] if a["id"] == ctx.get("app")), None)
    if entry is None:
        return None
    for c in desk["clients"]:
        if not deskmod.window_matches(entry, c):
            continue
        if new_only and c["address"] in ctx.get("before_addrs", set()):
            continue
        if focused_only and desk["focus"]["window"] != c["address"]:
            continue
        return c
    return None


def _panel_key(panel):
    return panel or ""


def _panel_state(desk):
    s = desk.get("session") or {}
    if "open_panel" in s:
        return s.get("open_panel") or ""
    return "?" if s.get("keyboard_panel") else ""


class _Effects:
    """One apply or undo. Every backend write passes through call, including compound steps."""

    def __init__(self, executor, plan):
        self.executor = executor
        self.plan = plan
        self.count = 0
        self.lease_id = None
        if plan["principal"].startswith("agent:"):
            lease = live_lease(executor.store, plan["principal"], executor.b.wall_ms())
            self.lease_id = (lease or {}).get("id", "")

    def check(self, aid, desk):
        why = policy(cat.BY_ID[aid], self.plan["principal"], desk, self.plan.get("wake", False),
                     self.executor.store, self.executor.b.wall_ms(), self.lease_id)
        if why:
            raise Denied(why)

    def call(self, aid, write, *args, validate=None):
        desk = self.executor.desk()
        self.check(aid, desk)
        if validate:
            validate(desk)
        if self.executor.before_dispatch:
            self.executor.before_dispatch(aid, desk)
        self.count += 1
        return write(*args)


class Executor:
    """Runs plans against a backend (kuwai_act_live.LiveBackend, or the test simulator)."""

    def __init__(self, backend, store, *, confirm=True, before_dispatch=None, cancelled=None):
        self.cancelled = cancelled
        self.before_dispatch = before_dispatch
        self.confirm = confirm
        self.b = backend
        self.store = store

    def desk(self):
        return deskmod.build(self.b.snapshot())

    def apps(self):
        return self.b.apps()

    def ui_snapshot(self, args=None, principal="agent:mcp"):
        opts = dict(args or {})
        action = cat.BY_ID["ui.query"] if opts.get("query") else cat.BY_ID["ui.snapshot"]
        _check_args(action, opts)
        desk = self.desk()
        why = policy(action, principal, desk, store=self.store, now_ms=self.b.wall_ms())
        if why:
            raise ActError(why)
        opts.setdefault("format", "compact")
        if desk["privacy"]["locked"] is not False:
            if opts["format"] == "json":
                return {"v": 1, "locked": True, "etag": "locked", "total": 0, "controls": []}
            return {"v": 1, "locked": True, "etag": "locked", "total": 0, "text": ""}
        if principal.startswith("agent:") and desk["privacy"]["share_active"] is not False:
            opts["redactUntrusted"] = True
        fn = "query" if opts.get("query") else "snapshot"
        ok, raw = self.b.ipc("ui", fn, json.dumps(opts, separators=(",", ":")))
        if not ok or not str(raw or "").strip():
            raise ActError("no_shell")
        try:
            doc = json.loads(raw)
        except ValueError as e:
            raise ActError("no_shell") from e
        if not isinstance(doc, dict):
            raise ActError("no_shell")
        if isinstance(doc.get("controls"), list):
            for ctrl in doc["controls"]:
                if isinstance(ctrl, dict) and ctrl.get("secret"):
                    ctrl.pop("value", None)
                if opts.get("redactUntrusted") and isinstance(ctrl, dict):
                    for key in ("name", "value"):
                        val = ctrl.get(key)
                        if isinstance(val, dict) and val.get("untrusted"):
                            ctrl[key] = {"untrusted": True, "withheld": "privacy"}
        return doc

    def _audit_plan(self, request, reason=None):
        req = request if isinstance(request, dict) else {}
        steps = req.get("steps")
        actions = [s.get("action") for s in steps[:MAX_STEPS] if isinstance(s, dict)] if isinstance(steps, list) else []
        self.store.audit(ts=self.b.wall_ms(), principal=req.get("principal"), actions=actions or ["plan"],
                         outcome="denied" if reason else "requested", reason=reason)

    def plan(self, request):
        try:
            plan = make_plan(request, self.desk(), self.apps(), self.store, self.b.wall_ms())
        except ActError as e:
            self._audit_plan(request, e.code)
            raise
        self.store.save_plan(plan)
        self._audit_plan(plan)
        return redact(public_plan(plan))

    def check(self, request):
        desk = self.desk()
        return redact(public_plan(make_plan(request, desk, self.apps(), self.store, self.b.wall_ms())))

    def _rate(self, principal, n):
        if not principal.startswith("agent:"):
            return None
        with self.store.locked():
            now = self.b.wall_ms()
            d = self.store.rate()
            hist = [h for h in d.get(principal, []) if isinstance(h, list) and now - h[0] < 60000]
            if sum(h[1] for h in hist) + n > AGENT_PER_MIN or len([h for h in hist if now - h[0] < 1000]) + 1 > AGENT_PER_S:
                return "rate_limited"
            d[principal] = hist + [[now, n]]
            self.store.save_rate(d)
        return None

    def _lease_result(self, principal, lease_id, ok):
        if not lease_id:
            return
        with self.store.locked():
            leases = self.store.leases()
            changed = False
            for l in leases:
                if l.get("principal") == principal and l.get("id") == lease_id:
                    l["fails"] = 0 if ok else int(l.get("fails", 0)) + 1
                    if l["fails"] >= FAILS_TO_PAUSE:
                        l["paused"] = True
                    changed = True
            if changed:
                self.store.save_leases(leases)

    def _confirmation(self, method, arg):
        ok, raw = self.b.ipc("actConfirm", method, arg)
        try:
            reply = json.loads(raw) if ok else None
        except (TypeError, ValueError):
            reply = None
        if not isinstance(reply, dict):
            raise Denied("needs_confirmation")
        return reply

    def _approved_request(self, request):
        deadline = time.monotonic() + (30 if request["action"] == "desktop.change" else cat.BY_ID[request["action"]]["timeout_ms"] / 1000)
        if self.cancelled and self.cancelled():
            raise Denied("changed")
        reply = self._confirmation("submit", canon(request))
        nonce = reply.get("id")
        if reply.get("ok") is True and isinstance(nonce, str) and nonce:
            while time.monotonic() < deadline:
                if self.cancelled and self.cancelled():
                    self.b.ipc("actConfirm", "withdraw", nonce)
                    raise Denied("changed")
                reply = self._confirmation("poll", nonce)
                if reply.get("status") == "approved" and time.monotonic() < deadline:
                    return nonce
                if reply.get("status") != "pending":
                    break
                time.sleep(0.2)
        self._refuse_ui(reply)

    @staticmethod
    def _refuse_ui(reply):
        reason = reply.get("error")
        if reason in ("locked", "away"):
            raise Denied("locked")
        if reason in ("denied", "privacy_sharing", "confirmation_queue_full", "changed"):
            raise Denied(reason)
        if reply.get("status") == "denied" and reason != "timeout":
            raise Denied("denied")
        raise Denied("needs_confirmation")

    def _press(self, resolved, effects, ctx):
        """One named button of the window in front, once the owner has approved this exact press on the island."""
        desk = self.desk()
        win = deskmod.client(desk, resolved["window"])
        if not win or not ctx.get("button"):
            raise Denied("changed")
        label = ctx["button"]["label"]
        request = {"principal": effects.plan["principal"], "action": "app.press",
                   "steps": [{"label": label, "app": (win["class"].split(".")[-1] or "this window")[:40]}]}
        nonce = self._approved_request(request)
        self.store.audit(ts=self.b.wall_ms(), principal=request["principal"], verb="app.press", outcome="approved")
        if self._confirmation("execute", nonce).get("ok") is not True:
            raise Denied("denied")

        def still(now):
            if now["focus"]["window"] != win["address"]:
                raise Denied("changed")

        return effects.call("app.press", self.b.press_button, win, ctx["button"], validate=still)

    def private_access(self, principal, target):
        scope = "private:" + secrets.token_hex(12)
        def issue():
            return grant_lease(self.store, principal, 1200, self.b.wall_ms(), scope=(scope,))
        return self._private_request(principal, target, digest([scope, target]), issue, None)

    def check_private(self, principal, grant):
        if not grant or not grant["scope"][0].startswith("private:"):
            raise Denied("lease_required")
        current = live_lease(self.store, principal, self.b.wall_ms(), grant["scope"][0])
        if not current or current["id"] != grant["id"]:
            raise Denied("lease_required")
        if current.get("paused"):
            raise Denied("lease_paused")
        return current

    def private_change(self, principal, targets, binding, execute, authorize):
        """One card for all the steps of one change. A result that isn't sure counts against the permission."""
        if not authorize:
            raise Denied("lease_required")
        return self._private_request(principal, targets, binding, execute, authorize)

    def _private_request(self, principal, target, binding, execute, authorize):
        if not self.confirm or not AGENT_NAME.fullmatch(principal):
            raise Denied("needs_confirmation")
        verb = "desktop.change" if authorize else "desktop.access"
        def record(outcome, reason=None):
            self.store.audit(ts=self.b.wall_ms(), principal=principal, verb=verb, outcome=outcome, reason=reason)
        record("requested")
        lease_id = None
        try:
            if authorize:
                lease_id = authorize()["id"]
            several = isinstance(target, list) and len(target) > 1
            limit = self._rate(principal, len(target) if several else 1)
            if limit:
                raise Denied(limit)
            card = {"targets": target} if several else {"target": target[0] if isinstance(target, list) else target}
            nonce = self._approved_request({"principal": principal, "action": "desktop.change", **card, "binding": binding})
            if authorize:
                authorize()
            receipt = self._confirmation("execute", nonce)
            if receipt.get("ok") is not True or receipt.get("binding") != binding:
                self._refuse_ui(receipt)
            record("approved")
            if authorize:
                authorize()
            result = execute()
        except ActError as exc:
            record("denied", exc.code)
            raise
        except Exception:
            record("failed", "act_failed")
            self._lease_result(principal, lease_id, False)
            raise
        record("executed")
        self._lease_result(principal, lease_id, not authorize or result.get("state") not in ("unsure", "stale"))
        return result

    def _ui_write(self, aid, resolved, effects, ctx):
        if aid == "ui.act":
            steps = resolved["steps"]
        else:
            steps = [dict(resolved, action=resolved.get("action", "set" if aid == "ui.set" else "press"))]
        request = {"principal": effects.plan["principal"], "action": aid, "steps": steps}
        nonce = self._approved_request(request)
        self.store.audit(ts=self.b.wall_ms(), principal=request["principal"], verb=aid, outcome="approved")
        try:
            desk = self.desk()
            effects.check(aid, desk)
            if self.before_dispatch:
                self.before_dispatch(aid, desk)
        except Denied:
            if self.cancelled:
                self.b.ipc("actConfirm", "withdraw", nonce)
            raise
        delta = self._confirmation("execute", nonce)
        done = delta.get("done")
        if (type(done) is not int or not 0 <= done <= len(steps) or not isinstance(delta.get("results"), list)
                or len(delta["results"]) != done or not isinstance(delta.get("changed"), list)
                or not isinstance(delta.get("etag"), str) or delta.get("ok") is not (done == len(steps))):
            self._refuse_ui(delta)
        effects.count += done
        ctx["ui"] = delta
        if not delta["ok"]:
            raise Denied("act_failed")
        return True

    def apply(self, plan_id):
        t0 = self.b.now()
        try:
            plan = self.store.claim(plan_id, self.b.wall_ms())
        except ActError as e:
            self._audit_plan(self.store.load_plan(plan_id), e.code)
            raise
        desk = self.desk()
        apps = self.apps()
        req = dict(plan["request"])
        if plan["principal"].startswith("agent:") and plan["tier"] >= 1:
            req.setdefault("lease", "")
        req["origin"] = {k: plan["origin"].get(k) for k in ("monitor", "workspace", "workspace_n", "window", "at_ms", "rev")}
        try:
            fresh = make_plan(req, desk, apps, self.store, self.b.wall_ms())
        except ActError as e:
            status = "ask" if isinstance(e, Ask) else "refused"
            self._finish(plan, status, [], desk, t0, error=e.doc())
            return self._result(plan, status, [], t0, error=e.doc())
        if fresh["hash"] != plan["hash"]:
            self._audit_plan(plan, "changed")
            self._audit_plan(fresh)
            fresh["replaces"] = plan["plan_id"]
            self.store.save_plan(fresh)
            plan["status"] = "replaced"
            plan["replaced_by"] = fresh["plan_id"]
            plan["updated_ms"] = self.b.wall_ms()
            self.store.save_plan(public_plan(plan))
            return {"v": RESULT_VERSION, "ok": False, "changed": True, "plan_id": plan["plan_id"], "status": "changed",
                    "say": SAY["changed"], "plan": redact(public_plan(fresh))}
        if not self.confirm and plan["tier"] == 2:
            error = ActError("needs_confirmation").doc()
            self._finish(plan, "refused", [], desk, t0, error=error)
            return self._result(plan, "refused", [], t0, error=error)
        cost = sum(len(s["resolved"]["steps"]) if s["action"] == "ui.act" else 1 for s in plan["steps"])
        why = self._rate(plan["principal"], cost)
        if why:
            err = ActError(why).doc()
            self._finish(plan, "refused", [], desk, t0, error=err)
            return self._result(plan, "refused", [], t0, error=err)
        before = {"shown": deskmod.shown(desk), "focus": dict(desk["focus"])}
        plan["before"] = before
        effects = _Effects(self, plan)
        if plan["principal"].startswith("agent:") and plan["tier"] >= 1:
            effects.lease_id = req["lease"]
        undo_steps = []
        receipts = []
        status = "done"
        error = None
        last_window = None
        for s in plan["steps"]:
            started = self.b.now()
            count = effects.count
            ctx = {}
            try:
                rec = self._run_step(plan, s, apps, last_window, effects, ctx)
            except (Denied, Ask) as e:
                e.step = s["i"]
                error = e.doc()
                status = "stopped" if effects.count else ("ask" if isinstance(e, Ask) else "refused")
                rec = {"i": s["i"], "action": s["action"], "pre": False, "post": False, "ok": False,
                       "why": "pre_failed", "ms": round((self.b.now() - started) * 1000)}
                if effects.count > count:
                    rec["partial"] = True
                self._audit_step(plan, s, rec, e.code)
            if "ui" in ctx:
                rec["ui"] = ctx["ui"]
            receipts.append(rec)
            if ctx.get("last_window"):
                last_window = ctx["last_window"]
            if rec["ok"] or rec.get("partial"):
                undo_steps.append(self._undo_record(s, ctx))
                self.store.journal(ts=self.b.wall_ms(), plan_id=plan["plan_id"], step=s["i"], action=s["action"],
                                   undo=undo_steps[-1])
            if error:
                break
            if rec["ok"]:
                continue
            status = "stopped" if rec.get("why") == "pre_failed" else "failed"
            error = ActError(rec.get("why") or "post_failed", step=s["i"]).doc()
            break
        plan["receipts"] = [{k: v for k, v in rec.items() if k != "ui"} for rec in receipts]
        plan["undo_steps"] = undo_steps
        undone = self._undo(plan, effects, rollback=True) if status == "failed" else None
        if status in ("done", "failed"):
            self._lease_result(plan["principal"], effects.lease_id, status == "done")
        saved_status = status
        if undone and undone.get("error"):
            status = saved_status = "stopped"
            error = undone["error"]
        elif undone:
            saved_status = "undone_after_failure"
        self._finish(plan, saved_status, receipts, None, t0, error=error)
        return self._result(plan, status, receipts, t0, error=error, undone=undone)

    def _finish(self, plan, status, receipts, desk, t0, error=None):
        plan["status"] = status
        plan["updated_ms"] = self.b.wall_ms()
        plan["ms"] = round((self.b.now() - t0) * 1000)
        self.store.save_plan(public_plan(plan))

    def _result(self, plan, status, receipts, t0, error=None, undone=None):
        if error and not receipts:
            self._audit_plan(plan, error["code"])
        r = {"v": RESULT_VERSION, "ok": status == "done", "plan_id": plan["plan_id"], "status": status,
             "steps": receipts, "ms": round((self.b.now() - t0) * 1000)}
        if error:
            r["error"] = error
        if undone is not None:
            r["undone"] = undone
        return redact(r)

    def _run_step(self, plan, s, apps, last_window, effects, ctx, replanned=False):
        t0 = self.b.now()
        action = cat.BY_ID[s["action"]]
        r = dict(s["resolved"])
        if r.get("window") == "$last.window":
            r["window"] = last_window
        desk = self.desk()
        effects.check(s["action"], desk)
        step = {"action": s["action"], "args": s["args"]}

        def resolve(current):
            return resolve_step(step, current, plan["origin"], apps)["resolved"]

        if s["action"] == "app.focus_or_open":
            r = resolve(desk)
        ctx.update(apps=apps, origin=plan["origin"], app=r.get("app"), window=r.get("window"), last_window=None)
        pre_ok = r.get("window", "") is not None and all(predicate(p, r, desk, ctx, self.b) for p in action["pre"])
        if not pre_ok and s["action"] == "app.press":
            raise Denied("no_such_button")
        if not pre_ok and s["action"] in cat.UI_WRITES:
            raise Denied("needs_confirmation")
        if not pre_ok and not replanned:
            try:
                fresh = resolve(desk)
            except Ask:
                raise
            except ActError:
                fresh = None
            if fresh and fresh != s["resolved"] and fresh.get("window") != "$last.window":
                return self._run_step(plan, dict(s, resolved=fresh), apps, last_window, effects, ctx, replanned=True)
        rec = {"i": s["i"], "action": s["action"], "pre": pre_ok, "post": False, "ok": False, "replanned": replanned}
        if not pre_ok:
            rec.update(why="pre_failed", ms=round((self.b.now() - t0) * 1000))
            self._audit_step(plan, s, rec)
            return rec
        self._prepare(s["action"], r, desk, ctx)
        count = effects.count

        def validate(current):
            if effects.count != count:
                return
            try:
                target = resolve(current)
            except Ask:
                raise
            except ActError as e:
                raise Denied(e.code) from e
            if s["action"] == "app.focus_or_open" or isinstance(s["args"].get("window"), dict):
                if target.get("window") != r.get("window"):
                    raise Denied("pre_failed")

        write = partial(effects.call, s["action"], validate=validate)
        with self.b.watch() as w:
            try:
                if s["action"] in ("ui.snapshot", "ui.query"):
                    ctx["ui"] = self.ui_snapshot(r, plan["principal"])
                    ok = True
                elif s["action"] == "app.press":
                    ok = self._press(r, effects, ctx)
                elif s["action"] in cat.UI_WRITES:
                    ok = self._ui_write(s["action"], r, effects, ctx)
                else:
                    ok = self._act(s["action"], r, desk, ctx, write)
            except (Denied, Ask):
                raise
            except ActError:
                ok = False
            post_ok = False
            if ok:
                post_ok = self._wait_post(action, r, ctx, w)
        rec["post"] = post_ok
        rec["ok"] = ok and post_ok
        if not ok:
            rec["why"] = "act_failed"
        elif not post_ok:
            rec["why"] = "post_failed"
        rec["observed_post"] = self._observed(s["action"], r, ctx)
        rec["ms"] = round((self.b.now() - t0) * 1000)
        self._audit_step(plan, s, rec)
        return rec

    def _audit_step(self, plan, s, rec, reason=None):
        if rec["ok"]:
            outcome = "executed" if s["action"] in cat.UI_WRITES else "approved"
        else:
            outcome = "denied" if reason and reason != "act_failed" else "failed"
        self.store.audit(ts=self.b.wall_ms(), principal=plan["principal"], verb=s["action"], args_hash=digest(s["args"]),
                         outcome=outcome, reason=reason or rec.get("why"))

    def _wait_post(self, action, r, ctx, w):
        deadline = self.b.now() + action["timeout_ms"] / 1000.0
        cap = 0.25 if action["events"] else 0.05
        while True:
            desk = self.desk()
            ctx["desk"] = desk
            if all(predicate(p, r, desk, ctx, self.b) for p in action["post"]):
                return True
            left = deadline - self.b.now()
            if left <= 0:
                return False
            w.next(min(left, cap), action["events"])

    def _observed(self, aid, r, ctx):
        d = ctx.get("desk")
        if not d:
            return {}
        o = {"focus": d["focus"], "shown": deskmod.shown(d)}
        win = ctx.get("window")
        c = deskmod.client(d, win) if win else None
        if c:
            o["window"] = {k: c[k] for k in ("address", "class", "workspace", "monitor", "floating", "fullscreen")}
        if aid.startswith("panel.") or aid == "session.lock":
            o["panel"] = _panel_state(d)
        return o

    def _prepare(self, aid, r, desk, ctx):
        ctx["before_shown"] = deskmod.shown(desk)
        ctx["before_focus"] = dict(desk["focus"])
        ctx["before_addrs"] = {c["address"] for c in desk["clients"]}
        ctx["monitor_given"] = bool(r.get("monitor"))
        ctx["monitor_at_act"] = r.get("monitor") or desk["focus"]["monitor"]
        ctx["before_panel"] = _panel_state(desk)
        win = r.get("window")
        c = deskmod.client(desk, win) if win else None
        if c:
            ctx["before_window"] = {k: c[k] for k in ("workspace", "monitor", "floating", "fullscreen", "at", "size")}
        if aid == "workspace.go":
            mon = ctx["monitor_at_act"]
            ctx["want_id"] = r["id"] if "id" in r else _workspace_id(r["n"], mon, desk)
            r["id"] = ctx["want_id"]
            r["monitor"] = mon
        if aid == "window.move_to_workspace":
            mon = r.get("monitor") or (c["monitor"] if c else desk["focus"]["monitor"])
            ctx["want_id"] = r["id"] if "id" in r else _workspace_id(r["n"], mon, desk)
            r["id"] = ctx["want_id"]
        if aid in ("window.fullscreen", "window.float") and c:
            cur = (c["fullscreen"] != 0) if aid == "window.fullscreen" else c["floating"]
            st = r.get("state", "toggle")
            ctx["want_state"] = (not cur) if st == "toggle" else st == "on"
            ctx["cur_state"] = cur
        if aid.startswith("volume."):
            v = self.b.volume() or {"level": 0, "muted": False}
            ctx["before_volume"] = v
            if aid == "volume.set":
                ctx["want_level"] = r["level"]
            elif aid == "volume.step":
                ctx["want_level"] = max(0, min(100, v["level"] + r["delta"]))
            else:
                st = r.get("state", "toggle")
                ctx["want_state"] = (not v["muted"]) if st == "toggle" else st == "on"
        if aid == "media.control":
            ctx["before_media"] = self.b.media() or {}
        held = {"notify.hold": self.b.dnd, "awake.hold": self.b.awake}.get(aid)
        if held:
            ctx["before_state"] = held()
            ctx["want_state"] = (not ctx["before_state"]) if r["state"] == "toggle" else r["state"] == "on"
        if aid == "look.appearance":
            ctx["before_mode"] = self.b.appearance()
        if aid == "timer.start":
            ctx["before_timers"] = {t["id"] for t in self.b.timers()}
        if aid == "origin.return":
            o = ctx["origin"]
            ctx["want_id"] = o.get("workspace")

    def _act(self, aid, r, desk, ctx, write):
        b = self.b
        dispatch = partial(write, b.dispatch)
        kuwai_lua = b.has_kuwai_lua()
        if aid == "desk.state":
            return True
        if aid == "workspace.go":
            if kuwai_lua and r.get("n"):
                return dispatch("kuwai.desktop(%s, %s)" % (lua_int(r["n"], 1, 10), lua_str(r["monitor"])))
            if kuwai_lua:
                return self._show(r["monitor"], r["id"], dispatch)
            ok = not ctx.get("monitor_given") or dispatch("hl.dsp.focus({ monitor = %s })" % lua_str(r["monitor"]))
            return ok and dispatch("hl.dsp.focus({ workspace = %s })" % lua_int(r["id"]))
        if aid == "workspace.back":
            return dispatch('hl.dsp.focus({ workspace = "previous_per_monitor" })')
        if aid == "monitor.focus":
            return dispatch("hl.dsp.focus({ monitor = %s })" % lua_str(r["monitor"]))
        if aid == "window.focus":
            return dispatch("hl.dsp.focus({ window = %s })" % lua_addr(r["window"]))
        if aid == "window.move_to_workspace":
            ok = dispatch("hl.dsp.window.move({ window = %s, workspace = %s, follow = false })" % (lua_addr(r["window"]), lua_int(ctx["want_id"])))
            if ok and r.get("follow"):
                ok = dispatch("hl.dsp.focus({ window = %s })" % lua_addr(r["window"]))
            return ok
        if aid == "window.move_to_monitor":
            return dispatch("hl.dsp.window.move({ window = %s, monitor = %s })" % (lua_addr(r["window"]), lua_str(r["monitor"])))
        if aid == "window.fullscreen":
            if ctx.get("cur_state") == ctx.get("want_state"):
                return True
            mode = "maximized" if r.get("mode") == "maximized" else "fullscreen"
            return dispatch('hl.dsp.window.fullscreen({ mode = "%s", window = %s })' % (mode, lua_addr(r["window"])))
        if aid == "window.float":
            if ctx.get("cur_state") == ctx.get("want_state"):
                return True
            act = "enable" if ctx["want_state"] else "disable"
            return dispatch('hl.dsp.window.float({ window = %s, action = "%s" })' % (lua_addr(r["window"]), act))
        if aid == "window.center":
            return dispatch("hl.dsp.window.center({ window = %s })" % lua_addr(r["window"]))
        if aid in ("app.open", "app.focus_or_open"):
            if r.get("window"):
                return dispatch("hl.dsp.focus({ window = %s })" % lua_addr(r["window"]))
            ok, out = write(b.ipc, "apps", "open", r["app"])
            return ok and out.strip() != "false"
        if aid in ("panel.open", "panel.toggle", "panel.close", "session.lock"):
            if aid == "panel.open" and _panel_state(desk) == _panel_key(r.get("panel")) and not r.get("page"):
                return True
            call = cat.panel_call(aid, r)
            if call[0] == "global":
                if aid == "panel.open" and _panel_state(desk) == "clipboard":
                    return True
                if aid == "panel.close" and _panel_state(desk) != "clipboard":
                    return True
                return dispatch("hl.dsp.global(%s)" % lua_str(call[1]))
            ok, out = write(b.ipc, *call[1:])
            return ok
        if aid == "volume.set":
            return write(b.set_volume, r["level"])
        if aid == "volume.step":
            return write(b.set_volume, ctx["want_level"])
        if aid == "volume.mute":
            return write(b.set_mute, ctx["want_state"])
        if aid == "media.control":
            return write(b.media_cmd, r["command"])
        if aid == "notify.hold":
            return ctx["before_state"] == ctx["want_state"] or write(b.set_dnd, ctx["want_state"])
        if aid == "awake.hold":
            return ctx["before_state"] == ctx["want_state"] or write(b.set_awake, ctx["want_state"])
        if aid == "look.appearance":
            return ctx["before_mode"] == r["mode"] or write(b.set_appearance, r["mode"])
        if aid == "timer.start":
            return write(b.start_timer, r["seconds"])
        if aid == "agent.go":
            return write(b.ipc, "agents", "go")[0]
        if aid == "origin.return":
            return self._return_to(ctx["origin"], desk, dispatch)
        raise ActError("unknown_action")

    def _show(self, mon, wid, dispatch):
        if self.b.has_kuwai_lua():
            return dispatch("kuwai.show_ws(%s, %s)" % (lua_str(mon), lua_int(wid)))
        return dispatch("hl.dsp.focus({ workspace = %s })" % lua_int(wid))

    def _return_to(self, o, desk, dispatch):
        win = o.get("window")
        if win and deskmod.client(desk, win):
            c = deskmod.client(desk, win)
            if deskmod.shown(desk).get(c["monitor"]) != c["workspace"] and c["workspace"] > 0:
                self._show(c["monitor"], c["workspace"], dispatch)
            return dispatch("hl.dsp.focus({ window = %s })" % lua_addr(win))
        mon = o.get("monitor")
        if deskmod.monitor(desk, mon) is None:
            return False
        if o.get("workspace") is not None and deskmod.shown(desk).get(mon) != o["workspace"]:
            return self._show(mon, o["workspace"], dispatch)
        return dispatch("hl.dsp.focus({ monitor = %s })" % lua_str(mon))

    def _undo_record(self, s, ctx):
        aid = s["action"]
        bw = ctx.get("before_window")
        win = ctx.get("window")
        if aid in ("window.move_to_workspace", "window.move_to_monitor") and bw:
            return {"kind": "move_back", "window": win, "workspace": bw["workspace"]}
        if aid in ("window.fullscreen", "window.float") and bw:
            return {"kind": "set_back", "action": aid, "window": win, "state": "on" if ctx.get("cur_state") else "off",
                    "mode": s["resolved"].get("mode", "fullscreen")}
        if aid == "window.center" and bw:
            return {"kind": "place_back", "window": win, "at": bw["at"]}
        if aid.startswith("volume.") and ctx.get("before_volume"):
            return {"kind": "volume_back", "level": ctx["before_volume"]["level"], "muted": ctx["before_volume"]["muted"]}
        if aid == "media.control" and s["resolved"].get("command") in ("play", "pause", "play-pause"):
            st = (ctx.get("before_media") or {}).get("status")
            return {"kind": "media_back", "command": "play" if st == "Playing" else "pause"}
        if aid in ("notify.hold", "awake.hold") and "before_state" in ctx:
            return {"kind": "held_back", "action": aid, "state": bool(ctx["before_state"])}
        if aid == "look.appearance" and ctx.get("before_mode"):
            return {"kind": "look_back", "mode": ctx["before_mode"]}
        if aid == "timer.start":
            return {"kind": "timer_gone", "timer": ctx.get("timer")}
        if aid in cat.UI_WRITES:
            return {"kind": "none"}
        if aid == "panel.open":
            return {"kind": "panel_close", "panel": s["resolved"].get("panel")}
        if aid == "app.open" or aid == "app.focus_or_open":
            return {"kind": "kept", "window": ctx.get("last_window")}
        return {"kind": "nav"}

    def _undo_one(self, u, effects):
        desk = self.desk()
        k = u.get("kind")
        try:
            if k == "move_back" and deskmod.client(desk, u["window"]):
                dispatch = partial(effects.call, "window.move_to_workspace", self.b.dispatch)
                return dispatch("hl.dsp.window.move({ window = %s, workspace = %s, follow = false })" % (lua_addr(u["window"]), lua_int(u["workspace"])))
            if k == "set_back" and deskmod.client(desk, u["window"]):
                dispatch = partial(effects.call, u["action"], self.b.dispatch)
                c = deskmod.client(desk, u["window"])
                want = u["state"] == "on"
                if u["action"] == "window.float":
                    if c["floating"] != want:
                        return dispatch('hl.dsp.window.float({ window = %s, action = "%s" })' % (lua_addr(u["window"]), "enable" if want else "disable"))
                    return True
                if (c["fullscreen"] != 0) != want:
                    return dispatch('hl.dsp.window.fullscreen({ mode = "%s", window = %s })' % ("maximized" if u.get("mode") == "maximized" else "fullscreen", lua_addr(u["window"])))
                return True
            if k == "place_back" and deskmod.client(desk, u["window"]):
                dispatch = partial(effects.call, "window.center", self.b.dispatch)
                return dispatch("hl.dsp.window.move({ window = %s, x = %s, y = %s })" % (lua_addr(u["window"]), lua_int(u["at"][0]), lua_int(u["at"][1])))
            if k == "volume_back":
                return (effects.call("volume.set", self.b.set_volume, int(u["level"]))
                        and effects.call("volume.mute", self.b.set_mute, bool(u["muted"])))
            if k == "media_back":
                return effects.call("media.control", self.b.media_cmd, u["command"])
            if k == "held_back":
                return effects.call(u["action"], self.b.set_dnd if u["action"] == "notify.hold" else self.b.set_awake, bool(u["state"]))
            if k == "look_back":
                return effects.call("look.appearance", self.b.set_appearance, u["mode"])
            if k == "timer_gone":
                return u["timer"] is None or effects.call("timer.start", self.b.cancel_timer, u["timer"])
            if k == "panel_close":
                dispatch = partial(effects.call, "panel.close", self.b.dispatch)
                call = cat.panel_call("panel.close", {"panel": u.get("panel")})
                if call[0] == "global":
                    return _panel_state(desk) != "clipboard" or dispatch("hl.dsp.global(%s)" % lua_str(call[1]))
                return effects.call("panel.close", self.b.ipc, *call[1:])[0]
        except Denied:
            raise
        except ActError:
            return False
        return True

    def _restore_nav(self, before, effects):
        dispatch = partial(effects.call, "workspace.go", self.b.dispatch)
        desk = self.desk()
        focus = before.get("focus") or {}
        fmon = focus.get("monitor")
        ok = True
        order = [m for m in before.get("shown", {}) if m != fmon] + ([fmon] if fmon in before.get("shown", {}) else [])
        for mon in order:
            wid = before["shown"][mon]
            if deskmod.monitor(desk, mon) is None or wid is None:
                continue
            if deskmod.shown(desk).get(mon) != wid:
                try:
                    ok = self._show(mon, wid, dispatch) and ok
                except Denied:
                    raise
                except ActError:
                    ok = False
                desk = self.desk()
        win = focus.get("window")
        try:
            if win and deskmod.client(desk, win):
                ok = effects.call("window.focus", self.b.dispatch, "hl.dsp.focus({ window = %s })" % lua_addr(win)) and ok
            elif fmon and deskmod.monitor(desk, fmon):
                ok = effects.call("monitor.focus", self.b.dispatch, "hl.dsp.focus({ monitor = %s })" % lua_str(fmon)) and ok
        except Denied:
            raise
        except ActError:
            ok = False
        desk = self.desk()
        back = desk["focus"]["window"] == win if win and deskmod.client(desk, win) else desk["focus"]["monitor"] == fmon
        return ok and back

    def _undo(self, plan, effects, rollback=False):
        count = effects.count
        steps = []
        result = {"ok": False, "steps": steps, "focus_back": False}
        try:
            for i, u in reversed(list(enumerate(plan.get("undo_steps") or []))):
                aid = plan["steps"][i]["action"]
                effects.check(aid, self.desk())
                if u["kind"] == "none":
                    continue
                if u["kind"] in ("nav", "kept"):
                    if rollback:
                        steps.append({"i": i, "kind": u["kind"], "ok": True})
                    continue
                steps.append({"i": i, "kind": u["kind"], "ok": bool(self._undo_one(u, effects))})
            nav_ok = not any(s["tier"] == 1 and s["action"] not in cat.IN_PLACE for s in plan["steps"]) or self._restore_nav(plan["before"], effects)
            result.update(ok=nav_ok and all(x["ok"] for x in steps), focus_back=nav_ok)
        except Denied as e:
            result.update(error=e.doc(), partial=effects.count > count)
        self.store.audit(ts=self.b.wall_ms(), principal=plan["principal"], verb="undo",
                         outcome="approved" if result["ok"] else "denied", reason=result.get("error", {}).get("code"))
        return result

    def undo(self, plan_id=None):
        t0 = self.b.now()
        plan = None
        if plan_id:
            plan = self.store.load_plan(plan_id)
            if plan is None:
                raise ActError("no_such_plan")
        else:
            plan = next((p for p in self.store.recent_plans(50) if p.get("status") in ("done", "stopped")), None)
        if plan is None or plan.get("status") not in ("done", "stopped") or "before" not in plan:
            raise ActError("nothing_to_undo")
        if plan["tier"] == 2 and not any(s["tier"] == 1 for s in plan["steps"]):
            raise ActError("nothing_to_undo")
        result = self._undo(plan, _Effects(self, plan))
        status = "undone" if result["ok"] else "undo_partial"
        if "error" in result:
            status = "undo_partial" if result["partial"] else "refused"
        else:
            plan["status"] = "undone"
            plan["updated_ms"] = self.b.wall_ms()
            self.store.save_plan(plan)
        result["undo"] = result.pop("steps")
        result.update(v=RESULT_VERSION, plan_id=plan["plan_id"], status=status, ms=round((self.b.now() - t0) * 1000),
                      kept=[u.get("window") for u in plan.get("undo_steps") or [] if u.get("kind") == "kept"])
        return result

    def journal(self, n=20):
        rows = []
        for p in self.store.recent_plans(n):
            rows.append({"plan_id": p["plan_id"], "status": p.get("status"), "principal": p.get("principal"),
                         "created_ms": p.get("created_ms"), "summary": p.get("summary"), "tier": p.get("tier"),
                         "ms": p.get("ms")})
        return {"v": 1, "plans": rows}


def grant_lease(store, principal, ttl_s, now_ms, scope=("nav",)):
    if not AGENT_NAME.match(str(principal or "")):
        raise ActError("bad_principal")
    ttl_s = max(10, min(LEASE_MAX_S, int(ttl_s)))
    with store.locked():
        leases = [l for l in store.leases() if l["expires_ms"] > now_ms
                  and (l.get("principal") != principal or not set(scope).intersection(l["scope"]))]
        lease = {"id": secrets.token_hex(4), "principal": principal, "scope": list(scope), "expires_ms": now_ms + ttl_s * 1000,
                 "granted_ms": now_ms, "fails": 0, "paused": False}
        leases.append(lease)
        store.save_leases(leases)
    store.audit(ts=now_ms, principal="owner-key", verb="lease_grant", outcome="approved")
    return lease


def revoke_leases(store, now_ms, lease_id=None):
    """Every lease, one by its id, or one agent's by its name."""
    with store.locked():
        leases = store.leases()
        keep = [l for l in leases if lease_id and lease_id not in (l.get("id"), l.get("principal"))]
        store.save_leases(keep)
    store.audit(ts=now_ms, principal="owner-key", verb="lease_revoke", outcome="approved")
    return {"v": 1, "ok": True, "revoked": len(leases) - len(keep)}
