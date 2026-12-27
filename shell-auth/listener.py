import json
import os
import sys
from pathlib import Path

import gi
gi.require_version("PolkitAgent", "1.0")
gi.require_version("Polkit", "1.0")
from gi.repository import Gio, GLib, Polkit, PolkitAgent

sys.path.insert(0, str(Path(__file__).resolve().parent))
from request import inspect_request, identity


def emit(event, **fields):
    print(json.dumps(dict(event=event, **fields), ensure_ascii=True), flush=True)


def cancelled(task):
    task.return_error(GLib.Error.new_literal(Polkit.error_quark(), "Cancelled", Polkit.Error.CANCELLED))


class Listener(PolkitAgent.Listener):
    def __init__(self):
        super().__init__()
        self.queue = []
        self.session = None
        self.serial = 0
        self.waiting = False
        self.current = 0

    def do_initiate_authentication(self, action, message, icon, details, cookie, identities, cancel, callback, data):
        task = Gio.Task.new(self, cancel, callback, None)
        task.set_check_cancellable(False)
        users = [u for u in identities if isinstance(u, Polkit.UnixUser)]
        if not users or len(self.queue) >= 16:
            cancelled(task)
            return
        user = next((u for u in users if u.get_uid() == os.getuid()), users[0])
        request = dict(task=task, user=user, cookie=cookie, attempts=0, watch=0, fd=-1, handler=0)
        facts = inspect_request(action, details)
        if facts.get("gone"):
            cancelled(task)
            return
        request["info"] = dict(action=action, facts=facts, message=(message or "")[:513], who=user.get_name() or str(user.get_uid()))
        if facts.get("pid"):
            try:
                request["fd"] = os.pidfd_open(facts["pid"])
                if identity(Path("/proc") / str(facts["pid"]))[1] != facts.pop("start"):
                    raise ProcessLookupError
                request["watch"] = GLib.io_add_watch(request["fd"], GLib.PRIORITY_DEFAULT, GLib.IO_IN, lambda *_: self.finish(request, "cancel"))
            except (OSError, ValueError, IndexError):
                if request["fd"] >= 0:
                    os.close(request["fd"])
                cancelled(task)
                return
        if cancel:
            request["handler"] = cancel.connect(lambda *_: GLib.idle_add(self.finish, request, "cancel"))
        self.queue.append(request)
        if len(self.queue) == 1:
            self.start()
        else:
            emit("queue", count=len(self.queue) - 1)

    def do_initiate_authentication_finish(self, result):
        return result.propagate_boolean()

    def start(self):
        if not self.queue:
            return
        req = self.queue[0]
        self.serial += 1
        self.waiting = False
        if not req["attempts"]:
            self.current = self.serial
            emit("begin", serial=self.current, count=len(self.queue) - 1, **req["info"])
        self.session = PolkitAgent.Session.new(req["user"], req["cookie"])
        self.session.connect("request", self.prompt)
        for event in ("show-info", "show-error"):
            self.session.connect(event, self.notice)
        self.session.connect("completed", self.completed)
        self.session.initiate()

    def prompt(self, session, text, echo):
        if session is self.session:
            self.serial += 1
            self.waiting = True
            emit("prompt", serial=self.serial, prompt=text[:256], echo=echo)

    def notice(self, session, text):
        if session is self.session:
            emit("notice", text=text[:256])

    def completed(self, session, ok):
        if session is not self.session:
            return
        self.session = None
        req = self.queue[0]
        req["attempts"] += 1
        if ok or req["attempts"] >= 3:
            self.finish(req, "success" if ok else "cancel")
        else:
            emit("wrong")
            self.start()

    def finish(self, req, result):
        if req not in self.queue:
            return False
        current = req is self.queue[0]
        self.queue.remove(req)
        if req["handler"]:
            req["task"].get_cancellable().disconnect(req["handler"])
        if req["watch"]:
            GLib.source_remove(req["watch"])
            os.close(req["fd"])
        if current:
            session, self.session = self.session, None
            self.waiting = False
            if session:
                session.cancel()
            emit(result)
        if result == "success":
            req["task"].return_boolean(True)
        else:
            cancelled(req["task"])
        if current:
            self.start()
        elif self.queue:
            emit("queue", count=len(self.queue) - 1)
        return False

    def answer(self, event):
        if not self.queue:
            return
        if event.get("cancel") == self.current:
            self.finish(self.queue[0], "cancel")
        elif self.waiting and event.get("serial") == self.serial and isinstance(event.get("reply"), str):
            self.waiting = False
            self.session.response(event["reply"])


def main():
    listener = Listener()
    loop = GLib.MainLoop()
    subject = Polkit.UnixSession.new(os.environ["XDG_SESSION_ID"]) if os.environ.get("XDG_SESSION_ID") else Polkit.UnixSession.new_for_process_sync(os.getpid(), None)
    handle = listener.register(PolkitAgent.RegisterFlags.NONE, subject, "/org/kuwai/AuthenticationAgent", None)
    if not handle:
        return 1

    def read(stream, result):
        line, _ = stream.read_line_finish(result)
        if not line:
            loop.quit()
            return
        listener.answer(json.loads(line))
        stream.read_line_async(GLib.PRIORITY_DEFAULT, None, read)

    from gi.repository import GioUnix
    pipe = Gio.DataInputStream.new(GioUnix.InputStream.new(0, False))
    pipe.read_line_async(GLib.PRIORITY_DEFAULT, None, read)
    emit("ready")
    loop.run()
    return 0


if __name__ == "__main__":
    sys.excepthook = lambda *_: os._exit(1)
    try:
        sys.exit(main())
    except Exception:
        sys.exit(1)
