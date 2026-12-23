"""Resolve operator-named switches exclusively through Kuwai's settings registry."""
import asyncio
from dataclasses import dataclass
import re

import kuwai_act as act


@dataclass(frozen=True)
class Switch:
    ref: str
    name: str
    value: bool


def command(words):
    if words in ("list settings", "what settings are visible", "list switches"):
        return "", None
    match = re.fullmatch(r"turn (on|off) (.{1,90})", words)
    if match:
        return match[2], match[1] == "on"
    match = re.fullmatch(r"(?:set|turn) (.{1,90}) (on|off)", words)
    if match:
        return match[1], match[2] == "on"
    return None


def visible(ex, principal):
    doc = ex.ui_snapshot({"format": "json", "panel": "settings", "limit": 200}, principal)
    rows = doc.get("controls", [])
    if not isinstance(rows, list) or doc.get("more") or doc.get("total") != len(rows):
        raise act.Denied("changed")
    return [Switch(c["ref"], c["name"], c["value"]) for c in rows
            if isinstance(c, dict) and c.get("panel") == "settings" and c.get("role") == "switch"
            and c.get("secret") is False and c.get("enabled") is True
            and isinstance(c.get("name"), str) and c["name"].isprintable() and 0 < len(c["name"]) <= 90
            and isinstance(c.get("ref"), str) and 0 < len(c["ref"]) <= 128
            and isinstance(c.get("actions"), list) and "set" in c["actions"] and type(c.get("value")) is bool]


def matching(rows, name):
    return [r for r in rows if r.name.casefold() == name.casefold()]


def set_switch(ex, principal, target, value, revoked, origin, lease_id):
    sent = False

    def gate(aid, desk):
        nonlocal sent
        lease = act.live_lease(ex.store, principal, ex.b.wall_ms())
        if (sent or aid != "ui.set" or revoked.is_set() or not lease or lease["id"] != lease_id
                or desk["focus"] != origin or matching(visible(ex, principal), target.name) != [target]
                or revoked.is_set()):
            raise act.Denied("changed")
        sent = True

    try:
        if revoked.is_set() or matching(visible(ex, principal), target.name) != [target]:
            return "changed", False
        writer = act.Executor(ex.b, ex.store, before_dispatch=gate, cancelled=revoked.is_set)
        plan = writer.plan({"principal": principal, "steps": [{"action": "ui.set", "args": {
            "panel": "settings", "ref": target.ref, "value": value}}]})
        result = writer.apply(plan["plan_id"])
        if result["status"] != "done":
            return (result.get("error") or {}).get("code", "refused"), sent
        expected = Switch(target.ref, target.name, value)
        if matching(visible(ex, principal), target.name) == [expected]:
            return "verified", True
        return "unverified", True
    except act.ActError as error:
        return error.code, sent
    except (OSError, ValueError, TypeError, KeyError):
        return "unavailable", sent


async def apply(session, principal, target, value, origin, lease_id, revoked, turn):
    try:
        result, sent = await asyncio.get_running_loop().run_in_executor(
            session.writes, set_switch, session.ex, principal, target, value, revoked, origin, lease_id)
    finally:
        session.writer = None
    state = "on" if value else "off"
    if result == "verified":
        line = f"{target.name} is {state}."
    elif sent:
        line = "I couldn't verify the setting. Check its current state."
    else:
        line = "The change wasn't applied."
    session.send("receipt", line, request_turn=turn, status=result, dispatched=sent,
                 speak=not session.muted and not revoked.is_set())


async def respond(session, principal, request, desk, turn):
    name, value = request
    revoked = session.revoked
    session.options = []
    session.selected = None
    try:
        lease = act.live_lease(session.ex.store, principal, session.ex.b.wall_ms())
        if value is not None and (not lease or lease.get("paused")):
            session.reply("Changing settings needs an active session lease.")
            return
        rows = await asyncio.get_running_loop().run_in_executor(session.pool, visible, session.ex, principal)
        after = await session.read()
    except (act.ActError, OSError, TypeError, ValueError):
        session.reply("I couldn't read the settings.")
        return
    if (turn != session.turn or revoked.is_set() or desk["focus"] != after["focus"]
            or after["privacy"]["locked"] is not False or after["privacy"]["share_active"] is not False):
        return
    if value is None:
        session.reply(", ".join(f"{r.name} {'on' if r.value else 'off'}" for r in rows[:8])
                      or "Open a Settings page with switches first.")
        return
    options = matching(rows, name)
    if len(options) != 1:
        session.reply("Choose a unique switch name from the open Settings page.")
    elif options[0].value == value:
        session.reply("That switch is already set.")
    elif session.writer:
        session.reply("Still checking the last change.")
    else:
        session.send("approval", "Review the change in the island.")
        session.writer = asyncio.create_task(apply(
            session, principal, options[0], value, desk["focus"], lease["id"], revoked, turn))
