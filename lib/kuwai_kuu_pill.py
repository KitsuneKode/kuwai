"""What the voice pill shows for Kuu. The pill is shuush's; these two small files are how anything speaks in it.

do.json says one thing for a moment. do_ask.json holds the choices of an open question: a click on one calls
Kuu back over the shell's own IPC, with the question's id, and Kuu decides whether it is still open.
The pill's Cancel writes wake.cancel, which ends Kuu's session."""
import json
import os
from pathlib import Path
import tempfile

SAY = 80
OUTCOME = {"did": "did", "miss": "miss", "not": "not", "tell": "status", "failed": "failed"}


def short(text):
    text = " ".join("".join(c if c.isprintable() else " " for c in str(text or "")).split())
    return text if len(text) <= SAY else text[:SAY - 1].rstrip() + "…"


def record(event, at_ms):
    """The do.json for one of Kuu's events, or None when the pill has nothing to say about it."""
    kind, line = event["event"], short(event.get("line"))
    base = {"at_ms": at_ms, "take_id": "", "class": "", "say": line, "verb": "kuu"}
    if kind in ("ready", "listening"):
        return {**base, "result": "listening", "verb": "wake", "say": ""}
    if kind == "ask":
        options = [{"n": i, "say": short(o)} for i, o in enumerate(event["options"], 1)]
        return {**base, "result": "ask", "options": options, "until_ms": at_ms + 12000, "ask_id": event["ask"],
                "choices": [f"{event['ask']}o{o['n']}" for o in options], "voice": True}
    if kind == "stopped":
        return {**base, "result": "cancelled"}
    if not line:
        return None
    if kind in ("reply", "receipt"):
        return {**base, "result": OUTCOME.get(event.get("outcome"), "status")}
    if kind in ("reading", "point", "found", "watching", "approval", "expired"):
        return {**base, "result": "status"}
    return {**base, "result": "failed"} if kind in ("error", "unavailable") else None


def card(event, doc):
    plans = [{"do": "ipc", "target": "kuu", "fn": "answer", "args": [event["ask"], str(o["n"])], "say": o["say"], "verb": "kuu"} for o in doc["options"]]
    return {"until_ms": doc["until_ms"], "take_id": "", "class": "", "say": doc["say"], "plans": plans, "verb": "kuu", "voice": True,
            "id": event["ask"], "choices": doc["choices"]}


class Pill:
    def __init__(self, runtime, clock):
        self.dir = Path(runtime) / "voxtype"
        self.clock = clock
        self.at = self.opened = clock()

    def write(self, name, doc):
        with tempfile.NamedTemporaryFile(dir=self.dir, delete=False, mode="w") as f:
            json.dump(doc, f, ensure_ascii=False)
        os.replace(f.name, self.dir / name)

    def __call__(self, event):
        if not self.dir.is_dir():
            return
        at = max(self.clock(), self.at + 1)
        doc = record(event, at)
        if not doc:
            return
        self.at = at
        if event["event"] == "ask" and event["options"]:
            self.write("do_ask.json", card(event, doc))
        self.write("do.json", doc)

    def cancelled(self):
        try:
            return (self.dir / "wake.cancel").stat().st_mtime * 1000 >= self.opened
        except OSError:
            return False
