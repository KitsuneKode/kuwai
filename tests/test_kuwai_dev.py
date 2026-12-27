import json
from pathlib import Path
import runpy
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]


@pytest.fixture
def dev():
    return runpy.run_path(str(ROOT / "bin/kuwai-dev"))


def test_worktree_index_and_launch_arguments(tmp_path, dev):
    d = tmp_path / "repo with $shell text"
    d.mkdir()
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1"}
    subprocess.run(["git", "init", "-q", "-b", "main", d], env=env, check=True)
    data = subprocess.run([ROOT / "bin/kuwai", "dev", "list", "--json"], cwd=d,
                          env=env, check=True, capture_output=True)
    assert json.loads(data.stdout)[0]["path"] == str(d)
    sample = (b"worktree /fake/bare\0bare\0\0worktree " + bytes(d)
              + b"\0HEAD 1234567890abcdef\0branch refs/heads/team/api\0locked reason\0\0"
                b"worktree /missing/source\0HEAD abcdef123456\0detached\0prunable stale\0\0")
    g = dev["worktrees"].__globals__
    g["read"] = lambda *args: sample
    rows = dev["worktrees"](".")
    assert len(rows) == 2
    assert dev["select"](rows, "team/api", ".") == rows[0]
    with pytest.raises(ValueError, match="no longer"):
        dev["select"](rows, "abcdef1234", ".")
    with pytest.raises(ValueError, match="unique"):
        dev["select"]([rows[0], dict(rows[0], path="/elsewhere/" + d.name)], d.name, ".")


def test_existing_terminal_can_only_focus_a_matching_valid_address(dev, tmp_path, monkeypatch):
    g = dev["terminal"].__globals__
    path = str(tmp_path / "work $()")
    window = {"initialClass": dev["app_id"](path), "address": "0xbeef", "mapped": True}
    g["hypr"] = lambda *args: [window]
    label, cmd = dev["terminal"](path)
    assert label == "Focus terminal"
    assert cmd == ["hyprctl", "dispatch", "hl.dsp.focus({window = 'address:0xbeef'})"]
    window["address"] = "0xbeef');bad()"
    with pytest.raises(ValueError):
        dev["terminal"](path)
    g["hypr"] = lambda *args: None
    with pytest.raises(ValueError):
        dev["terminal"](path)
    window["address"] = "0xbeef"
    g["hypr"] = lambda *args: [window]
    monkeypatch.setenv("KUWAI_TERMINAL", "kitty")
    monkeypatch.setattr(g["shutil"], "which", lambda p: p)
    _, cmd = dev["terminal"](path + "-other")
    assert cmd[-2:] == ["--directory", path + "-other"]
    assert cmd[-3] != window["initialClass"]


def test_keyboard_picker_uses_original_path_and_cancels_safely(dev, monkeypatch):
    g = dev["pick"].__globals__
    rows = [{"path": "/work/folder\nsecond", "available": True, "branch": "dev", "head": "01234"}]
    monkeypatch.setenv("FZF_DEFAULT_OPTS", "--preview=unwanted")
    monkeypatch.setattr(g["shutil"], "which", lambda p: p)

    def fake(cmd, **kw):
        assert "FZF_DEFAULT_OPTS" not in kw["env"]
        assert kw["input"].splitlines() == ["0\tdev  /work/folder?second"]
        return subprocess.CompletedProcess(cmd, 0, kw["input"])
    monkeypatch.setattr(subprocess, "run", fake)
    assert dev["pick"](rows) == rows[0]
    monkeypatch.setattr(subprocess, "run", lambda *a, **k: subprocess.CompletedProcess([], 130, ""))
    assert dev["pick"](rows) is None


def test_scrolling_presets_are_local_only(dev):
    g = dev["fit"].__globals__
    ws = {"id": 8, "tiledLayout": "scrolling"}
    win = {"mapped": True, "workspace": {"id": 8}}
    g["hypr"] = lambda which, _: ws if which == "activeworkspace" else win
    assert dev["fit"]("wide")[-1] == 'dispatch hl.dsp.layout("colresize 0.666667") ; dispatch hl.dsp.layout("fit_into_view")'
    for mode in ("all", "visible", "grow", "focus"):
        assert "fit " in dev["fit"](mode)[-1]
    for flag in ("fullscreen", "floating"):
        win[flag] = True
        with pytest.raises(ValueError):
            dev["fit"]("half")
        win.pop(flag)
    ws["id"] = 9
    with pytest.raises(ValueError):
        dev["fit"]("half")
    ws["tiledLayout"] = "dwindle"
    with pytest.raises(ValueError):
        dev["fit"]("all")


