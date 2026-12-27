"""Pause immediately after a named publication in a throwaway guest."""
import os
import signal
import sys


def arm():
    if os.getuid() or not os.path.isfile("/run/proof-step"):
        return
    with open("/etc/hostname") as f:
        if f.read().strip() != "kuwai-vm":
            return
    with open("/run/proof-step") as f:
        wanted = f.read().strip()

    def hit(step):
        if step == wanted:
            with open("/run/proof-hit", "x") as f:
                f.write(step)
            os.kill(os.getpid(), signal.SIGSTOP)

    rename = os.rename
    replace = os.replace

    def record(fn):
        def run(src, dest, *args, **kw):
            result = fn(src, dest, *args, **kw)
            hit(os.fsdecode(dest))
            return result
        return run

    def swapped(frame, event, result):
        if event == "return" and frame.f_code.co_name == "swap" and "dest" in frame.f_locals:
            hit(os.fsdecode(frame.f_locals["dest"]))

    os.symlink = record(os.symlink)
    os.rename = record(rename)
    os.replace = record(replace)
    if sys.argv[0] == "-c" and (wanted.startswith("/var/lib/kuwai-greeter/") or wanted.endswith("kuwai-update-root")):
        sys.setprofile(swapped)


arm()
