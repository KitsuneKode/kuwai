from pathlib import Path
import shutil
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.mark.skipif(not shutil.which("bwrap") or not shutil.which("lua"), reason="needs bubblewrap and Lua")
def test_private_full_tmpfs_keeps_settings_state_and_session():
    script = """
set -eu
mkdir -p /small/kuwai
cd /src
bin/kuwai-settings set clock24 true >/dev/null
cp /small/kuwai/settings.json /tmp/before
printf 'sharing=1\n' >/small/kuwai/state
printf 'previous\n' >/small/kuwai/session
if dd if=/dev/zero of=/small/fill bs=4096 count=64 2>/tmp/why; then exit 1; fi
grep -q 'No space left' /tmp/why
if bin/kuwai-settings set clock24 false >/dev/null 2>/tmp/failure; then exit 1; fi
grep -qi 'No space left' /tmp/failure
cmp /small/kuwai/settings.json /tmp/before
lua - <<'LUA'
package.path = 'hypr/?.lua;' .. package.path
hl = setmetatable({ get_windows = function() return {{ class='demo', pid=11, workspace={id=1} }} end },
    { __index = function() return function() end end })
kuwai = {}
local K = require('kuwai.core')
K.feature = function() return false end
local read = K.read
K.read = function(p) if p == '/proc/11/cmdline' then return 'demo' end return read(p) end
K.set_state('sharing', 0)
assert(read('/small/kuwai/state') == 'sharing=1\\n')
assert(#K.errors > 0)
local R = require('kuwai.resilience')
local saved = R.save()
assert(read('/small/kuwai/session') == 'previous\\n', 'session was truncated')
assert(saved == 0)
LUA
"""
    result = subprocess.run([
        "bwrap", "--unshare-all", "--die-with-parent", "--ro-bind", "/usr", "/usr",
        "--symlink", "usr/bin", "/bin", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
        "--dev", "/dev", "--proc", "/proc", "--ro-bind", ROOT, "/src", "--tmpfs", "/tmp",
        "--size", "65536", "--tmpfs", "/small", "/bin/sh", "-c", script,
    ], env={"PATH": "/usr/bin", "LANG": "C", "HOME": "/tmp", "XDG_CONFIG_HOME": "/small", "XDG_STATE_HOME": "/small"},
        timeout=15, text=True, capture_output=True)
    if result.stderr.startswith("bwrap:") and "namespace" in result.stderr:
        pytest.skip("unprivileged user namespaces are disabled")
    assert result.returncode == 0, result.stderr