def test_status_separates_cpu_stalls_memory_and_stops(dev):
    g = dev["status"].__globals__
    samples = iter([(100, 40), (180, 60)])
    g["cpu_sample"] = lambda: next(samples)
    def read(*cmd):
        if cmd[0] == "systemctl":
            return b"LoadState=loaded\nMemoryCurrent=100\nMemorySwapCurrent=200\nTasksCurrent=15\n"
        if cmd[0] == "journalctl":
            return b"Marked /app/t3code-codex-demo.scope for killing due to memory pressure\n"
        return b'{"id":4,"tiledLayout":"scrolling","lastwindowtitle":"private"}'
    g["read"] = read
    report = dev["status"]()
    assert report["cpuPercent"] == 75
    assert report["agents"] == {"memoryBytes":100, "swapBytes":200, "tasks":15, "pressureStopsRecorded":1}
    assert "private" not in json.dumps(report)
    assert dev["clean"]("repo\x1bname") == "repo?name"


def test_launcher_finds_project_groups_and_live_folders_without_following_links(tmp_path, dev):
    root = tmp_path / "Projects"
    inside = root / "tools" / "App with spaces"
    outside = tmp_path / "Other"
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1"}
    for folder in (inside, outside, tmp_path / "Skip"):
        folder.mkdir(parents=True)
        subprocess.run(["git", "init", "-q", "-b", "main", folder], env=env, check=True)
    (root / "alias").symlink_to(tmp_path / "Skip")
    result = subprocess.run([ROOT / "bin/kuwai-dev", "launcher"], env=env, text=True,
                            input=json.dumps([str(outside / "lib"), str(inside), str(inside), None]),
                            capture_output=True, check=True)
    rows = json.loads(result.stdout)
    assert sorted(r["project"] for r in rows) == ["App with spaces", "Other"]
    assert all(r["branch"] == "main" and r["appId"] == dev["app_id"](r["path"]) for r in rows)


def project_world(tmp_path):
    root = tmp_path / "app $(touch owned) $HOME; ' <b>"
    root.mkdir()
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1"}
    subprocess.run(["git", "init", "-q", "-b", "topic/$(evil)", root], env=env, check=True)
    return root, env


def test_review_is_bounded_and_never_interprets_project_data(tmp_path, dev, monkeypatch):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    monkeypatch.setenv("KUWAI_EDITOR", "vi")
    root, env = project_world(tmp_path)
    monkeypatch.setenv("HOME", env["HOME"])
    (root / "package.json").write_text('{"packageManager":"bun@1.3.0","scripts":{"install":"touch owned"}}')
    (root / "mise.toml").write_text('[tools]\nnode="22"\n[hooks]\nenter="touch owned"\n')
    (root / ".tool-versions").write_text('python 3.12.1\nbad $(evil)\n')
    (root / "Cargo.toml").write_text('[package]\nname = "<img>"\n')
    (root / "uv.lock").touch()
    review = dev["review"](str(root))
    summary = " ".join(review["tools"])
    for word in ("Bun 1.3.0", "mise", "Node 22", "Python 3.12.1", "Cargo", "uv"):
        assert word in summary
    assert all(word not in summary for word in ("owned", "evil", "<img>"))
    assert not (root / "owned").exists()
    (root / "package.json").write_text('{"packageManager":"$(touch owned)"}')
    assert "owned" not in str(dev["review"](str(root)))
    (root / "mise.toml").unlink()
    (root / "mise.toml").symlink_to(tmp_path / "private")
    with pytest.raises(ValueError):
        dev["review"](str(root))
    (root / "mise.toml").unlink()
    (root / "package.json").write_bytes(b"x" * 1048577)
    with pytest.raises(ValueError):
        dev["review"](str(root))
    (root / "package.json").unlink()
    import os
    os.mkfifo(root / "package.json")
    with pytest.raises(ValueError):
        dev["review"](str(root))


