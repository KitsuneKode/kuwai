"""Short true answers about the desktop. Each topic reads one thing kuwai already knows; None when it can't."""
import json
from pathlib import Path
import time

import kuwai_kuu_intent as intent

POWER = Path("/sys/class/power_supply")
LINE = 150


def clip(text, size=46):
    text = " ".join("".join(c if c.isprintable() else " " for c in str(text or "")).split())
    return text if len(text) <= size else text[:size - 1].rstrip() + "…"


def listed(names, limit=5):
    names = list(dict.fromkeys(n for n in names if n))
    more = len(names) - limit
    if more > 0:
        return ", ".join(names[:limit]) + f" and {more} more"
    return " and ".join([", ".join(names[:-1]), names[-1]] if len(names) > 1 else names)


def doc(b, *call):
    ok, raw = b.ipc(*call)
    try:
        return json.loads(raw) if ok else None
    except ValueError:
        return None


def span(seconds):
    seconds = max(0, round(seconds))
    if seconds < 60:
        return f"{seconds} second{'s' * (seconds != 1)}"
    minutes = round(seconds / 60)
    hours = f"{minutes // 60} hour{'s' * (minutes // 60 != 1)}"
    return f"{minutes} minute{'s' * (minutes != 1)}" if minutes < 60 else hours + (f" {minutes % 60} min" if minutes % 60 else "")


def agents(b, world):
    d = doc(b, "agents", "state")
    if not isinstance(d, dict):
        return None
    tally, first = d.get("tally") or {}, d.get("next")
    needs, working, done = (int(tally.get(k) or 0) for k in ("needs", "working", "done"))
    busy = f"{working} working" if working else ""
    if needs and first:
        who = clip(first.get("who") or "An agent", 18)
        return ". ".join(filter(None, [f"{who} needs you: {clip(first.get('title'), 40)}" if needs == 1 else f"{needs} agents need you. First, {who}: {clip(first.get('title'), 32)}", busy])) + "."
    if working:
        return f"{working} working. Nobody needs you."
    return f"{done} finished. Nobody needs you." if done else "No agents are running."


def notifications(b, world):
    rows = doc(b, "notifs", "recent")
    if not isinstance(rows, list):
        return None
    if not rows:
        return "Nothing. You're up to date."
    fresh = [r for r in rows if r.get("unread")] or rows
    what = [f"{clip(r.get('app'), 16)}, {clip(r.get('title'), 32)}" for r in fresh[:3]]
    head = f"{len(fresh)} new" if any(r.get("unread") for r in rows) else "Nothing new. Last"
    return f"{head}: " + "; ".join(what) + "."


def song(b, world):
    code, raw = b._tool(["playerctl", "metadata", "--format", "{{title}}\n{{artist}}"])
    title, _, artist = raw.strip().partition("\n")
    if code or not title:
        return "Nothing is playing."
    return clip(title) + (f", by {clip(artist, 32)}." if artist.strip() else ".")


def volume(b, world):
    v = b.volume()
    return None if not v else f"Muted, at {v['level']}%." if v["muted"] else f"{v['level']}%."


def clock(b, world):
    return time.strftime("%H:%M.")


def date(b, world):
    now = time.localtime()
    return time.strftime("%A, ", now) + f"{now.tm_mday} " + time.strftime("%B.", now)


def open_apps(b, world):
    found = {}
    for c in world.windows:
        name = intent.app_say(world, c)
        found[name] = found.get(name, 0) + 1
    if not found:
        return "No windows are open."
    return listed([n if k == 1 else f"{n} ({k})" for n, k in found.items()], 6) + "."


def where(b, world):
    mon = next(m for m in world.desk["monitors"] if m["focused"])
    side = intent.screen_say(world, mon)
    front = f". {intent.app_say(world, world.window)} is in front." if world.window else "."
    return f"Workspace {mon['workspace_n']}" + (f", {side}" if side else "") + front


def timers(b, world):
    rows = b.timers()
    if not rows:
        return "No timer is running."
    left = [t["end"] / 1000 - time.time() for t in rows if not t.get("pausedAt") and t.get("end")]
    if not left:
        return "Your timer is paused."
    return f"{span(min(left))} left." + (f" {len(rows)} timers." if len(rows) > 1 else "")


def battery(b, world):
    for path in sorted(POWER.glob("BAT*")):
        try:
            level = int((path / "capacity").read_text())
            state = (path / "status").read_text().strip().lower()
        except (OSError, ValueError):
            continue
        return f"{level}%" + (", charging." if state == "charging" else ", full." if state == "full" else ".")
    return "This computer has no battery."


def helped(b, world):
    name = intent.app_say(world, world.window) if world.window else "the browser"
    return f"Try “go to {name.lower()}”, “put this on workspace three”, “what is this error” or “stop”."


TOPICS = {"agents": agents, "notifications": notifications, "song": song, "volume": volume, "time": clock, "date": date,
          "open": open_apps, "where": where, "timers": timers, "battery": battery, "help": helped}
FROM_OUTSIDE = {"agents", "notifications", "song"}


def tell(topic, b, world):
    fn = TOPICS.get(topic)
    line = fn(b, world) if fn else None
    return line and (line if len(line) <= LINE else line[:LINE - 1].rstrip() + "…")
