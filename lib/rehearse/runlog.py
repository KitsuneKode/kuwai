"""What a stage's runtime.log says, scene by scene, and which scenes get a second try.

tests/ui/rehearse.qml writes REHEARSE_BEGIN <id> when a scene starts, REHEARSE_PART/END with its
facts, and REHEARSE_FAULT <id> <why> when the scene could not be staged (the stage then goes on
with the next one). A script error is charged to the scene that was on the stage when it was
logged; one before the first scene belongs to no scene.
"""
import collections
import json
import re
from dataclasses import dataclass, field

ANSI = re.compile(r"\x1b\[[0-9;]*m")
PART = re.compile(r"REHEARSE_PART (\S+) (\d+) (.*)$")
BEGIN = re.compile(r"REHEARSE_BEGIN (\S+)")
FAULT = re.compile(r"REHEARSE_FAULT (\S+) (.*)$")
ERROR = re.compile(r"(TypeError|ReferenceError|SyntaxError|Unable to assign|Component creation is recursing)\b.*")
RETRY = re.compile(r"expected no window")


@dataclass
class Log:
    frames: dict = field(default_factory=dict)
    faults: dict = field(default_factory=dict)
    errors: dict = field(default_factory=dict)
    loose: list = field(default_factory=list)
    begun: list = field(default_factory=list)


def plain_error(line):
    """A script error without what changes from run to run (addresses, type numbers, counts)."""
    said = ERROR.search(line)
    if not said:
        return None
    text = re.sub(r"0x[0-9a-fA-F]+", "0x", said[0])
    return re.sub(r"_QMLTYPE_\d+", "", text).strip()


def parse(text):
    log, parts, now = Log(), collections.defaultdict(dict), None
    errors = collections.defaultdict(collections.Counter)
    for raw in text.splitlines():
        line = ANSI.sub("", raw)
        m = PART.search(line)
        if m:
            parts[m[1]][int(m[2])] = m[3]
            continue
        m = BEGIN.search(line)
        if m:
            now = m[1]
            log.begun.append(now)
            continue
        m = FAULT.search(line)
        if m:
            log.faults.setdefault(m[1], m[2].strip())
            continue
        said = plain_error(line)
        if said:
            if now is None:
                log.loose.append(said)
            else:
                errors[now][said] += 1
    for sid, pieces in parts.items():
        try:
            log.frames[sid] = json.loads("".join(pieces[i] for i in sorted(pieces)))
        except ValueError:
            pass
    for sid, counted in errors.items():
        log.errors[sid] = [f"{what} ({n} times)" if n > 1 else what for what, n in counted.items()]
    return log


def retry_reason(sid, log, image_size=None):
    """Why this scene gets a second try, or None: a frame never drawn, a window that would not close,
    or a stage that stopped before the scene reached its picture."""
    said = log.faults.get(sid)
    if said is not None:
        return said if RETRY.search(said) else None
    if sid not in log.frames:
        return "the stage stopped before this scene was pictured"
    if image_size is not None and (image_size[0] < 3 or image_size[1] < 3):
        return "the surface was never drawn (%dx%d px)" % tuple(image_size)
    return None