def test_project_rechecks_the_review_and_passes_no_project_text_to_kitty_session(tmp_path, dev, monkeypatch):
    root, env = project_world(tmp_path)
    helpers = tmp_path / "bin"
    helpers.mkdir()
    env["PATH"] = str(helpers) + ":/usr/bin:/bin"
    env["EDITOR"] = "nvim"
    for name in ("kitty", "nvim", "codex", "hyprctl"):
        fake = helpers / name
        fake.write_text("#!/bin/sh\n" + {
            "kitty": 'pwd > "$HOME/location"\ncat > "$HOME/session"\n',
            "hyprctl": 'case "$2" in clients) echo "[]";; *) echo ok; echo moved >> "$HOME/moved";; esac\n'
        }.get(name, "exit 1\n"))
        fake.chmod(0o755)
    cmd = [ROOT / "bin/kuwai-dev", "-C", root]
    def run(*args):
        return subprocess.run([*cmd, *args], env=env, text=True, capture_output=True, timeout=5)
    package = root / "package.json"
    package.write_text("{}")
    review = json.loads(run("review").stdout)
    assert "codex" in review["agents"] and not (tmp_path / "moved").exists()
    def start(agent="codex"):
        return run("start", "--approved", review["digest"], "--agent", agent)
    assert run("start").returncode != 0 and start("codex;false").returncode != 0
    package.write_text('{"scripts":{"dev":"touch owned"}}')
    assert start().returncode != 0
    review = json.loads(run("review").stdout)
    (root / ".envrc").write_text("touch owned")
    assert start().returncode != 0
    assert not (tmp_path / "moved").exists()
    review = json.loads(run("review").stdout)
    result = start()
    assert result.returncode == 0, result.stderr
    assert (tmp_path / "location").read_text().strip() == str(root)
    session = (tmp_path / "session").read_text()
    assert session.count("launch ") == 3 and "nvim" in session and "codex" in session
    assert "owned" not in session and "evil" not in session and not (root / "owned").exists()
    assert (tmp_path / "moved").read_text().splitlines() == ["moved"]


def test_project_changed_during_workspace_switch_never_starts(tmp_path, dev, monkeypatch):
    root, _ = project_world(tmp_path)
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    monkeypatch.setenv("KUWAI_EDITOR", "nvim")
    monkeypatch.setattr(dev["shutil"], "which", lambda name: "/usr/bin/" + name)
    plan = dev["review"](str(root))
    def switch(*args):
        (root / ".nvim.lua").write_text("untrusted()")
        return b"ok"
    with pytest.raises(ValueError, match="changed"):
        dev["kuwai_project"].start(str(root), "test", dev["review"], plan["digest"], "", lambda *_: [], switch)


@pytest.fixture
def checkout(tmp_path, dev, monkeypatch):
    root, env = project_world(tmp_path)
    helpers = tmp_path / "bin"
    helpers.mkdir()
    for name in ("git", "codex", "nvim"):
        (helpers / name).symlink_to("/usr/bin/git" if name == "git" else "/usr/bin/true")
    (helpers / "kitty").write_text("#!/bin/sh\n/usr/bin/cat >/dev/null\n")
    (helpers / "kitty").chmod(0o755)
    monkeypatch.setenv("PATH", str(helpers))
    monkeypatch.setenv("HOME", env["HOME"])
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    for name in ("VISUAL", "EDITOR", "KUWAI_EDITOR"):
        monkeypatch.delenv(name, raising=False)
    return root, dev["kuwai_project"]


