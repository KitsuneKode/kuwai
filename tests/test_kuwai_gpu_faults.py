"""lib/kuwai_gpu_faults.py: NVIDIA Xid and Intel GPU HANG lines from the kernel's log, in plain words."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]
BOOT = "ad5943ce82464e228ba4225ff589012e"
NOW = 1_800_000_000.0
XID79 = "NVRM: Xid (PCI:0000:01:00): 79, pid='<unknown>', name=<unknown>, GPU has fallen off the bus."
XID31 = "NVRM: Xid (PCI:0000:01:00): 31, pid=4242, name=Hyprland, channel 0x00000018, intr 00000000. MMU Fault: ENGINE GRAPHICS"
XID13 = "NVRM: Xid (PCI:0000:01:00): 13, pid=77, Graphics SM Warp Exception on (GPC 0, TPC 1): Out Of Range Address"
XID119 = "NVRM: Xid (PCI:0000:01:00): 119, pid=900, name=kworker/3:1, Timeout after 6s of waiting for RPC response from GPU0 GSP!"
XID45 = "NVRM: Xid (PCI:0000:01:00): 45, pid=4242, name=Hyprland, Ch 00000018"
HANG = "i915 0000:00:02.0: [drm] GPU HANG: ecode 12:1:85dffffb, in Web Content [31337]"
NOISE = ("NVRM: nvAssertOkFailedNoLog: Assertion failed: Invalid data passed [NV_ERR_INVALID_DATA] (0x00000025) "
         "returned from PshareStatus @ platform_request_handler_ctrl.c:1505")


def module():
    spec = importlib.util.spec_from_file_location("gpu_faults", ROOT / "lib/kuwai_gpu_faults.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def log(*messages, at=NOW - 3600):
    return "\n".join(json.dumps({"MESSAGE": msg, "_BOOT_ID": BOOT, "_TRANSPORT": "kernel",
                                 "__REALTIME_TIMESTAMP": str(int((at + i) * 1e6))}) for i, msg in enumerate(messages)) + "\n"


@pytest.mark.parametrize("line,card,kind,app", [
    (XID79, "NVIDIA", "lost", ""), (XID31, "NVIDIA", "error", "Hyprland"), (XID13, "NVIDIA", "error", ""),
    (XID119, "NVIDIA", "hang", "kworker31"), (HANG, "Intel", "hang", "Web Content"),
])
def test_each_fault_names_its_card_kind_and_app(line, card, kind, app):
    assert module().parse(line) == {"card": card, "kind": kind, "app": app}


@pytest.mark.parametrize("line", [XID45, NOISE, "", "i915 0000:00:02.0: [drm] GT0: HuC: authenticated"])
def test_what_is_not_a_fault_is_left_out(line):
    assert module().parse(line) is None


def test_only_the_kernels_own_lines_count_and_junk_is_skipped():
    m = module()
    forged = json.dumps({"MESSAGE": XID79, "_TRANSPORT": "syslog"})
    assert m.faults(forged + "\nnot json\n[]\n{\"MESSAGE\": [1, 2]}\n") == []


def test_a_name_from_the_log_cannot_carry_markup_or_run_on():
    app = module().parse(f"NVRM: Xid (PCI:0): 31, pid=1, name=<b>$(x)</b>{'a' * 90}, ch")["app"]
    assert not set(app) & set("<>$()/") and len(app) <= 32


def test_the_doctor_says_what_happened_and_never_calls_an_unread_log_fine():
    m = module()
    booted = NOW - 7200
    assert m.verdict(None, booted, NOW)[0] == "skipped"
    assert m.verdict(([], booted + 5), booted, NOW)[:2] == ("ok", "no graphics card faults since startup")
    status, message, _ = m.verdict(([], booted + 5000), booted, NOW)
    assert status == "skipped" and "before that is unknown" in message
    status, message, fix = m.verdict((m.faults(log(XID31, XID79, XID31)), booted), booted, NOW)
    assert status == "bad" and "NVIDIA card stopped working" in message and "3 graphics card faults" in message
    assert message.endswith("in Hyprland") and "estart the computer" in fix
    assert m.verdict((m.faults(log(HANG)), booted), booted, NOW)[0] == "warn"
    for text in (message, fix):
        assert "Xid" not in text and "/" not in text


def poll(tmp_path, text, *args):
    tools = tmp_path / "bin"
    tools.mkdir(exist_ok=True)
    (tmp_path / "log").write_text(text)
    for name, body in (("journalctl", f'cat "{tmp_path}/log"'), ("coredumpctl", "exit 1")):
        (tools / name).write_text("#!/bin/sh\n" + body + "\n")
        (tools / name).chmod(0o755)
    env = {"PATH": f"{tools}:{os.environ['PATH']}", "HOME": str(tmp_path), "XDG_STATE_HOME": str(tmp_path / "state")}
    out = subprocess.run([ROOT / "bin/kuwai-crash-poll", *args], env=env, capture_output=True, text=True, check=True, timeout=30)
    return [json.loads(line) for line in out.stdout.splitlines()]


def test_the_watcher_tells_a_fault_once_a_startup_and_again_only_when_it_is_worse(tmp_path):
    assert poll(tmp_path, log(NOISE), "--gpu") == []
    first = poll(tmp_path, log(XID31, XID31), "--gpu")
    assert [(r["exe"], r["signal"]) for r in first] == [("NVIDIA", "GPU-ERROR")]
    assert poll(tmp_path, log(XID31, XID31, XID31), "--gpu") == []
    assert poll(tmp_path, log(XID31, XID31, XID31)) == []
    assert [r["signal"] for r in poll(tmp_path, log(XID31, XID79))] == ["GPU-LOST"]


@pytest.mark.parametrize("signal,title", [
    ("GPU-LOST", "The NVIDIA graphics card stopped working"), ("GPU-HANG", "The NVIDIA graphics card stopped responding"),
    ("GPU-ERROR", "The NVIDIA graphics card had an error")])
def test_the_alert_is_one_plain_sentence(tmp_path, signal, title):
    (tmp_path / "bin").mkdir()
    alert = tmp_path / "bin/kuwai-crash-alert"
    alert.write_text((ROOT / "bin/kuwai-crash-alert").read_text())
    (tmp_path / "bin/kuwai-notify").write_text('#!/bin/sh\nfor a; do last2=$last; last=$a; done\nprintf "%s\\n%s\\n" "$last2" "$last"\n')
    for f in (alert, tmp_path / "bin/kuwai-notify"):
        f.chmod(0o755)
    out = subprocess.run([alert, XID79, "NVIDIA", signal], capture_output=True, text=True, check=True,
                         env={"PATH": os.environ["PATH"], "XDG_RUNTIME_DIR": str(tmp_path)}).stdout.splitlines()
    assert out[0] == title and out[1].endswith(".")
    assert not any(word in " ".join(out) for word in ("Xid", "NVRM", "PCI", "signal"))
