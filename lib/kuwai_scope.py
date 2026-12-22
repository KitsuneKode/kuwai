"""Close two ways out of a jail that its namespaces don't: abstract sockets and kernel keys.

An abstract Unix socket belongs to the network namespace, so a jail that shares the network can reach
the host's (a running kitty listens on one and opens windows on request). Landlock's scope flags (ABI 6,
Linux 6.12) refuse connections and signals to anything outside the caller's own domain. No filesystem
right is handled, so a browser's own sandbox can still mount.

Kernel keys are checked by number and uid, not by namespace: a jailed process with the owner's uid can
link the owner's user keyring by its number and read what is in it. A seccomp filter refuses the three
keyring calls, as container runtimes do.

Both hold for every child and can't be taken off.
"""
import ctypes
import os
import struct

SYS_CREATE_RULESET = 444
SYS_RESTRICT_SELF = 446
CREATE_RULESET_VERSION = 1
SCOPE_ABSTRACT_UNIX_SOCKET = 1
SCOPE_SIGNAL = 2
SCOPE_ABI = 6
PR_SET_SECCOMP = 22
SECCOMP_MODE_FILTER = 2
PR_SET_NO_NEW_PRIVS = 38
X32_BIT = 0x40000000
KEY_CALLS = {
    0xC000003E: (248, 249, 250),
    0x40000003: (286, 287, 288),
    0xC00000B7: (217, 218, 219),
}
LD_WORD, AND, JEQ, RET = 0x20, 0x54, 0x15, 0x06
ALLOW = 0x7FFF0000
REFUSE = 0x00050000 | 1


class _Prog(ctypes.Structure):
    _fields_ = [("len", ctypes.c_ushort), ("filter", ctypes.c_char_p)]


def _libc():
    return ctypes.CDLL(None, use_errno=True)


def abi():
    """The kernel's Landlock ABI, 0 when it has none."""
    got = _libc().syscall(SYS_CREATE_RULESET, None, ctypes.c_size_t(0), ctypes.c_uint32(CREATE_RULESET_VERSION))
    return max(0, got)


def supported():
    return abi() >= SCOPE_ABI


def _no_new_privs(libc):
    return libc.prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) == 0


def scope_sockets():
    """Scope abstract sockets and signals to this process and its children. False when the kernel can't."""
    if not supported():
        return False
    libc = _libc()
    attr = struct.pack("=QQQ", 0, 0, SCOPE_ABSTRACT_UNIX_SOCKET | SCOPE_SIGNAL)
    fd = libc.syscall(SYS_CREATE_RULESET, attr, ctypes.c_size_t(len(attr)), ctypes.c_uint32(0))
    if fd < 0:
        return False
    try:
        return _no_new_privs(libc) and libc.syscall(SYS_RESTRICT_SELF, ctypes.c_int(fd), ctypes.c_uint32(0)) == 0
    finally:
        os.close(fd)


def key_filter():
    """The seccomp program: per architecture, refuse add_key, request_key and keyctl; allow the rest."""
    ins = []
    for arch, calls in KEY_CALLS.items():
        ins += [(LD_WORD, 0, 0, 4), (JEQ, 0, 3 + 2 * len(calls), arch), (LD_WORD, 0, 0, 0), (AND, 0, 0, 0xFFFFFFFF ^ X32_BIT)]
        for nr in calls:
            ins += [(JEQ, 0, 1, nr), (RET, 0, 0, REFUSE)]
        ins.append((RET, 0, 0, ALLOW))
    ins.append((RET, 0, 0, ALLOW))
    return b"".join(struct.pack("=HBBI", *i) for i in ins)


def seal_keys():
    libc = _libc()
    code = key_filter()
    prog = _Prog(len(code) // 8, code)
    return _no_new_privs(libc) and libc.prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, ctypes.byref(prog), 0, 0) == 0


def confine():
    """Apply both; which of them held: {"sockets", "keys"}."""
    return {"sockets": scope_sockets(), "keys": seal_keys()}