def test_project_remembers_only_the_checkout_and_setup(checkout, dev, tmp_path):
    root, project = checkout
    def review():
        return dev["review"](str(root))
    def git(*args):
        subprocess.run(["git", "-C", root, "-c", "user.name=test", "-c", "user.email=test@example.org",
                        "-c", "commit.gpgsign=false", *args], check=True, capture_output=True)
    mise = root / "mise.toml"
    mise.write_text('[tools]\nnode="20"')
    first = review()
    assert not first["remembered"]
    project.start(str(root), "sample", dev["review"], first["digest"], "codex", lambda *_: [], lambda *_: b"ok")
    project.start(str(root), "sample", dev["review"], first["digest"], "codex", lambda *_: [], lambda *_: b"ok", True)
    git("add", "mise.toml")
    git("commit", "-m", "initial")
    git("switch", "-c", "fix")
    assert review()["branch"] == "fix" and review()["remembered"] and review()["agent"] == "codex"
    assert review()["digest"] == first["digest"]
    git("worktree", "add", "--detach", tmp_path / "other")
    assert not dev["review"](str(tmp_path / "other"))["remembered"]
    mise.write_text('[tools]\nnode="22"')
    with pytest.raises(ValueError):
        project.start(str(root), "sample", dev["review"], review()["digest"], "codex", lambda *_: [], lambda *_: b"ok", True)
    assert not review()["remembered"] and "mise settings changed" in review()["changes"]
    mise.unlink()
    (root / ".envrc").touch()
    assert set(review()["changes"]) == {"mise settings removed", "direnv settings added"}
    root.rename(tmp_path / "old")
    root.mkdir()
    git("init")
    mise.write_text('[tools]\nnode="20"')
    assert not review()["remembered"]


def test_project_state_is_private_bounded_and_fails_closed(checkout, dev, tmp_path, monkeypatch):
    root, project = checkout
    def review():
        return dev["review"](str(root))
    def start():
        project.start(str(root), "sample", dev["review"], review()["digest"], "", lambda *_: [], lambda *_: b"ok")
    start()
    store = tmp_path / "state/kuwai/projects.json"
    assert store.stat().st_mode & 0o777 == 0o600
    assert review()["remembered"] and review()["agent"] == ""
    original = store.read_bytes()
    store.write_bytes(b"{")
    assert not review()["remembered"]
    store.write_bytes(original.replace(b'"agent": ""', b'"agent": "codex"'))
    assert not review()["remembered"]
    store.write_bytes(original)
    store.chmod(0o644)
    assert not review()["remembered"]
    store.chmod(0o600)
    copy = tmp_path / "copy"
    copy.hardlink_to(store)
    assert not review()["remembered"]
    store.unlink()
    store.symlink_to(copy)
    assert not review()["remembered"]
    store.unlink()
    start()
    project.forget(str(root))
    assert not review()["remembered"]
    monkeypatch.setattr(project, "MAX_PROJECTS", 2)
    for i in range(3):
        start()
        (tmp_path / str(i)).mkdir()
        root = tmp_path / str(i)
        subprocess.run(["git", "init", "-q", root], check=True)
    assert len(json.loads(store.read_bytes())) == 2


@pytest.mark.parametrize("editor,label,args", [
    ("code", "VS Code", ["--new-window"]), ("cursor", "Cursor", ["--new-window"]),
    ("codium", "VSCodium", ["--new-window"]), ("zed", "Zed", ["--new"]),
    ("zeditor", "Zed", ["--new"]), ("nvim", "Neovim", None), ("vim", "Vim", None),
    ("vi", "Vi", None), ("hx", "Helix", None), ("helix", "Helix", None),
    ("nano", "Nano", None), ("", "", None),
])
def test_project_editor_forms(checkout, dev, monkeypatch, tmp_path, editor, label, args):
    root, project = checkout
    helpers = tmp_path / "bin"
    if editor != "nvim":
        (helpers / "nvim").unlink()
    if editor and editor != "nvim":
        (helpers / editor).symlink_to("/usr/bin/true")
    monkeypatch.setenv("VISUAL", editor)
    (helpers / "kitty").write_text('#!/bin/sh\n/usr/bin/cat > "$HOME/session"\n')
    plan = dev["review"](str(root))
    assert plan["editor"] == label and plan["ready"]
    calls, actions = [], []
    popen = subprocess.Popen
    def launch(cmd, **kw):
        if cmd[0] == editor:
            calls.append(cmd)
        return popen(cmd, **kw)
    monkeypatch.setattr(subprocess, "Popen", launch)
    def hypr(what, kind):
        if what == "activeworkspace":
            return {"id": 4}
        return [dict(address="0xface", mapped=True, initialClass="dev.zed.Zed" if label == "Zed" else editor,
                     workspace={"id": 4})] if calls else []
    def dispatch(*cmd):
        actions.append(cmd[-1])
        return b"ok"
    notice = project.start(str(root), "sample", dev["review"], plan["digest"], "", hypr, dispatch)
    assert notice == (None if editor else "No supported editor was found.")
    session = (tmp_path / "session").read_text()
    assert "launch --cwd=." in session and str(root) not in session
    if args:
        assert calls == [[editor, *args, str(root)]] and "new_tab Editor" not in session
        assert any("0xface" in a and "+sample" in a for a in actions)
    elif editor:
        assert "new_tab Editor" in session and "/usr/bin/env " + editor in session
    else:
        assert session.strip() == "launch --cwd=."


