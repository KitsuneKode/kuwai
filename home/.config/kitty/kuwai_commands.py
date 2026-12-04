"""kuwai's kitty watcher: a long command ending in a pane you're not looking at
goes to the notch (bin/kuwai-command-done), with the pane to jump back to.

kitty loads it through `watcher kuwai_commands.py` (kuwai-commands.conf) and
calls it for every window; it does nothing until a command ends."""
import os
import shutil
from pathlib import Path

FLOOR_S = 5.0
HELPER = "kuwai-command-done"
_started: dict = {}


def helper_path(here=None, env=None, home=None):
    """The helper beside this file's kuwai checkout (the config is a link into
    it), else $KUWAI_ROOT's, else the installed copy's, else PATH's."""
    env = os.environ if env is None else env
    here = Path(__file__ if here is None else here)
    home = Path.home() if home is None else Path(home)
    roots = []
    try:
        real = here.resolve()
        if len(real.parents) > 3:
            roots.append(real.parents[3])
    except OSError:
        pass
    if env.get("KUWAI_ROOT"):
        roots.append(Path(env["KUWAI_ROOT"]))
    roots.append(Path(env.get("XDG_DATA_HOME") or home / ".local/share") / "kuwai")
    for root in roots:
        cand = root / "bin" / HELPER
        if cand.is_file() and os.access(cand, os.X_OK):
            return str(cand)
    return shutil.which(HELPER) or ""


def focused(boss, window):
    try:
        return bool(boss.notification_manager.channel.ui_state(window.id).has_keyboard_focus)
    except Exception:
        try:
            from kitty.fast_data_types import current_focused_os_window_id
            return bool(window.is_active and window.os_window_id == current_focused_os_window_id())
        except Exception:
            return False


def argv_for(helper, window_id, pid, socket, status, seconds, cmdline):
    return [helper, "done", "--window", str(int(window_id)), "--pid", str(int(pid)), "--socket", socket or "",
            "--status", str(int(status)), "--seconds", f"{float(seconds):.1f}", "--", str(cmdline or "")]


def finished(boss, window, data, spawn=None):
    began = _started.pop(window.id, None)
    if began is None:
        return None
    seconds = float(data.get("time", 0.0)) - float(began)
    if seconds < FLOOR_S or focused(boss, window):
        return None
    helper = helper_path()
    if not helper:
        return None
    try:
        status = int(data.get("exit_status") or 0)
    except (TypeError, ValueError):
        status = 0
    argv = argv_for(helper, window.id, os.getpid(), getattr(boss, "listening_on", "") or "", status, seconds,
                    data.get("cmdline", ""))
    if spawn is None:
        from kitty.utils import open_cmd as spawn
    try:
        spawn(argv)
    except Exception:
        return None
    return argv


def on_cmd_startstop(boss, window, data):
    if data.get("is_start"):
        _started[window.id] = float(data.get("time", 0.0))
        return
    finished(boss, window, data)


def on_close(boss, window, data):
    _started.pop(window.id, None)


def attach(window):
    lists = getattr(window, "watchers", None)
    if lists is None:
        return False
    added = False
    for name, fn in (("on_cmd_startstop", on_cmd_startstop), ("on_close", on_close)):
        lst = getattr(lists, name, None)
        if isinstance(lst, list) and fn not in lst:
            lst.append(fn)
            added = True
    return added


def on_load(boss, data):
    try:
        windows = list(boss.all_windows)
    except Exception:
        return
    for w in windows:
        attach(w)
