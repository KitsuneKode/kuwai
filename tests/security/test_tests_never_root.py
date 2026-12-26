from pathlib import Path


def test_no_test_can_ask_the_owner_for_a_password():
    status = Path("/proc/self/status").read_text()
    assert "NoNewPrivs:\t1\n" in status, "sudo and pkexec would reach the owner's real password check"
