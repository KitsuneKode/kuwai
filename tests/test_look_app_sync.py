"""Tests for unified app theme sync registry, contrast across bundled themes, and byte-identical undo."""
import importlib.machinery
import importlib.util
import json
import os
import stat
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT / "lib") not in sys.path:
    sys.path.insert(0, str(ROOT / "lib"))

from look.apps import (
    REGISTRY,
    REGISTRY_BY_ID,
    app_status,
    make_context,
    palette_in,
    set_app_enabled,
    sync_all_apps,
    undo_all_apps,
)
from look.roles import build_palette, contrast_ratio


def _load_kuwai_look():
    loader = importlib.machinery.SourceFileLoader("kuwai_look_mod_sync", str(ROOT / "bin" / "kuwai-look"))
    spec = importlib.util.spec_from_loader("kuwai_look_mod_sync", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def _make_fake_bin(bin_dir, name):
    bin_dir.mkdir(parents=True, exist_ok=True)
    p = bin_dir / name
    p.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    p.chmod(0o755)
    return p


APP_BIN_MAP = {
    "kitty": "kitty",
    "ghostty": "ghostty",
    "alacritty": "alacritty",
    "foot": "foot",
    "wezterm": "wezterm",
    "gtk": "gsettings",
    "qt": "qt6ct",
    "neovim": "nvim",
    "helix": "hx",
    "zed": "zed",
    "vscode": "code",
    "chromium": "chromium",
    "firefox": "firefox",
    "btop": "btop",
    "tmux": "tmux",
    "zellij": "zellij",
    "yazi": "yazi",
    "cava": "cava",
    "fzf": "fzf",
    "bat": "bat",
    "delta": "delta",
    "lazygit": "lazygit",
    "starship": "starship",
    "fish": "fish",
    "zsh": "zsh",
    "claude": "claude",
    "t3code": "t3",
    "obsidian": "obsidian",
    "vesktop": "vesktop",
    "spicetify": "spicetify",
    "luciole": "luciole",
}


def _seed_user_files(app_id, home, cfg):
    seeded = {}

    def put(path, data):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        seeded[path] = data

    if app_id == "kitty":
        put(cfg / "kitty" / "kitty.conf", b"font_size 13\nwindow_padding_width 8")
    elif app_id == "ghostty":
        put(cfg / "ghostty" / "config", b"font-size = 13\n")
    elif app_id == "alacritty":
        put(cfg / "alacritty" / "alacritty.toml", b"[window]\nopacity = 0.95\n")
    elif app_id == "foot":
        put(cfg / "foot" / "foot.ini", b"[main]\npad=8x8\n")
    elif app_id == "gtk":
        put(cfg / "gtk-3.0" / "gtk.css", b"window { border-radius: 6px; }\n")
        put(cfg / "gtk-4.0" / "gtk.css", b"headerbar { min-height: 32px; }")
    elif app_id == "neovim":
        put(cfg / "nvim" / "init.lua", b"vim.opt.number = true\n")
    elif app_id == "helix":
        put(cfg / "helix" / "config.toml", b'theme = "my_theme"\n')
    elif app_id == "zed":
        put(cfg / "zed" / "settings.json", b'{"tab_size": 2}\n')
    elif app_id == "vscode":
        put(cfg / "Code" / "User" / "settings.json", b'// user comment\n{"editor.tabSize": 2,}\n')
    elif app_id == "tmux":
        put(cfg / "tmux" / "tmux.conf", b"set -g mouse on\n")
    elif app_id == "zsh":
        put(home / ".zshrc", b"export EDITOR=nvim")
    elif app_id == "fish":
        put(cfg / "fish" / "config.fish", b"set -g fish_greeting\n")
    elif app_id == "obsidian":
        vault = home / "Vault"
        (vault / ".obsidian").mkdir(parents=True, exist_ok=True)
        put(cfg / "obsidian" / "obsidian.json", json.dumps({"vaults": {"v1": {"path": str(vault)}}}).encode("utf-8"))
    elif app_id == "vesktop":
        put(cfg / "vesktop" / "settings.json", b'{"tray": true}\n')
    elif app_id == "t3code":
        (home / ".t3" / "userdata").mkdir(parents=True, exist_ok=True)
    elif app_id == "claude":
        put(home / ".claude" / "settings.json", b'{"model": "opus"}\n')
    return seeded


@pytest.mark.parametrize("theme_dir", sorted(p for p in (ROOT / "themes").iterdir() if p.is_dir()), ids=lambda p: p.name)
def test_all_bundled_themes_meet_contrast_in_dark_and_light_for_all_16_ansi(theme_dir):
    mod = _load_kuwai_look()
    raw, _ = mod.theme_raw_from_dir(str(theme_dir))
    assert raw is not None
    meta = mod.theme_meta(str(theme_dir))
    if meta.get("mode"):
        raw = dict(raw, mode=meta["mode"])
    for mode in ("theme", "dark", "light"):
        pal = build_palette(
            raw,
            source={"kind": "theme", "name": theme_dir.name, "wallpaper": "", "mode": mode},
            generation="test-1",
            mode=mode,
        )
        r = pal["role"]
        assert contrast_ratio(r["fg"], r["bg"]) >= 7.0, (theme_dir.name, mode, "fg/bg")
        assert contrast_ratio(r["fg"], r["surface"]) >= 7.0, (theme_dir.name, mode, "fg/surface")
        assert contrast_ratio(r["fgDim"], r["bg"]) >= 4.5, (theme_dir.name, mode, "fgDim/bg")
        assert contrast_ratio(r["fgDim"], r["surface"]) >= 4.5, (theme_dir.name, mode, "fgDim/surface")
        assert contrast_ratio(r["accent"], r["bg"]) >= 4.5, (theme_dir.name, mode, "accent/bg")
        assert contrast_ratio(r["accent"], r["surface"]) >= 4.5, (theme_dir.name, mode, "accent/surface")
        assert contrast_ratio(r["onAccent"], r["accent"]) >= 4.5, (theme_dir.name, mode, "onAccent/accent")
        assert len(pal["ansi"]) == 16
        for idx, color in enumerate(pal["ansi"]):
            assert contrast_ratio(color, r["bg"]) >= 4.5, (theme_dir.name, mode, f"ansi[{idx}]/bg", color, r["bg"])
            assert contrast_ratio(color, r["surface"]) >= 4.5, (theme_dir.name, mode, f"ansi[{idx}]/surface", color, r["surface"])


def test_uninstalled_apps_are_skipped_completely(tmp_path):
    empty_bin = tmp_path / "empty-bin"
    empty_bin.mkdir()
    ctx = make_context(
        home=tmp_path / "home",
        config_home=tmp_path / "cfg",
        state_home=tmp_path / "state",
        data_home=tmp_path / "data",
        runtime_dir=tmp_path / "run",
        env={"HOME": str(tmp_path / "home"), "PATH": str(empty_bin)},
    )
    pal = build_palette({"bg": "#111114", "fg": "#f4f4f6", "accent": "#66c7ff"}, {"kind": "theme", "name": "kuwai-night"}, "g1", "dark")
    status = app_status(ctx)
    assert status["apps"] == []
    res = sync_all_apps(ctx, pal, apply_live=False)
    assert res["applied"] == []
    assert not (tmp_path / "cfg").exists()


@pytest.mark.parametrize("spec", REGISTRY, ids=lambda s: s.id)
def test_each_app_apply_change_turn_off_and_undo_leaves_user_files_byte_identical(tmp_path, spec):
    home = tmp_path / "home"
    cfg = tmp_path / "cfg"
    st = tmp_path / "state"
    dat = tmp_path / "data"
    rt = tmp_path / "run"
    bin_dir = tmp_path / "bin"
    for d in (home, cfg, st, dat, rt, bin_dir):
        d.mkdir(parents=True, exist_ok=True)
    _make_fake_bin(bin_dir, APP_BIN_MAP[spec.id])
    seeded = _seed_user_files(spec.id, home, cfg)

    ctx = make_context(
        home=home,
        config_home=cfg,
        state_home=st,
        data_home=dat,
        runtime_dir=rt,
        env={"HOME": str(home), "PATH": str(bin_dir)},
    )
    pal_dark = build_palette(
        {"bg": "#111114", "fg": "#f4f4f6", "accent": "#66c7ff"},
        {"kind": "theme", "name": "kuwai-night"},
        "g1",
        "dark",
    )
    pal_light = build_palette(
        {"bg": "#14201a", "fg": "#eef7f1", "accent": "#34d399"},
        {"kind": "theme", "name": "matcha"},
        "g2",
        "light",
    )

    st_before = app_status(ctx)
    assert any(a["id"] == spec.id and a["enabled"] for a in st_before["apps"])

    r1 = sync_all_apps(ctx, pal_dark, appearance="dark", apply_live=False)
    rec1 = json.loads(ctx.receipts_path.read_text(encoding="utf-8"))["apps"][spec.id]
    for owned in rec1.get("owned", []):
        assert Path(owned).is_file(), f"{spec.id} missing owned file {owned}"

    r2 = sync_all_apps(ctx, pal_light, appearance="light", apply_live=False)
    assert r2["skipped"] == ""
    rec2 = json.loads(ctx.receipts_path.read_text(encoding="utf-8"))["apps"][spec.id]
    for inc in rec2.get("includes", []):
        if inc.get("added"):
            text = Path(inc["path"]).read_text(encoding="utf-8")
            assert text.count(inc["line"]) == 1, f"{spec.id} duplicated include line"

    r_noop = sync_all_apps(ctx, pal_light, appearance="light", apply_live=False)
    assert r_noop["skipped"] == "unchanged" and r_noop["applied"] == []

    off_res = set_app_enabled(ctx, spec.id, False, palette=pal_light, appearance="light", apply_live=False)
    assert off_res["ok"] and off_res["enabled"] is False
    for owned in rec2.get("owned", []):
        assert not Path(owned).exists(), f"{spec.id} left owned file after turn off: {owned}"
    for path, orig_bytes in seeded.items():
        assert path.read_bytes() == orig_bytes, f"{spec.id} mutated user file after turn off: {path}"

    on_res = set_app_enabled(ctx, spec.id, True, palette=pal_dark, appearance="dark", apply_live=False)
    assert on_res["ok"] and on_res["enabled"] is True
    rec3 = json.loads(ctx.receipts_path.read_text(encoding="utf-8"))["apps"][spec.id]
    for owned in rec3.get("owned", []):
        assert Path(owned).is_file()

    undo_res = undo_all_apps(ctx, apply_live=False)
    assert spec.id in undo_res["undone"]
    for owned in rec3.get("owned", []):
        assert not Path(owned).exists(), f"{spec.id} left owned file after undo: {owned}"
    for path, orig_bytes in seeded.items():
        assert path.read_bytes() == orig_bytes, f"{spec.id} mutated user file after undo: {path}"


def _kitty_context(tmp_path):
    home, cfg, bin_dir = tmp_path / "home", tmp_path / "cfg", tmp_path / "bin"
    for d in (home, cfg / "kitty", bin_dir, tmp_path / "state", tmp_path / "data", tmp_path / "run"):
        d.mkdir(parents=True, exist_ok=True)
    _make_fake_bin(bin_dir, "kitty")
    return cfg, make_context(
        home=home, config_home=cfg, state_home=tmp_path / "state", data_home=tmp_path / "data",
        runtime_dir=tmp_path / "run", env={"HOME": str(home), "PATH": str(bin_dir)},
    )


KITTY_PALETTES = [
    build_palette({"bg": bg, "fg": "#f4f4f6", "accent": "#66c7ff"}, {"kind": "theme", "name": "t"}, "g", "dark")
    for bg in ("#111114", "#14201a")
]


@pytest.mark.parametrize("theme_dir", sorted(p for p in (ROOT / "themes").iterdir() if p.is_dir()), ids=lambda p: p.name)
def test_one_switch_turns_the_apps_light_and_back(tmp_path, theme_dir):
    mod = _load_kuwai_look()
    raw, _ = mod.theme_raw_from_dir(str(theme_dir))
    dark = build_palette(raw, {"kind": "theme", "name": theme_dir.name}, "g", "dark")
    light = palette_in(dark, "light")
    assert light["mode"] == light["appearance"] == "light"
    ground, ink = light["role"]["bg"], light["role"]["fg"]
    assert contrast_ratio(ground, "#000000") > contrast_ratio(ground, "#ffffff")
    assert contrast_ratio(ink, ground) >= 7
    assert min(contrast_ratio(c, ground) for i, c in enumerate(light["ansi"]) if i not in (0, 7, 8, 15)) >= 4.5
    assert palette_in(dark, "dark")["role"] == dark["role"]

    cfg, ctx = _kitty_context(tmp_path)
    sync_all_apps(ctx, dark, appearance="dark", apply_live=False)
    was = (ctx.apps_dir / "kitty.conf").read_text()
    sync_all_apps(ctx, dark, appearance="light", apply_live=False)
    assert f"background {ground}" in (ctx.apps_dir / "kitty.conf").read_text()
    sync_all_apps(ctx, dark, appearance="dark", apply_live=False)
    assert (ctx.apps_dir / "kitty.conf").read_text() == was


def test_the_line_added_to_a_users_file_is_told_once(tmp_path):
    cfg, ctx = _kitty_context(tmp_path)
    (cfg / "kitty" / "kitty.conf").write_text("font_size 13\n")
    first = sync_all_apps(ctx, KITTY_PALETTES[0], appearance="dark", apply_live=False)
    assert [(a["app"], a["name"], a["path"]) for a in first["announced"]] == [
        ("kitty", "Kitty", str(cfg / "kitty" / "kitty.conf"))]
    second = sync_all_apps(ctx, KITTY_PALETTES[1], appearance="dark", apply_live=False)
    assert second["applied"] == ["kitty"] and second["announced"] == []


def test_a_settings_file_that_is_a_link_is_left_alone_and_said_so(tmp_path):
    cfg, ctx = _kitty_context(tmp_path)
    dotfile = tmp_path / "home" / "dotfiles-kitty.conf"
    dotfile.write_text("font_size 13\n")
    (cfg / "kitty" / "kitty.conf").symlink_to(dotfile)
    res = sync_all_apps(ctx, KITTY_PALETTES[0], appearance="dark", apply_live=False)
    assert res["announced"] == [] and dotfile.read_text() == "font_size 13\n"
    row = next(a for a in app_status(ctx)["apps"] if a["id"] == "kitty")
    assert row["leftAlone"] == [str(cfg / "kitty" / "kitty.conf")] and row["includes"] == []


@pytest.mark.parametrize("names, title, listed", [
    (["kitty"], "kitty now follows your theme", "settings of kitty."),
    (["kitty", "tmux"], "2 apps now follow your theme", "settings of kitty and tmux."),
    (["a", "b", "c", "d", "e"], "5 apps now follow your theme", "settings of a, b, c and 2 more."),
])
def test_the_first_sync_says_which_apps_got_a_line(names, title, listed):
    got_title, body = _load_kuwai_look().first_sync_text([{"name": n} for n in names])
    assert got_title == title and listed in body


def test_alacritty_with_existing_general_section_inserts_single_reversible_line(tmp_path):
    home, cfg, st, dat, rt, bin_dir = (tmp_path / x for x in ("home", "cfg", "state", "data", "run", "bin"))
    for d in (home, cfg, st, dat, rt, bin_dir):
        d.mkdir(parents=True, exist_ok=True)
    _make_fake_bin(bin_dir, "alacritty")
    user_conf = cfg / "alacritty" / "alacritty.toml"
    user_conf.parent.mkdir(parents=True)
    orig = b"[general]\nlive_config_reload = true\n"
    user_conf.write_bytes(orig)

    ctx = make_context(home=home, config_home=cfg, state_home=st, data_home=dat, runtime_dir=rt, env={"HOME": str(home), "PATH": str(bin_dir)})
    pal = build_palette({"bg": "#111114", "fg": "#f4f4f6", "accent": "#66c7ff"}, {"kind": "theme", "name": "kuwai-night"}, "g1", "dark")
    sync_all_apps(ctx, pal, apply_live=False)
    text = user_conf.read_text(encoding="utf-8")
    assert text.startswith("[general]\nimport = [")
    assert "live_config_reload = true" in text
    undo_all_apps(ctx, apply_live=False)
    assert user_conf.read_bytes() == orig


def test_kuwai_look_cli_status_app_toggle_noop_and_speed(tmp_path):
    home, cfg, st, dat, rt, bin_dir = (tmp_path / x for x in ("home", "cfg", "state", "data", "run", "bin"))
    for d in (home, cfg, st, dat, rt, bin_dir):
        d.mkdir(parents=True, exist_ok=True)
    for b in ("kitty", "ghostty", "btop", "nvim", "qt6ct"):
        _make_fake_bin(bin_dir, b)
    kitty_conf = cfg / "kitty" / "kitty.conf"
    kitty_conf.parent.mkdir(parents=True)
    orig_kitty = b"font_size 12\n"
    kitty_conf.write_bytes(orig_kitty)

    env = {
        "PATH": f"{bin_dir}:{os.environ.get('PATH', '/usr/bin:/bin')}",
        "HOME": str(home),
        "XDG_CONFIG_HOME": str(cfg),
        "XDG_STATE_HOME": str(st),
        "XDG_CACHE_HOME": str(tmp_path / "cache"),
        "XDG_DATA_HOME": str(dat),
        "XDG_RUNTIME_DIR": str(rt),
    }

    def run_cli(*args):
        return subprocess.run(
            [sys.executable, str(ROOT / "bin" / "kuwai-look"), *args],
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )

    r1 = run_cli("theme", "kuwai-night", "--no-apply")
    assert r1.returncode == 0, r1.stderr

    t0 = time.perf_counter()
    r2 = run_cli("theme", "aurora", "--no-apply")
    elapsed_ms = (time.perf_counter() - t0) * 1000
    assert r2.returncode == 0, r2.stderr
    assert elapsed_ms < 1000, f"theme switch unexpectedly slow: {elapsed_ms:.1f}ms"

    r_same = run_cli("theme", "aurora", "--no-apply")
    assert r_same.returncode == 0
    assert json.loads(r_same.stdout).get("unchanged") is True

    st_json = json.loads(run_cli("status", "--json").stdout)
    ids = {a["id"] for a in st_json["apps"]}
    assert {"kitty", "ghostty", "btop", "neovim", "qt"}.issubset(ids)
    assert "Reopen" in st_json["restartNotice"]

    st_human = run_cli("status", "--human").stdout
    assert "Apps that follow:" in st_human
    assert "Kitty" in st_human
    assert "Reopen" in st_human

    r_off = run_cli("app", "kitty", "off", "--no-apply")
    assert r_off.returncode == 0
    assert kitty_conf.read_bytes() == orig_kitty

    r_undo = run_cli("undo-apps", "--no-apply")
    assert r_undo.returncode == 0
    assert kitty_conf.read_bytes() == orig_kitty


def test_one_app_that_cannot_be_written_never_stops_the_others(tmp_path):
    home, cfg, bin_dir = tmp_path / "home", tmp_path / "cfg", tmp_path / "bin"
    for d in (home, cfg, bin_dir):
        d.mkdir()
    for app in ("vscode", "kitty", "zed"):
        _make_fake_bin(bin_dir, APP_BIN_MAP[app])
    locked = home / ".vscode"
    locked.mkdir(mode=0o500)
    ctx = make_context(home=home, config_home=cfg, state_home=tmp_path / "state", data_home=tmp_path / "data",
                       runtime_dir=tmp_path / "run", env={"HOME": str(home), "PATH": str(bin_dir)})
    pal = build_palette({"bg": "#111114", "fg": "#f4f4f6", "accent": "#66c7ff"}, {"kind": "theme", "name": "kuwai-night"}, "g1", "dark")
    res = sync_all_apps(ctx, pal, apply_live=False)
    assert res["ok"] and [f["app"] for f in res["failed"]] == ["vscode"]
    assert {"kitty", "zed"} <= set(res["applied"]) and "vscode" not in res["applied"]
    locked.chmod(0o700)
    again = sync_all_apps(ctx, pal, apply_live=False)
    assert again["skipped"] == "" and again["failed"] == [] and again["applied"] == ["vscode"]
    assert undo_all_apps(ctx, apply_live=False)["failed"] == []


def test_a_migration_never_themes_apps(tmp_path):
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "KUWAI_MIGRATION": "0005-look-from-hyde"}
    done = subprocess.run([sys.executable, "-B", str(ROOT / "bin/kuwai-look"), "init", "--no-apply"], env=env, text=True, capture_output=True)
    assert done.returncode == 0, done.stderr
    assert (tmp_path / ".local/state/kuwai/look/current/palette.json").is_file()
    assert not (tmp_path / ".config").exists() and not (tmp_path / ".local/state/kuwai/look/app-receipts.json").exists()
