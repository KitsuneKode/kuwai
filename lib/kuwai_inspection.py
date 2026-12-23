"""Short-lived, per-server references. A read never grants permission to write."""
import json
import re
import time

import kuwai_act as act
from kuwai_desktop import DesktopError, held, generation as epoch


def check(desk, generation):
    if held(desk.meta) or epoch(desk.meta) != generation:
        raise DesktopError("person_has_it", "The person took over. Look again after they give it back.")


def bad():
    raise DesktopError("bad_request", "Check the window, query, reference and value.")


class Inspection:
    def __init__(self):
        self.views = {}

    def forget(self, sid):
        self.views = {key: view for key, view in self.views.items() if key[0] != sid}

    def find(self, desk, query="", window=None, since=None, wait=0):
        if not isinstance(query, str) or len(query) > 120 or type(wait) is not int or not 0 <= wait <= 5:
            bad()
        req = dict(op="elements", query=query, wait=wait)
        if window is not None:
            if not isinstance(window, str) or not 1 <= len(window) <= 120 or wait:
                bad()
            req["window"] = window
        generation = epoch(desk.meta)
        check(desk, generation)
        reply = desk._ask(req)
        check(desk, generation)
        key = (desk.sid, generation, window, query)
        etag = act.digest([key, reply])
        old = self.views.get(key)
        self.views[key] = (etag, time.monotonic(), reply)
        if len(self.views) > 16:
            self.views.pop(next(iter(self.views)))
        field, identity = ("controls", "ref") if window else ("windows", "id")
        rows = reply[field]
        doc = {"ok": True, "etag": etag}
        if window:
            doc.update(window=reply["window"], title_untrusted=reply["title"])
        if old and old[0] == since:
            if since == etag:
                return {"ok": True, "etag": etag, "unchanged": True}
            prior = old[2][field]
            doc["removed"] = [r[identity] for r in prior if r[identity] not in {x[identity] for x in rows}]
            rows = [r for r in rows if r not in prior]
        doc[field + "_untrusted"] = [{k: v for k, v in r.items() if k != "guard"} for r in rows]
        return act.redact(doc)

    def change(self, desk, executor, principal, etag, ref, value=None):
        if not isinstance(ref, str) or not re.fullmatch("[a-f0-9]{8}", ref):
            bad()
        matches = [(generation, reply, row) for (sid, generation, _, _), (tag, at, reply) in self.views.items()
                   if sid == desk.sid and tag == etag and time.monotonic() - at < 60
                   for row in reply.get("controls", []) if row["ref"] == ref]
        if len(matches) != 1:
            raise DesktopError("stale_target", "Look at the control again.")
        generation, reply, row = matches[0]
        check(desk, generation)
        op = row.get("action")
        if op == "check" and type(value) is bool:
            summary = "Turn on" if value else "Turn off"
        elif op in ("fill", "type") and isinstance(value, str) and len(value) <= (128 if op == "type" else 512):
            if not value.isprintable() or act.redact(value) != value:
                bad()
            summary = ("Type " if op == "type" else "Replace with ") + json.dumps(value, ensure_ascii=False)
        elif op == "press" and value is None:
            summary = "Press"
        else:
            bad()
        label = json.dumps([reply["title"], row["name"]], ensure_ascii=True)
        target = dict(target="Private desktop " + desk.sid, summary=summary, ref=label,
                      confirmText="Once within 30 seconds. " + ("Can toggle back." if op == "check" else "No automatic undo."))
        req = dict(op="elements", generation=generation, window=reply["window"], ref=ref, guard=row["guard"], value=value)
        def execute():
            check(desk, generation)
            result = desk._ask(req)
            check(desk, generation)
            return result
        return executor.private_change(principal, target, act.digest(req), execute, desk.authorize)
