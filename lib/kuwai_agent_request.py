"""What an agent is asking to do, in the words the island shows, and how that agent is told yes or no.

Only the tools and fields its maker documents are put into words. Anything else gives None, which means
kuwai makes no decision and the agent asks in its own terminal.
"""
import os
import re

TEXT_MAX = 4000
PATH_KEYS = ("file_path", "filePath", "absolute_path", "notebook_path", "path")
PATHLIKE = re.compile(r"path|file|dir|target|dest", re.I)
QUIET_KEYS = ("command", "description", "summary", "timeout", "run_in_background", "is_background", "background")

FOLDER_KEYS = ("directory", "workdir", "working_dir", "cwd")

RUN = {"claude": ("Bash",), "codex": ("Bash",), "qwen": ("run_shell_command",), "kiro": ("execute_bash",), "devin": ("exec",), "opencode": ("shell",)}
EDIT = {"claude": ("Edit", "MultiEdit", "Write", "NotebookEdit"), "qwen": ("edit", "write_file"), "kiro": ("fs_write", "fs_append", "str_replace"),
        "devin": ("edit", "write"), "opencode": ("edit", "write")}
READ = {"claude": ("Read",), "qwen": ("read_file",), "kiro": ("read_file",), "devin": ("read",), "opencode": ("read",)}
FETCH = {"claude": ("WebFetch",), "qwen": ("web_fetch",), "opencode": ("webfetch",)}
DELETE = {"kiro": ("delete_file",)}
PATCH = {"codex": ("apply_patch",)}

DENIED = "The user said no to this from their desktop."


def _text(value):
    return value if isinstance(value, str) and value.strip() else ""


def _place(path, cwd, home):
    """The file that would really be touched: links followed, home shortened."""
    full = os.path.realpath(os.path.join(cwd or "/", os.path.expanduser(path)))
    return "~" + full[len(home):] if home and full.startswith(home.rstrip("/") + "/") else full


def _command(given):
    command = _text(given.get("command"))
    more = [(k, v) for k, v in given.items() if k not in QUIET_KEYS and v not in (None, False, "", [], {})]
    if not command or any(not isinstance(v, (str, int, float)) for _, v in more):
        return None
    return command + "".join("\n" + _aside(k, v) for k, v in more), bool(more)


def _aside(key, value):
    if key == "dangerouslyDisableSandbox":
        return "outside its sandbox"
    return f"in {value}" if key in FOLDER_KEYS else f"{key}: {value}"


def _file(given, cwd, home):
    named = {k: v for k, v in given.items() if k in PATH_KEYS and v not in (None, "")}
    if any(PATHLIKE.search(k) and v not in (None, False, "", [], {}) for k, v in given.items() if k not in named):
        return None
    if not named or not all(_text(v) for v in named.values()):
        return None
    if not all(os.path.isabs(os.path.expanduser(v)) for v in named.values()) and not os.path.isabs(cwd):
        return None
    places = {_place(v, cwd, home) for v in named.values()}
    return places.pop() if len(places) == 1 else None


def _patch(given, cwd, home):
    text = _text(given.get("command"))
    if "*** Begin Patch" not in text or not os.path.isabs(cwd):
        return None
    found = re.findall(r"^\*\*\* (Update File|Add File|Delete File|Move to): (.+?)\s*$", text, re.M)
    if not found or len(found) != len(re.findall(r"^\s*\*\*\* (?!Begin Patch|End Patch|End of File)", text, re.M)):
        return None
    word = {"Update File": "", "Add File": "new ", "Delete File": "delete ", "Move to": "move to "}
    return "\n".join(word[how] + _place(path, cwd, home) for how, path in found), len(found) > 1 or found[0][0] == "Delete File"


def request(agent, payload, home=""):
    """{kind, tool, what, hold, cut} for a question kuwai can put in words, otherwise None."""
    tool, given, cwd = payload.get("tool_name"), payload.get("tool_input"), _text(payload.get("cwd"))
    if not isinstance(tool, str) or not isinstance(given, dict):
        return None
    what, hold, kind = None, False, ""
    if tool in RUN.get(agent, ()):
        kind = "command"
        what, hold = _command(given) or (None, False)
    elif tool in PATCH.get(agent, ()):
        kind = "write"
        what, hold = _patch(given, cwd, home) or (None, False)
    elif tool in EDIT.get(agent, ()):
        kind, what = "write", _file(given, cwd, home)
    elif tool in DELETE.get(agent, ()):
        kind, what, hold = "write", _file(given, cwd, home), True
        what = what and "delete " + what
    elif tool in READ.get(agent, ()):
        kind, what = "read", _file(given, cwd, home)
    elif tool in FETCH.get(agent, ()):
        kind, what = "network", _text(given.get("url"))
    if not what or not _agrees(payload.get("permission"), kind, given, cwd, home):
        return None
    return {"kind": kind, "tool": tool, "what": what[:TEXT_MAX], "hold": hold, "cut": len(what) > TEXT_MAX}


def _agrees(permission, kind, given, cwd, home):
    """Kiro also says what the permission is for: when that isn't the tool's own input, nothing is decided."""
    if permission is None:
        return True
    if not isinstance(permission, dict):
        return False
    command, paths = permission.get("command"), permission.get("paths")
    if command and (kind != "command" or command != given.get("command")):
        return False
    if paths:
        if not isinstance(paths, list) or not all(_text(p) for p in paths):
            return False
        if kind != "command" and {_place(p, cwd, home) for p in paths} != {_file(given, cwd, home)}:
            return False
    return True


def reply(agent, choice):
    """What this agent's documentation says to print for one yes or one no. Never a lasting permission."""
    yes = choice == "allow"
    if agent in ("claude", "codex", "qwen", "kiro"):
        decision = {"behavior": "allow"} if yes else {"behavior": "deny", "message": DENIED}
        named = {} if agent == "kiro" else {"hookEventName": "PermissionRequest"}
        return {"hookSpecificOutput": {**named, "decision": decision}}
    if agent == "devin":
        return {"decision": "approve"} if yes else {"decision": "block", "reason": DENIED}
    if agent == "opencode":
        return {"decision": "once" if yes else "reject"}
    return None
