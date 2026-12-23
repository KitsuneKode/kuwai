"""A terminal is read only when no program in it can be waiting for a secret. Real ttys, none of the owner's."""
import os
from pathlib import Path
import pty
import sys
import termios

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
import kuwai_kuu_term as term  # noqa: E402


@pytest.fixture
def tty():
    outer, inner = pty.openpty()
    yield inner, os.fstat(inner).st_rdev
    os.close(outer)
    os.close(inner)


def echo(fd, on):
    mode = termios.tcgetattr(fd)
    mode[3] = mode[3] | termios.ECHO if on else mode[3] & ~termios.ECHO
    termios.tcsetattr(fd, termios.TCSANOW, mode)


def rows(tty, *front, app="kitty"):
    return {10: (app, 1, 10, 0, -1), 11: ("zsh", 10, 11, tty, 12), **{12 + i: (n, 11, 12, tty, 12) for i, n in enumerate(front)}}


def test_a_prompt_without_echo_is_never_read(tty):
    fd, dev = tty
    assert term.readable(10, rows(dev, "npm"))
    echo(fd, False)
    assert not term.readable(10, rows(dev, "npm"))
    echo(fd, True)
    assert term.readable(10, rows(dev, "npm"))


@pytest.mark.parametrize("name", ["sudo", "ssh", "gpg", "tmux: client", "passwd"])
def test_a_program_that_reads_secrets_blocks_the_window(tty, name):
    assert not term.readable(10, rows(tty[1], name))


def test_what_cannot_be_checked_is_not_read(tty):
    assert not term.readable(10, rows(tty[1], app="firefox"))
    assert not term.readable(10, {10: ("kitty", 1, 10, 0, -1)})
    assert not term.readable(99, rows(tty[1]))