def test_project_editor_precedence_and_untrusted_values(checkout, tmp_path, monkeypatch):
    root, project = checkout
    for name in ("vim", "code", "cursor", "zeditor"):
        (tmp_path / "bin" / name).symlink_to("/usr/bin/true")
    monkeypatch.setattr(project, "default_handler", lambda mime: "dev.zed.Zed.desktop" if mime == "text/plain" else "")
    monkeypatch.setenv("KUWAI_EDITOR", "cursor")
    monkeypatch.setenv("VISUAL", "code")
    monkeypatch.setenv("EDITOR", "vim")
    assert project.inspect(str(root))["editor"] == "Cursor"
    monkeypatch.delenv("KUWAI_EDITOR")
    assert project.inspect(str(root))["editor"] == "VS Code"
    monkeypatch.setenv("VISUAL", "code --install-extension bad")
    assert project.inspect(str(root))["editor"] == "Vim"
    for value in ("code; touch owned", "vim -c !bad", "sh", "$(touch owned)", "/tmp/code", "vim\nlaunch evil"):
        monkeypatch.setenv("EDITOR", value)
        assert project.inspect(str(root))["editor"] == "Zed"
    monkeypatch.setattr(project, "default_handler", lambda mime: "sh.desktop")
    assert project.inspect(str(root))["editor"] == "Neovim"
    assert not (root / "owned").exists()


@pytest.mark.parametrize("client", [dict(initialClass="sample"), dict(initialClass="Code", tags=["sample"])])
def test_return_to_either_project_window(checkout, dev, client):
    root, project = checkout
    actions = []
    def dispatch(*cmd):
        actions.append(cmd[-1])
        return b"ok"
    client = dict(client, address="0xface", mapped=True)
    project.start(str(root), "sample", dev["review"], dev["review"](str(root))["digest"], "",
                  lambda *_: [client], dispatch)
    assert len(actions) == 1 and "address:0xface" in actions[0]


def test_forgetting_during_workspace_switch_cancels_automatic_open(checkout, dev):
    root, project = checkout
    digest = dev["review"](str(root))["digest"]
    project.start(str(root), "sample", dev["review"], digest, "", lambda *_: [], lambda *_: b"ok")
    def forget(*cmd):
        project.forget(str(root))
        return b"ok"
    with pytest.raises(ValueError, match="changed"):
        project.start(str(root), "sample", dev["review"], digest, "", lambda *_: [], forget, remembered=True)
    assert not dev["review"](str(root))["remembered"]


def test_final_file_check_follows_desktop_lookup(checkout, dev, monkeypatch):
    root, project = checkout
    plan = dev["review"](str(root))
    def lookup(mime):
        (root / ".envrc").touch()
        return ""
    def switch(*args):
        monkeypatch.setattr(project, "default_handler", lookup)
        return b"ok"
    with pytest.raises(ValueError, match="changed"):
        project.start(str(root), "sample", dev["review"], plan["digest"], "", lambda *_: [], switch)


def test_unsafe_state_folder_cannot_save_a_grant(checkout, dev, tmp_path):
    root, project = checkout
    (tmp_path / "state").mkdir()
    (tmp_path / "state/kuwai").symlink_to(tmp_path)
    plan = dev["review"](str(root))
    notice = project.start(str(root), "sample", dev["review"], plan["digest"], "", lambda *_: [], lambda *_: b"ok")
    assert "Couldn’t save" in notice and not (tmp_path / "projects.json").exists()
    assert not dev["review"](str(root))["remembered"]
