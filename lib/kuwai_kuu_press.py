"""Re-resolve a single named accessible button immediately before an authorized retry."""
import os
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kuwai_act as act
import kuwai_act_live as live
import kuwai_kuu as kuu
import kuwai_kuu_atspi as access
import kuwai_kuu_retry as retry
import kuwai_sight as sight


class Probe(access.Probe):
    def __init__(self, *args):
        super().__init__(*args)
        self.matches = []

    def visit(self, acc, depth, guarded, inside, urgent):
        if not guarded and acc.get_role() == self.a.Role.PUSH_BUTTON and self.label(acc) == retry.LABEL:
            self.matches.append(acc)
        super().visit(acc, depth, guarded, inside, urgent)

    def resolve(self, win, lease_id):
        items = sight.parse(self.run(), win)
        if (len(self.matches) != 1 or self.truncated or self.text_items >= access.MAX_TEXT_ITEMS
                or len(self.items) > access.MAX_ITEMS):
            raise access.Unsafe()
        button = self.matches[0]
        state = button.get_state_set()
        for name in ("ENABLED", "SENSITIVE", "VISIBLE", "SHOWING"):
            if not state.contains(getattr(self.a.StateType, name)):
                raise access.Unsafe()
        if (button.get_name() != retry.LABEL or button.get_process_id() != win.pid
                or tuple(self.local(button) or ()) != retry.candidate(items).rect
                or state.contains(self.a.StateType.DEFUNCT) or state.contains(self.a.StateType.EDITABLE)):
            raise access.Unsafe()
        action = button.get_action_iface()
        if action.get_n_actions() != 1 or action.get_action_name(0).casefold() not in ("click", "press"):
            raise access.Unsafe()
        return button, action, retry.signature(win, items, lease_id)


def require_parent(pid):
    parent = Path("/proc") / str(os.getppid())
    args = (parent / "cmdline").read_bytes().decode().rstrip("\0").split("\0")
    cli = Path(__file__).resolve().parents[1] / "bin/kuwai-kuu"
    if (not sys.flags.isolated or not (parent / "exe").samefile(sys.executable)
            or len(args) < 5 or args[1] != "-I" or (parent / "cwd" / args[2]).resolve() != cli
            or "--screen" not in args[3:] or not any(
                arg == f"--retry-pid={pid}" or (arg == "--retry-pid" and value == str(pid))
                for arg, value in zip(args[3:], args[4:] + [""]))):
        raise access.Unsafe()


def main():
    pid, = map(int, sys.argv[1:])
    require_parent(pid)
    backend = live.LiveBackend()
    executor = act.Executor(backend, act.Store(backend.state))
    permission = retry.Retry(pid, lambda: kuu.session_lease(executor))
    lease_id = permission.lease()
    win = sight.current(executor.desk())

    def check():
        if sight.current(executor.desk()) != win or sight.private_take(backend.rt):
            raise access.Unsafe()
        permission.check(win, lease_id)

    check()
    api = access.load_atspi()
    api.set_timeout(400, 900)
    api.init()
    args = api, pid, *win.frame[2:]
    original, _, expected = Probe(*args).resolve(win, lease_id)
    print("ready", expected.decode(), flush=True)
    if sys.stdin.buffer.readline(16) != b"retry\n":
        return
    check()
    api.get_desktop(0).clear_cache()
    button, action, fresh = Probe(*args).resolve(win, lease_id)
    check()
    if original == button and fresh == expected and action.do_action(0):
        print("sent", flush=True)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.exit(1)
