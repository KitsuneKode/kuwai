"""Shared setup for the kuwai act tests: the fake desktop, the owner's example, schema validation."""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import kuwai_act as act  # noqa: E402
import kuwai_act_catalog as cat  # noqa: E402
import kuwai_desk as deskmod  # noqa: E402
from fakehypr import FakeHypr  # noqa: E402

CONTRACTS = ROOT / "contracts"
FIXTURES = CONTRACTS / "fixtures"
DUAL = [("eDP-1", 0, 360, 2560, 1440, 1.3333334), ("DP-3", 1920, 0, 2560, 1440, 1.0)]
TRIPLE = DUAL + [("HDMI-A-1", 4480, 0, 1920, 1080, 1.0)]

OWNER_EXAMPLE = {
    "v": 1,
    "principal": "owner-voice",
    "steps": [
        {"action": "workspace.go", "args": {"workspace": 1, "monitor": 1}},
        {"action": "app.open", "args": {"app": "google-chrome"}},
        {"action": "origin.return"},
    ],
}

ALLOWED_DISPATCH = [
    r'kuwai\.desktop\(\d+, "[A-Za-z0-9_.-]+"\)',
    r'kuwai\.show_ws\("[A-Za-z0-9_.-]+", -?\d+\)',
    r'hl\.dsp\.focus\(\{ (workspace|monitor|window) = [^;]+ \}\)',
    r'hl\.dsp\.window\.(move|fullscreen|float|center)\(\{ [^;]+ \}\)',
    r'hl\.dsp\.global\("kuwai:clipboard"\)',
]


def owner_desk(tmp_path, **kw):
    """The owner's layout: laptop on the left, an Acer on the right, working in a window on DP-3 ws 12."""
    hy = FakeHypr(monitors=kw.pop("monitors", DUAL), **kw)
    hy._show("eDP-1", 1, focus=False)
    hy.add_window("kitty", wid=1, title="~", focus=False)
    hy._show("DP-3", 12)
    here = hy.add_window("t3code", wid=12, title="T3 Code")
    hy.events.clear()
    ex = act.Executor(hy, act.Store(tmp_path / "state"))
    return hy, ex, here


def heard(result):
    """What the model is shown of an MCP answer: its text, read when it is JSON. Nothing else may carry words."""
    assert set(result) == {"content", "isError"}
    text = result["content"][0]["text"]
    return json.loads(text) if text.startswith("{") else text


def schemas():
    from jsonschema import Draft202012Validator
    from referencing import Registry, Resource
    docs = {}
    for name in ("session", "desk", "actions", "plan", "result"):
        docs[name] = json.loads((CONTRACTS / f"{name}.v1.schema.json").read_text())
    reg = Registry().with_resources([(d["$id"], Resource.from_contents(d)) for d in docs.values()])
    return {k: Draft202012Validator(v, registry=reg) for k, v in docs.items()}


def valid(kind, doc):
    errors = sorted(schemas()[kind].iter_errors(doc), key=lambda e: list(e.path))
    assert not errors, [f"{list(e.path)}: {e.message}" for e in errors[:5]]


def dispatches_allowed(hy):
    import re
    bad = [l for l in hy.log if not any(re.fullmatch(p, l) for p in ALLOWED_DISPATCH)]
    return not bad and not hy.rejected
