import json
from pathlib import Path
import subprocess

import pytest


def arrange(tmp_path, clients, direction="r"):
    binary = tmp_path / "hyprctl"
    binary.write_text("""#!/bin/sh
case "$1" in
  activewindow) echo '{"address":"0xa","workspace":{"id":3}}' ;;
  clients) echo "$CLIENTS" ;;
  repl) echo __LUA__ ;;
  dispatch) echo "$2" >> "$TRACE" ;;
  *) exit 2 ;;
esac
""")
    binary.chmod(0o700)
    trace = tmp_path / "trace"
    trace.touch()
    env = {"PATH": f"{tmp_path}:/usr/bin:/bin", "TRACE": str(trace), "CLIENTS": json.dumps(clients)}
    cmd = Path(__file__).resolve().parents[1] / "bin/kuwai-tile-two"
    subprocess.run([cmd, direction], env=env, check=True)
    return trace.read_text().splitlines()


def win(addr, x, ws=3, **extra):
    return {"address": addr, "at": [x, 40], "workspace": {"id": ws}, **extra}


def test_only_one_column(tmp_path):
    assert arrange(tmp_path, [win("0xa", 10), win("0xb", 10), win("0xc", 300, ws=4),
                              win("0xd", -600, hidden=True), win("0xe", 600, floating=True)]) == []


def test_two_distinct_columns(tmp_path):
    assert arrange(tmp_path, [win("0xa", 10), win("0xb", 10), win("0xc", -1600)]) == ['hl.dsp.layout("fit all")']


@pytest.mark.parametrize(("direction", "neighbor"), [("l", "0xb"), ("r", "0xc")])
def test_pair_restores_original_focus(tmp_path, direction, neighbor):
    steps = arrange(tmp_path, [win("0xa", 10), win("0xb", -900), win("0xc", 770),
                               win("0xd", 400, pinned=True), win("0xe", 2000)], direction)
    assert [s for s in steps if "focus" in s] == [
        f'hl.dsp.focus({{window="address:{neighbor}"}})', 'hl.dsp.focus({window="address:0xa"})']
    assert steps.count('hl.dsp.layout("colresize 0.5")') == 2
    assert steps[-1] == 'hl.dsp.layout("fit_into_view")'
