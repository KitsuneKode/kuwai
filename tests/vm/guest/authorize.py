"""Supply one password to a real sudo terminal and fail on a second prompt."""
import os
import pty
import select
import sys
import time
from pathlib import Path

if Path("/etc/hostname").read_text().strip() != "kuwai-vm" or os.getuid() != 1000:
    sys.exit("requires the lab user in the guest")

password = sys.stdin.buffer.readline()
pid, terminal = pty.fork()
if not pid:
    os.environ.update(KUWAI_USE_SUDO="1", SUDO_PROMPT="lab authorization required", LC_ALL="C")
    os.execl("/home/ada/.local/bin/kuwai", "kuwai", "system", "sync", "--json")
seen = b""
sent = False
end = time.monotonic() + 170
while time.monotonic() < end:
    if not select.select([terminal], [], [], 1)[0]:
        continue
    try:
        block = os.read(terminal, 8192)
    except OSError:
        break
    if not block:
        break
    seen += block
    if seen.count(b"lab authorization required") > 1:
        sys.exit("unexpected second prompt")
    if not sent and b"lab authorization required" in seen:
        sent = True
        os.write(terminal, password)
else:
    sys.exit("terminal timed out")
sys.stdout.buffer.write(seen.replace(password.strip(), b"[redacted]"))
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]) if sent else 1)
