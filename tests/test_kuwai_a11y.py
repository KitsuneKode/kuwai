"""Unit tests for bin/kuwai-a11y scanner, binder exemptions, and ratchet behavior."""
import importlib.machinery
import importlib.util
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def load_linter():
    path = str(REPO / "bin" / "kuwai-a11y")
    loader = importlib.machinery.SourceFileLoader("kuwai_a11y", path)
    spec = importlib.util.spec_from_loader("kuwai_a11y", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def test_scanner_detects_unnamed_interactive_and_adhoc_keys():
    m = load_linter()
    src = """import QtQuick
Item {
    Rectangle {
        id: namedBtn
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: "Save"
        MouseArea { anchors.fill: parent; onClicked: save() }
    }
    Rectangle {
        id: unnamedClick
        MouseArea { anchors.fill: parent; onClicked: nope() }
    }
    Rectangle {
        id: unnamedTab
        activeFocusOnTab: true
    }
    Rectangle {
        id: ignoredTab
        activeFocusOnTab: true
        Accessible.ignored: true
    }
    Rectangle {
        id: hoverOnly
        MouseArea { anchors.fill: parent; hoverEnabled: true }
    }
    Keys.onPressed: e => { e.accepted = true; }
    Keys.onEscapePressed: close()
}
"""
    hits = m.scan_source("shell/modules/demo/Demo.qml", src)
    unnamed = [h for h in hits if h["kind"] == "unnamed_interactive"]
    adhoc = [h for h in hits if h["kind"] == "adhoc_keys"]
    assert len(unnamed) == 2
    assert [h["detail"] for h in unnamed] == ["MouseArea on Rectangle", "Rectangle activeFocusOnTab"]
    assert [h["detail"] for h in adhoc] == ["Keys.onPressed", "Keys.onEscapePressed"]


def test_binder_files_are_exempt_from_adhoc_keys():
    m = load_linter()
    src = "import QtQuick\nItem { Keys.onPressed: e => {} }\n"
    assert m.scan_source("shell/components/ListKeys.qml", src) == []
    assert m.scan_source("shell/components/PanelKeys.qml", src) == []
    assert m.scan_source("shell/components/Dismissable.qml", src) == []
    assert len(m.scan_source("shell/modules/island/Other.qml", src)) == 1


def test_focus_scope_with_named_child_is_not_flagged():
    m = load_linter()
    src = """import QtQuick
FocusScope {
    activeFocusOnTab: true
    TextInput {
        Accessible.role: Accessible.EditableText
        Accessible.name: "Search"
    }
}
"""
    assert m.scan_source("shell/components/ui/DemoField.qml", src) == []


def test_ratchet_blocks_regressions_and_update_never_raises_baseline(tmp_path, monkeypatch):
    m = load_linter()
    base_file = tmp_path / "a11y-baseline.json"
    monkeypatch.setattr(m, "BASE", str(base_file))
    m.save_baseline({"shell/a.qml": {"unnamed_interactive": 1, "adhoc_keys": 2}})
    base = m.load_baseline()
    assert base == {"shell/a.qml": {"unnamed_interactive": 1, "adhoc_keys": 2}}

    regs, imps, totals = m.compare(
        {
            "shell/a.qml": {"unnamed_interactive": 1, "adhoc_keys": 3},
            "shell/new.qml": {"unnamed_interactive": 1, "adhoc_keys": 0},
        },
        base,
    )
    assert ("shell/a.qml", "adhoc_keys", 2, 3) in regs
    assert ("shell/new.qml", "unnamed_interactive", 0, 1) in regs
    assert totals == {"unnamed_interactive": 2, "adhoc_keys": 3}

    now_lower = {"shell/a.qml": {"unnamed_interactive": 0, "adhoc_keys": 1}, "shell/new.qml": {"unnamed_interactive": 1, "adhoc_keys": 0}}
    new_base = {
        rel: {k: min(int(counts.get(k, 0)), int(base.get(rel, {}).get(k, 0))) for k in m.KINDS}
        for rel, counts in now_lower.items()
    }
    saved = m.save_baseline(new_base)
    assert saved["files"] == {"shell/a.qml": {"adhoc_keys": 1}}
    assert saved["totals"] == {"unnamed_interactive": 0, "adhoc_keys": 1}


def test_kuwai_a11y_cli_check_passes_on_repo():
    res = subprocess.run([str(REPO / "bin" / "kuwai-a11y"), "--check"], capture_output=True, text=True)
    assert res.returncode == 0, res.stdout + res.stderr
    assert "a11y:" in res.stdout


def test_a11y_output_can_be_closed_early():
    with subprocess.Popen([str(REPO / "bin/kuwai-a11y"), "--json"], stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
        proc.stdout.close()
        assert b"BrokenPipeError" not in proc.stderr.read()
        assert proc.wait(timeout=10) == 0
