import configparser
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT / "lib") not in sys.path:
    sys.path.insert(0, str(ROOT / "lib"))

from look.fonts import (
    FONTCONFIG_FILENAME,
    apply_app_fonts,
    ensure_geist_user_fonts,
    fc_match_family,
    fc_match_info,
    installed_font_families,
    normalize_rendering_mode,
    qt_font_string,
    render_fontconfig_xml,
    render_kitty_fonts,
    resolve_desktop_fonts,
    restore_app_fonts,
    status_app_fonts,
    strip_stale_xft_dpi,
    sync_desktop_fonts,
    upsert_gtk_ini,
)
import pytest


@pytest.fixture(autouse=True)
def _never_the_real_xresources():
    real = Path(os.path.expanduser("~")) / ".Xresources"
    def snap():
        try:
            st = real.lstat()
            return (st.st_mtime_ns, st.st_size, real.read_bytes() if real.is_file() else b"")
        except OSError:
            return None
    before = snap()
    yield
    assert snap() == before, "a fonts test changed the real ~/.Xresources"


def _make_fake_gsettings(bin_dir, store_path, log_path):
    script = bin_dir / "gsettings"
    script.write_text(
        f"""#!/usr/bin/env python3
import json, sys
from pathlib import Path

store = Path({str(store_path)!r})
log = Path({str(log_path)!r})
data = json.loads(store.read_text()) if store.is_file() else {{}}
args = sys.argv[1:]
with log.open("a") as fp:
    fp.write(json.dumps(args) + "\\n")
if len(args) >= 3 and args[0] == "get":
    key = args[2]
    if key in data:
        print(f"'{{data[key]}}'")
        sys.exit(0)
    sys.exit(1)
if len(args) >= 4 and args[0] == "set":
    data[args[2]] = args[3]
    store.write_text(json.dumps(data))
    sys.exit(0)
if len(args) >= 3 and args[0] == "reset":
    data.pop(args[2], None)
    store.write_text(json.dumps(data))
    sys.exit(0)
sys.exit(2)
""",
        encoding="utf-8",
    )
    script.chmod(0o755)
    return script


def _base_env(tmp_path, fake_bin=None):
    path_parts = [str(fake_bin)] if fake_bin else []
    path_parts.append(os.environ.get("PATH", "/usr/bin:/bin"))
    return {
        "PATH": ":".join(path_parts),
        "HOME": str(tmp_path / "home"),
        "XDG_CONFIG_HOME": str(tmp_path / "config"),
        "XDG_STATE_HOME": str(tmp_path / "state"),
        "XDG_CACHE_HOME": str(tmp_path / "cache"),
        "XDG_DATA_HOME": str(tmp_path / "data"),
        "XDG_RUNTIME_DIR": str(tmp_path / "run"),
        "KUWAI_HYDE": "0",
    }


def test_resolve_prefers_sf_pro_or_inter_and_respects_coding_mono():
    installed = {"SF Pro Text", "SF Pro Rounded", "SF Mono", "Inter", "MonoLisa", "Dank Mono", "Maple Mono", "Geist"}
    auto = resolve_desktop_fonts({"fontProfile": "sf-rounded", "monoFont": "auto"}, installed)
    assert auto["uiFamily"] == "SF Pro Text"
    assert auto["uiSpec"] == "SF Pro Text 10"
    assert auto["docSpec"] == "SF Pro Text 10"
    assert auto["monoFamily"] == "SF Mono"
    assert auto["monoSpec"] == "SF Mono 10"

    inter_only = resolve_desktop_fonts({"fontProfile": "auto", "monoFont": "auto"}, {"Inter", "JetBrains Mono", "Geist"})
    assert inter_only["uiFamily"] == "Inter"
    assert inter_only["monoFamily"] == "JetBrains Mono"

    ml = resolve_desktop_fonts({"fontProfile": "sf-rounded", "monoFont": "monolisa"}, installed)
    assert ml["monoFamily"] == "MonoLisa"

    no_scale = resolve_desktop_fonts({"fontProfile": "geist", "monoFont": "dank-mono", "textScale": 1.2}, installed)
    assert no_scale["uiSpec"] == "Geist 10"
    assert no_scale["monoSpec"] == "Dank Mono 10"

    scaled = resolve_desktop_fonts(
        {"fontProfile": "geist", "monoFont": "dank-mono", "textScale": 1.2, "appsScaleFonts": True},
        installed,
    )
    assert scaled["uiFamily"] == "Geist"
    assert scaled["uiSpec"] == "Geist 12"
    assert scaled["monoFamily"] == "Dank Mono"


def test_missing_font_falls_back_down_chain_and_never_writes_uninstalled():
    installed = {"Inter", "JetBrains Mono"}
    res = resolve_desktop_fonts({"fontProfile": "sf-rounded", "monoFont": "monolisa"}, installed)
    assert res["uiFamily"] == "Inter"
    assert res["monoFamily"] == "JetBrains Mono"

    empty = resolve_desktop_fonts({"fontProfile": "sf", "monoFont": "sf-mono"}, set())
    assert empty["uiFamily"] == ""
    assert empty["monoFamily"] == ""


def test_upsert_gtk_ini_uses_real_ini_parser_when_group_follows_settings(tmp_path):
    ini = tmp_path / "gtk-3.0" / "settings.ini"
    ini.parent.mkdir(parents=True)
    ini.write_text(
        "[Settings]\n"
        "gtk-application-prefer-dark-theme=1\n"
        "gtk-cursor-theme-name=Bibata\n"
        "\n"
        "[OtherSection]\n"
        "custom-key=keep-me\n",
        encoding="utf-8",
    )
    assert upsert_gtk_ini(ini, "SF Pro Text 12") is True
    assert upsert_gtk_ini(ini, "SF Pro Text 12") is False

    parser = configparser.ConfigParser(interpolation=None)
    parser.optionxform = str
    parser.read(ini, encoding="utf-8")
    assert parser.get("Settings", "gtk-font-name") == "SF Pro Text 12"
    assert parser.get("Settings", "gtk-application-prefer-dark-theme") == "1"
    assert parser.get("Settings", "gtk-cursor-theme-name") == "Bibata"
    assert parser.get("OtherSection", "custom-key") == "keep-me"
    assert not parser.has_option("OtherSection", "gtk-font-name")


def test_apply_idempotency_layers_and_restore_originals(tmp_path):
    fake_bin = tmp_path / "fakebin"
    fake_bin.mkdir()
    store = tmp_path / "gsettings.json"
    log = tmp_path / "gsettings.log"
    store.write_text(json.dumps({
        "font-name": "Cantarell 11",
        "document-font-name": "Cantarell 10",
        "monospace-font-name": "CaskaydiaCove Nerd Font Mono 9",
    }))
    _make_fake_gsettings(fake_bin, store, log)

    env = _base_env(tmp_path, fake_bin=fake_bin)
    env["KUWAI_FAKE_GSETTINGS"] = "1"
    env["QT_QPA_PLATFORMTHEME"] = "qt6ct"
    cfg = Path(env["XDG_CONFIG_HOME"])
    state = Path(env["XDG_STATE_HOME"])
    data = Path(env["XDG_DATA_HOME"])
    home = Path(env["HOME"])
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({
        "fontProfile": "sf-rounded",
        "monoFont": "jetbrains",
        "appsUseKuwaiFonts": True,
    }))

    other_fc = cfg / "fontconfig" / "conf.d" / "99-default-fonts.conf"
    other_fc.parent.mkdir(parents=True)
    other_fc.write_text("<fontconfig><match><edit name=\"rgba\"><const>none</const></edit></match></fontconfig>\n")

    gtk3 = cfg / "gtk-3.0" / "settings.ini"
    gtk3.parent.mkdir(parents=True)
    gtk3.write_text("[Settings]\ngtk-font-name=Cantarell 11\n\n[Extra]\nflag=yes\n")

    qt6 = cfg / "qt6ct" / "qt6ct.conf"
    qt6.parent.mkdir(parents=True)
    qt6.write_text("[Appearance]\nstyle=kvantum\n\n[Fonts]\nfixed=\"Caskaydia,9,-1,5,400,0,0,0,0,0,0,0,0,0,0,1\"\n")

    qt5 = cfg / "qt5ct" / "qt5ct.conf"
    qt5.parent.mkdir(parents=True)
    qt5.write_text("[Fonts]\nfixed=\"Caskaydia,9,-1,5,400,0,0,0,0,0,0,0,0,0,0,1\"\n")

    installed = {"SF Pro Text", "JetBrains Mono", "Inter"}
    first = apply_app_fonts(cfg, state, data_home=data, home=home, apply_live=True, installed=installed, env=env)
    assert first["ok"] is True
    assert first["changed"] is True

    fc_file = cfg / "fontconfig" / "conf.d" / FONTCONFIG_FILENAME
    fc_xml = fc_file.read_text()
    assert "<family>SF Pro Text</family>" in fc_xml
    assert "<family>JetBrains Mono</family>" in fc_xml
    assert "<family>Noto Color Emoji</family>" in fc_xml
    assert 'name="rgba"' not in fc_xml
    assert other_fc.read_text().startswith("<fontconfig>")

    gs = json.loads(store.read_text())
    assert gs == {
        "font-name": "SF Pro Text 10",
        "document-font-name": "SF Pro Text 10",
        "monospace-font-name": "JetBrains Mono 10",
    }

    p_qt6 = configparser.ConfigParser(interpolation=None)
    p_qt6.optionxform = str
    p_qt6.read(qt6)
    assert p_qt6.get("Appearance", "style") == "kvantum"
    assert p_qt6.get("Fonts", "general") == f'"{qt_font_string("SF Pro Text", 10)}"'
    assert p_qt6.get("Fonts", "fixed") == f'"{qt_font_string("JetBrains Mono", 10)}"'

    log.write_text("")
    second = apply_app_fonts(cfg, state, data_home=data, home=home, apply_live=True, installed=installed, env=env)
    assert second["ok"] is True
    assert second["changed"] is False
    assert second["written"] == []
    assert second["gsettings"] == []
    set_calls = [json.loads(l) for l in log.read_text().splitlines() if json.loads(l)[0] == "set"]
    assert set_calls == []

    if_changed = apply_app_fonts(
        cfg, state, data_home=data, home=home, apply_live=True, if_changed=True, installed=installed, env=env
    )
    assert if_changed["skipped"] == "unchanged"

    (cfg / "kuwai" / "settings.json").write_text(json.dumps({
        "fontProfile": "sf-rounded",
        "monoFont": "jetbrains",
        "appsUseKuwaiFonts": False,
    }))
    restored = apply_app_fonts(cfg, state, data_home=data, home=home, apply_live=True, installed=installed, env=env)
    assert restored["restored"] is True
    assert not fc_file.exists()
    assert other_fc.is_file()
    assert "gtk-font-name=Cantarell 11" in gtk3.read_text()
    assert "flag=yes" in gtk3.read_text()
    assert "general=" not in qt6.read_text()
    assert "Caskaydia" in qt6.read_text()
    assert json.loads(store.read_text()) == {
        "font-name": "Cantarell 11",
        "document-font-name": "Cantarell 10",
        "monospace-font-name": "CaskaydiaCove Nerd Font Mono 9",
    }

    after_off = apply_app_fonts(cfg, state, data_home=data, home=home, apply_live=True, installed=installed, env=env)
    assert after_off["skipped"] == "disabled"
    assert after_off["changed"] is False


def test_hyde_managed_skips_completely(tmp_path):
    env = _base_env(tmp_path)
    env.pop("KUWAI_HYDE", None)
    home = Path(env["HOME"])
    hyde_ctl = home / ".local" / "lib" / "hyde" / "globalcontrol.sh"
    hyde_ctl.parent.mkdir(parents=True)
    hyde_ctl.write_text("#!/bin/sh\n")
    cfg = Path(env["XDG_CONFIG_HOME"])
    state = Path(env["XDG_STATE_HOME"])
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({"fontProfile": "inter", "appsUseKuwaiFonts": True}))

    res = apply_app_fonts(cfg, state, home=home, apply_live=False, installed={"Inter"}, env=env)
    assert res["skipped"] == "hyde"
    assert res["changed"] is False
    assert not (cfg / "fontconfig" / "conf.d" / FONTCONFIG_FILENAME).exists()
    assert not (cfg / "gtk-3.0" / "settings.ini").exists()


def test_fontconfig_wins_fc_match_under_temp_xdg_config_home(tmp_path):
    if not shutil.which("fc-match") or not shutil.which("fc-list"):
        return
    env = _base_env(tmp_path)
    families = installed_font_families(env=env)
    ui = next((f for f in ("SF Pro Text", "Inter", "DejaVu Sans", "Liberation Sans", "Noto Sans") if f in families), "")
    mono = next((f for f in ("SF Mono", "JetBrains Mono", "DejaVu Sans Mono", "Liberation Mono", "Noto Sans Mono") if f in families), "")
    if not ui or not mono:
        return

    cfg = Path(env["XDG_CONFIG_HOME"])
    state = Path(env["XDG_STATE_HOME"])
    conf_dir = cfg / "fontconfig" / "conf.d"
    conf_dir.mkdir(parents=True)
    (conf_dir / "99-default-fonts.conf").write_text(
        '<?xml version="1.0"?><fontconfig><match><edit name="rgba"><const>none</const></edit></match></fontconfig>\n'
    )
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({"fontProfile": "auto", "monoFont": "auto", "appsUseKuwaiFonts": True}))

    from look.fonts import render_fontconfig_xml
    (conf_dir / FONTCONFIG_FILENAME).write_text(render_fontconfig_xml(ui, mono), encoding="utf-8")

    assert fc_match_family("sans-serif", env=env) == ui
    assert fc_match_family("system-ui", env=env) == ui
    assert fc_match_family("monospace", env=env) == mono
    st = status_app_fonts(cfg, state, home=Path(env["HOME"]), installed=families, env=env)
    assert any("99-default-fonts.conf" in note for note in st["fontconfigNotes"])


def test_geist_user_fonts_install_and_cli(tmp_path):
    env = _base_env(tmp_path)
    data = Path(env["XDG_DATA_HOME"])
    copied = ensure_geist_user_fonts(data, run_fc_cache=False, env=env)
    assert len(copied) == 6
    assert (data / "fonts" / "kuwai" / "Geist-Regular.ttf").is_file()
    assert ensure_geist_user_fonts(data, run_fc_cache=False, env=env) == []

    cfg = Path(env["XDG_CONFIG_HOME"])
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({"fontProfile": "auto", "appsUseKuwaiFonts": False}))
    cli_status = subprocess.run(
        [sys.executable, str(ROOT / "bin/kuwai-fonts"), "status"],
        env=env, capture_output=True, text=True, timeout=30,
    )
    assert cli_status.returncode == 0, cli_status.stderr
    assert json.loads(cli_status.stdout)["ok"] is True

    cli_apply = subprocess.run(
        [sys.executable, str(ROOT / "bin/kuwai-fonts"), "apply", "--no-apply"],
        env=env, capture_output=True, text=True, timeout=30,
    )
    assert cli_apply.returncode == 0, cli_apply.stderr
    assert json.loads(cli_apply.stdout)["skipped"] == "disabled"


def test_sync_desktop_fonts_backwards_compat_and_kuwai_look_cli(tmp_path):
    cfg = tmp_path / "config"
    state = tmp_path / "state"
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({"fontProfile": "sf-rounded", "monoFont": "maple"}))
    installed = {"SF Pro Text", "Maple Mono", "Geist Mono"}

    dry = sync_desktop_fonts(cfg, state, apply_live=False, dry_run=True, installed=installed, env={"KUWAI_HYDE": "0"})
    assert dry["dryRun"] is True
    assert not (cfg / "gtk-3.0" / "settings.ini").exists()

    res = sync_desktop_fonts(cfg, state, apply_live=False, dry_run=False, installed=installed, env={"KUWAI_HYDE": "0"})
    assert res["ok"] is True
    assert "gtk-font-name=SF Pro Text 10" in (cfg / "gtk-3.0" / "settings.ini").read_text()
    assert "gtk-font-name=SF Pro Text 10" in (cfg / "gtk-4.0" / "settings.ini").read_text()
    kitty = (state / "kuwai" / "look" / "fonts-kitty.conf").read_text()
    assert kitty == render_kitty_fonts("Maple Mono")

    env = _base_env(tmp_path)
    cli = subprocess.run(
        [sys.executable, str(ROOT / "bin/kuwai-look"), "sync-fonts", "--no-apply"],
        env=env, capture_output=True, text=True, timeout=30,
    )
    assert cli.returncode == 0, cli.stderr
    assert json.loads(cli.stdout)["ok"] is True


def test_restore_keeps_receipt_when_no_apply_or_gsettings_fails(tmp_path):
    fake_bin = tmp_path / "fakebin"
    fake_bin.mkdir()
    store = tmp_path / "gsettings.json"
    log = tmp_path / "gsettings.log"
    store.write_text(json.dumps({
        "font-name": "Cantarell 11",
        "document-font-name": "Cantarell 10",
        "monospace-font-name": "Monospace 10",
    }))
    _make_fake_gsettings(fake_bin, store, log)
    env = _base_env(tmp_path, fake_bin=fake_bin)
    env["KUWAI_FAKE_GSETTINGS"] = "1"
    cfg = Path(env["XDG_CONFIG_HOME"])
    state = Path(env["XDG_STATE_HOME"])
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({"fontProfile": "inter", "appsUseKuwaiFonts": True}))

    applied = apply_app_fonts(cfg, state, apply_live=True, installed={"Inter", "JetBrains Mono"}, env=env)
    assert applied["ok"] is True
    assert applied["liveComplete"] is True

    no_live = restore_app_fonts(cfg, state, apply_live=False, env=env)
    assert no_live["receiptKept"] is True
    assert (state / "kuwai" / "look" / "fonts-receipt.json").is_file()

    env_no_bus = dict(env)
    env_no_bus.pop("KUWAI_FAKE_GSETTINGS", None)
    failed = restore_app_fonts(cfg, state, apply_live=True, env=env_no_bus)
    assert failed["receiptKept"] is True
    assert failed["ok"] is False
    assert (state / "kuwai" / "look" / "fonts-receipt.json").is_file()

    done = restore_app_fonts(cfg, state, apply_live=True, env=env)
    assert done["ok"] is True
    assert done["receiptKept"] is False
    assert not (state / "kuwai" / "look" / "fonts-receipt.json").exists()


def test_failed_live_apply_does_not_mark_unchanged_and_hyde_restores_existing(tmp_path):
    fake_bin = tmp_path / "fakebin"
    fake_bin.mkdir()
    store = tmp_path / "gsettings.json"
    log = tmp_path / "gsettings.log"
    store.write_text(json.dumps({"font-name": "Cantarell 11"}))
    _make_fake_gsettings(fake_bin, store, log)

    env_no_bus = _base_env(tmp_path, fake_bin=fake_bin)
    cfg = Path(env_no_bus["XDG_CONFIG_HOME"])
    state = Path(env_no_bus["XDG_STATE_HOME"])
    home = Path(env_no_bus["HOME"])
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({"fontProfile": "inter", "appsUseKuwaiFonts": True}))

    first = apply_app_fonts(cfg, state, home=home, apply_live=True, installed={"Inter", "JetBrains Mono"}, env=env_no_bus)
    assert first["liveComplete"] is False

    env_with_bus = dict(env_no_bus)
    env_with_bus["KUWAI_FAKE_GSETTINGS"] = "1"
    retry = apply_app_fonts(
        cfg, state, home=home, apply_live=True, if_changed=True, installed={"Inter", "JetBrains Mono"}, env=env_with_bus
    )
    assert retry.get("skipped") != "unchanged"
    assert retry["liveComplete"] is True
    assert json.loads(store.read_text())["font-name"] == "Inter 10"

    env_hyde = dict(env_with_bus)
    env_hyde["KUWAI_HYDE"] = "1"
    hyde_res = apply_app_fonts(cfg, state, home=home, apply_live=True, installed={"Inter", "JetBrains Mono"}, env=env_hyde)
    assert hyde_res["skipped"] == "hyde"
    assert hyde_res["restored"] is True
    assert not (cfg / "fontconfig" / "conf.d" / FONTCONFIG_FILENAME).exists()
    assert json.loads(store.read_text())["font-name"] == "Cantarell 11"


def test_malformed_ini_path_escape_sanitization_and_system_clears_qt(tmp_path):
    cfg = tmp_path / "config"
    state = tmp_path / "state"
    (cfg / "gtk-3.0").mkdir(parents=True)
    bad_ini = cfg / "gtk-3.0" / "settings.ini"
    bad_ini.write_text("not-a-section-key=1\n", encoding="utf-8")
    assert upsert_gtk_ini(bad_ini, "Inter 12") is False
    assert bad_ini.read_text(encoding="utf-8") == "not-a-section-key=1\n"

    bad_rec_dir = state / "kuwai" / "look"
    bad_rec_dir.mkdir(parents=True)
    outside = tmp_path / "outside.txt"
    outside.write_text("keep")
    (bad_rec_dir / "fonts-receipt.json").write_text(json.dumps({
        "version": 1,
        "files": {"escape": {"path": str(outside), "exists": True, "content": "pwned"}},
        "gsettings": {},
    }))
    res = restore_app_fonts(cfg, state, apply_live=False)
    assert res["ok"] is False
    assert outside.read_text() == "keep"

    assert qt_font_string("Bad,Font\r\n", 12) == ""
    assert resolve_desktop_fonts({"fontProfile": "auto", "textScale": "not-a-number", "appsScaleFonts": True}, {"Inter"})["pt"] == 10

    qt6 = cfg / "qt6ct" / "qt6ct.conf"
    qt6.parent.mkdir(parents=True)
    qt6.write_text('[Fonts]\ngeneral="Inter,12,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"\nfixed="JetBrains Mono,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"\n')
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({"fontProfile": "system", "monoFont": "jetbrains", "appsUseKuwaiFonts": True}))
    (bad_rec_dir / "fonts-receipt.json").unlink(missing_ok=True)
    apply_app_fonts(cfg, state, apply_live=False, installed={"Inter", "JetBrains Mono"}, env={"KUWAI_HYDE": "0", "QT_QPA_PLATFORMTHEME": "qt6ct"})
    assert "general=" not in qt6.read_text()
    assert "JetBrains Mono" in qt6.read_text()


def test_a_stale_xft_dpi_goes_only_through_the_sync_with_the_original_kept_and_restored(tmp_path):
    assert strip_stale_xft_dpi("Xcursor.size: 24\nXft.dpi: 128\nXft.antialias: 1\n") == "Xcursor.size: 24\nXft.antialias: 1\n"
    assert strip_stale_xft_dpi("Xft.dpi: 96\n") == "Xft.dpi: 96\n"
    assert strip_stale_xft_dpi("Xft.dpi:\t144  \n! Xft.dpi: 200\n") == "! Xft.dpi: 200\n"

    env = _base_env(tmp_path)
    cfg, state, home = Path(env["XDG_CONFIG_HOME"]), Path(env["XDG_STATE_HOME"]), Path(env["HOME"])
    home.mkdir(parents=True)
    xres = home / ".Xresources"
    original = "Xcursor.theme: Bibata-Modern-Ice\nXcursor.size: 24\nXft.dpi: 128\n"
    xres.write_text(original)
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({"fontProfile": "inter", "appsUseKuwaiFonts": True}))

    apply_app_fonts(cfg, state, apply_live=False, installed={"Inter"}, env=env)
    assert xres.read_text() == original

    res = apply_app_fonts(cfg, state, home=home, apply_live=False, installed={"Inter"}, env=env)
    assert str(xres) in res["written"]
    assert xres.read_text() == "Xcursor.theme: Bibata-Modern-Ice\nXcursor.size: 24\n"
    again = apply_app_fonts(cfg, state, home=home, apply_live=False, installed={"Inter"}, env=env)
    assert str(xres) not in again["written"]

    back = restore_app_fonts(cfg, state, apply_live=False, env=env)
    assert str(xres) in back["written"]
    assert xres.read_text() == original


@pytest.mark.parametrize("replacement", ["Xcursor.size: 40\n", "Xft.dpi: 110\n", None])
def test_font_restore_preserves_later_xresources_edits_and_keeps_the_receipt(tmp_path, replacement):
    env = _base_env(tmp_path)
    cfg, state, home = Path(env["XDG_CONFIG_HOME"]), Path(env["XDG_STATE_HOME"]), Path(env["HOME"])
    home.mkdir(parents=True)
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai/settings.json").write_text(json.dumps({"fontProfile": "inter", "appsUseKuwaiFonts": True}))
    xres = home / ".Xresources"
    original = "Xcursor.size: 24\nXft.dpi: 128\n"
    xres.write_text(original)
    apply_app_fonts(cfg, state, home=home, apply_live=False, installed={"Inter"}, env=env)
    assert xres.read_text() == "Xcursor.size: 24\n"
    if replacement is None:
        xres.unlink()
    else:
        xres.write_text(replacement)
    for preview in (True, False):
        result = restore_app_fonts(cfg, state, apply_live=False, dry_run=preview, env=env)
        assert not result["ok"] and result["receiptKept"]
        assert str(xres) not in result["written"]
        assert (xres.read_text() if xres.exists() else None) == replacement
    xres.write_text(strip_stale_xft_dpi(original))
    assert restore_app_fonts(cfg, state, apply_live=False, env=env)["ok"]
    assert xres.read_text() == original


def test_a_linked_xresources_is_left_alone(tmp_path):
    env = _base_env(tmp_path)
    cfg, state, home = Path(env["XDG_CONFIG_HOME"]), Path(env["XDG_STATE_HOME"]), Path(env["HOME"])
    home.mkdir(parents=True)
    dotfile = tmp_path / "dotfiles" / "Xresources"
    dotfile.parent.mkdir()
    dotfile.write_text("Xft.dpi: 144\n")
    (home / ".Xresources").symlink_to(dotfile)
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({"fontProfile": "inter", "appsUseKuwaiFonts": True}))
    apply_app_fonts(cfg, state, home=home, apply_live=False, installed={"Inter"}, env=env)
    assert dotfile.read_text() == "Xft.dpi: 144\n"


def test_fontconfig_preserves_explicit_document_fonts_and_resolves_ui_generics(tmp_path):
    if not shutil.which("fc-match") or not shutil.which("fc-list"):
        return
    env = _base_env(tmp_path)
    families = installed_font_families(env=env)
    ui = next((f for f in ("Liberation Sans", "DejaVu Sans", "Noto Sans", "FreeSans", "Inter") if f in families), "")
    mono = next((f for f in ("Liberation Mono", "DejaVu Sans Mono", "Noto Sans Mono", "FreeMono", "Adwaita Mono") if f in families), "")
    if not ui or not mono:
        return

    cfg = Path(env["XDG_CONFIG_HOME"])
    state = Path(env["XDG_STATE_HOME"])
    conf_dir = cfg / "fontconfig" / "conf.d"
    conf_dir.mkdir(parents=True)
    (conf_dir / FONTCONFIG_FILENAME).write_text(render_fontconfig_xml(ui, mono), encoding="utf-8")
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({"fontProfile": "auto", "monoFont": "auto", "appsUseKuwaiFonts": False}))

    assert fc_match_family("sans-serif", env=env) == ui
    assert fc_match_family("system-ui", env=env) == ui
    assert fc_match_family("ui-sans-serif", env=env) == ui
    assert fc_match_family("monospace", env=env) == mono
    assert fc_match_family("ui-monospace", env=env) == mono
    assert fc_match_family("serif", env=env) != ui

    explicit_candidates = [f for f in ("Cantarell", "FreeSans", "FreeSerif", "Fira Code", "Adwaita Sans") if f in families and f not in (ui, mono)]
    for fam in explicit_candidates:
        assert fc_match_family(fam, env=env) == fam

    st = status_app_fonts(cfg, state, home=Path(env["HOME"]), installed=families, env=env)
    assert st["fcMatch"]["system-ui"] == ui
    assert st["fcMatch"]["ui-monospace"] == mono
    assert not any(c["kind"] in ("explicit-font-redirect", "document-font-redirected") for c in st["conflicts"])
    for fam, check in st["documentFontChecks"].items():
        assert check["preserved"] is True, f"explicit font {fam} resolved to {check['resolved']}"


def test_opt_in_grayscale_slight_hinting_applies_toggles_and_restores_cleanly(tmp_path):
    assert normalize_rendering_mode(None) == "preserve"
    assert normalize_rendering_mode("grayscale-slight") == "grayscale-slight"
    assert normalize_rendering_mode("unknown-mode") == "preserve"
    with pytest.raises(ValueError):
        normalize_rendering_mode("unknown-mode", strict=True)

    fake_bin = tmp_path / "fakebin"
    fake_bin.mkdir()
    store = tmp_path / "gsettings.json"
    log = tmp_path / "gsettings.log"
    orig_gs = {
        "font-name": "Cantarell 11",
        "document-font-name": "Cantarell 10",
        "monospace-font-name": "Monospace 10",
        "font-antialiasing": "rgba",
        "font-hinting": "full",
        "font-rendering": "automatic",
    }
    store.write_text(json.dumps(orig_gs))
    _make_fake_gsettings(fake_bin, store, log)

    env = _base_env(tmp_path, fake_bin=fake_bin)
    env["KUWAI_FAKE_GSETTINGS"] = "1"
    cfg = Path(env["XDG_CONFIG_HOME"])
    state = Path(env["XDG_STATE_HOME"])
    data = Path(env["XDG_DATA_HOME"])
    home = Path(env["HOME"])

    gtk3 = cfg / "gtk-3.0" / "settings.ini"
    gtk3.parent.mkdir(parents=True)
    orig_gtk3 = (
        "[Settings]\n"
        "gtk-font-name=Cantarell 11\n"
        "gtk-xft-rgba=rgb\n"
        "gtk-xft-hintstyle=hintfull\n"
        "\n"
        "[Custom]\n"
        "keep=yes\n"
    )
    gtk3.write_text(orig_gtk3, encoding="utf-8")
    gtk4 = cfg / "gtk-4.0" / "settings.ini"

    (cfg / "kuwai").mkdir(parents=True)
    settings_file = cfg / "kuwai" / "settings.json"
    settings_file.write_text(json.dumps({
        "fontProfile": "inter",
        "monoFont": "jetbrains",
        "appsUseKuwaiFonts": True,
    }))
    installed = {"Inter", "JetBrains Mono"}

    preserve_res = apply_app_fonts(cfg, state, data_home=data, home=home, apply_live=True, installed=installed, env=env)
    assert preserve_res["ok"] is True
    assert preserve_res["plan"]["rendering"] == "preserve"
    fc_file = cfg / "fontconfig" / "conf.d" / FONTCONFIG_FILENAME
    assert 'name="hintstyle"' not in fc_file.read_text()
    assert "gtk-xft-rgba=rgb" in gtk3.read_text()
    gs_after_preserve = json.loads(store.read_text())
    assert gs_after_preserve["font-antialiasing"] == "rgba"
    assert gs_after_preserve["font-hinting"] == "full"
    assert gs_after_preserve["font-rendering"] == "automatic"

    settings_file.write_text(json.dumps({
        "fontProfile": "inter",
        "monoFont": "jetbrains",
        "appsUseKuwaiFonts": True,
        "appsFontRendering": "grayscale-slight",
    }))
    opt_in = apply_app_fonts(
        cfg, state, data_home=data, home=home, apply_live=True, if_changed=True, installed=installed, env=env
    )
    assert opt_in["ok"] is True
    assert opt_in.get("skipped") is None
    assert opt_in["plan"]["rendering"] == "grayscale-slight"

    fc_xml = fc_file.read_text()
    assert '<match target="font">' in fc_xml
    assert '<edit name="antialias" mode="assign"><bool>true</bool></edit>' in fc_xml
    assert '<edit name="hinting" mode="assign"><bool>true</bool></edit>' in fc_xml
    assert '<edit name="hintstyle" mode="assign"><const>hintslight</const></edit>' in fc_xml
    assert '<edit name="rgba" mode="assign"><const>none</const></edit>' in fc_xml
    assert '<edit name="lcdfilter" mode="assign"><const>lcdnone</const></edit>' in fc_xml

    for ini_path in (gtk3, gtk4):
        p = configparser.ConfigParser(interpolation=None)
        p.optionxform = str
        p.read(ini_path, encoding="utf-8")
        assert p.get("Settings", "gtk-font-name") == "Inter 10"
        assert p.get("Settings", "gtk-xft-antialias") == "1"
        assert p.get("Settings", "gtk-xft-hinting") == "1"
        assert p.get("Settings", "gtk-xft-hintstyle") == "hintslight"
        assert p.get("Settings", "gtk-xft-rgba") == "none"

    gs_opt_in = json.loads(store.read_text())
    assert gs_opt_in["font-antialiasing"] == "grayscale"
    assert gs_opt_in["font-hinting"] == "slight"
    assert gs_opt_in["font-rendering"] == "manual"

    kitty_text = (state / "kuwai" / "look" / "fonts-kitty.conf").read_text()
    assert "hint" not in kitty_text.lower()
    assert "rgba" not in kitty_text.lower()

    repeat = apply_app_fonts(cfg, state, data_home=data, home=home, apply_live=True, installed=installed, env=env)
    assert repeat["changed"] is False
    assert repeat["written"] == []
    assert repeat["gsettings"] == []
    unchanged = apply_app_fonts(
        cfg, state, data_home=data, home=home, apply_live=True, if_changed=True, installed=installed, env=env
    )
    assert unchanged["skipped"] == "unchanged"

    settings_file.write_text(json.dumps({
        "fontProfile": "inter",
        "monoFont": "jetbrains",
        "appsUseKuwaiFonts": True,
        "appsFontRendering": "preserve",
    }))
    opt_out = apply_app_fonts(
        cfg, state, data_home=data, home=home, apply_live=True, if_changed=True, installed=installed, env=env
    )
    assert opt_out["ok"] is True
    assert opt_out.get("skipped") is None
    assert 'name="hintstyle"' not in fc_file.read_text()

    p3 = configparser.ConfigParser(interpolation=None)
    p3.optionxform = str
    p3.read(gtk3, encoding="utf-8")
    assert p3.get("Settings", "gtk-font-name") == "Inter 10"
    assert p3.get("Settings", "gtk-xft-rgba") == "rgb"
    assert p3.get("Settings", "gtk-xft-hintstyle") == "hintfull"
    assert not p3.has_option("Settings", "gtk-xft-antialias")
    assert not p3.has_option("Settings", "gtk-xft-hinting")
    assert p3.get("Custom", "keep") == "yes"

    p4 = configparser.ConfigParser(interpolation=None)
    p4.optionxform = str
    p4.read(gtk4, encoding="utf-8")
    assert p4.get("Settings", "gtk-font-name") == "Inter 10"
    assert not p4.has_option("Settings", "gtk-xft-rgba")

    gs_opt_out = json.loads(store.read_text())
    assert gs_opt_out["font-name"] == "Inter 10"
    assert gs_opt_out["font-antialiasing"] == "rgba"
    assert gs_opt_out["font-hinting"] == "full"
    assert gs_opt_out["font-rendering"] == "automatic"

    apply_app_fonts(
        cfg,
        state,
        data_home=data,
        home=home,
        apply_live=True,
        rendering="grayscale-slight",
        installed=installed,
        env=env,
    )
    restored = restore_app_fonts(cfg, state, apply_live=True, env=env)
    assert restored["ok"] is True
    assert restored["receiptKept"] is False
    assert not fc_file.exists()
    assert not gtk4.exists()
    assert gtk3.read_text(encoding="utf-8") == orig_gtk3
    assert json.loads(store.read_text()) == orig_gs


def test_opt_in_grayscale_slight_verified_with_real_fc_match(tmp_path):
    if not shutil.which("fc-match") or not shutil.which("fc-list"):
        return
    env = _base_env(tmp_path)
    families = installed_font_families(env=env)
    if not families:
        return
    cfg = Path(env["XDG_CONFIG_HOME"])
    state = Path(env["XDG_STATE_HOME"])
    home = Path(env["HOME"])
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({
        "fontProfile": "system",
        "monoFont": "auto",
        "appsUseKuwaiFonts": True,
        "appsFontRendering": "grayscale-slight",
    }))

    res = apply_app_fonts(cfg, state, home=home, apply_live=False, installed=families, env=env)
    assert res["ok"] is True
    info = fc_match_info("sans-serif", env=env)
    assert info is not None
    assert info["antialias"] is True
    assert info["hinting"] is True
    assert info["hintstyle"] == "hintslight"
    assert info["rgba"] == "none"
    assert info["lcdfilter"] == "lcdnone"

    st = status_app_fonts(cfg, state, home=home, installed=families, env=env)
    assert st["rendering"] == "grayscale-slight"
    assert st["fcRendering"]["hintstyle"] == "hintslight"
    assert st["fcRendering"]["rgba"] == "none"
    assert not any(c["kind"] == "fc-rendering-mismatch" for c in st["conflicts"])


def test_reports_third_party_conflicts_without_rewriting_them(tmp_path):
    env = _base_env(tmp_path)
    env["QT_QPA_PLATFORMTHEME"] = "kde"
    cfg = Path(env["XDG_CONFIG_HOME"])
    state = Path(env["XDG_STATE_HOME"])
    home = Path(env["HOME"])
    home.mkdir(parents=True)

    conf_dir = cfg / "fontconfig" / "conf.d"
    conf_dir.mkdir(parents=True)
    electron_conf = conf_dir / "60-electron-ui-substitutions.conf"
    electron_body = (
        '<?xml version="1.0"?>\n'
        '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">\n'
        "<fontconfig>\n"
        '  <match target="pattern">\n'
        '    <test qual="any" name="family"><string>Inter</string></test>\n'
        '    <edit name="family" mode="assign" binding="strong"><string>SF Pro Text</string></edit>\n'
        "  </match>\n"
        '  <match target="pattern">\n'
        '    <test qual="any" name="family"><string>Cantarell</string></test>\n'
        '    <edit name="family" mode="assign" binding="strong"><string>Liberation Sans</string></edit>\n'
        "  </match>\n"
        "  <alias>\n"
        "    <family>Arial</family>\n"
        "    <prefer><family>SF Pro Text</family></prefer>\n"
        "  </alias>\n"
        "</fontconfig>\n"
    )
    electron_conf.write_text(electron_body, encoding="utf-8")

    benign_conf = conf_dir / "70-benign-fallback.conf"
    benign_body = (
        '<?xml version="1.0"?>\n'
        "<fontconfig>\n"
        "  <alias>\n"
        "    <family>Inter</family>\n"
        "    <default><family>sans-serif</family></default>\n"
        "  </alias>\n"
        '  <match target="pattern">\n'
        '    <test name="family"><string>Inter</string></test>\n'
        '    <edit name="family" mode="append"><string>Noto Color Emoji</string></edit>\n'
        "  </match>\n"
        '  <match target="pattern">\n'
        '    <test name="family" compare="not_eq"><string>monospace</string></test>\n'
        '    <edit name="family" mode="append_last"><string>sans-serif</string></edit>\n'
        "  </match>\n"
        '  <match target="font">\n'
        '    <test name="family"><string>Noto Color Emoji</string></test>\n'
        '    <edit name="hinting" mode="assign"><bool>false</bool></edit>\n'
        "  </match>\n"
        "</fontconfig>\n"
    )
    benign_conf.write_text(benign_body, encoding="utf-8")

    render_override = conf_dir / "90-subpixel-override.conf"
    render_override_body = (
        '<?xml version="1.0"?>\n'
        "<fontconfig>\n"
        '  <match target="font">\n'
        '    <edit name="rgba" mode="assign"><const>rgb</const></edit>\n'
        '    <edit name="hintstyle" mode="assign"><const>hintfull</const></edit>\n'
        "  </match>\n"
        "</fontconfig>\n"
    )
    render_override.write_text(render_override_body, encoding="utf-8")

    broken_conf = conf_dir / "95-broken.conf"
    broken_body = "<fontconfig><unclosed>"
    broken_conf.write_text(broken_body, encoding="utf-8")

    fonts_conf = cfg / "fontconfig" / "fonts.conf"
    fonts_conf_body = (
        '<?xml version="1.0"?>\n'
        "<fontconfig>\n"
        "  <alias>\n"
        "    <family>sans-serif</family>\n"
        "    <prefer><family>FreeSans</family></prefer>\n"
        "  </alias>\n"
        "</fontconfig>\n"
    )
    fonts_conf.write_text(fonts_conf_body, encoding="utf-8")

    kitty_conf = cfg / "kitty" / "kitty.conf"
    kitty_conf.parent.mkdir(parents=True)
    kitty_body = "font_size 11\n"
    kitty_conf.write_text(kitty_body, encoding="utf-8")

    qt6 = cfg / "qt6ct" / "qt6ct.conf"
    qt6.parent.mkdir(parents=True)
    qt6.write_text("[Fonts]\n", encoding="utf-8")

    xres = home / ".Xresources"
    xres_body = "Xft.rgba: rgb\nXft.dpi: 96\n"
    xres.write_text(xres_body, encoding="utf-8")

    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({
        "fontProfile": "inter",
        "monoFont": "jetbrains",
        "appsUseKuwaiFonts": True,
        "appsFontRendering": "grayscale-slight",
    }))

    res = apply_app_fonts(cfg, state, home=home, apply_live=False, installed={"Inter", "JetBrains Mono"}, env=env)
    assert res["ok"] is True

    by_kind = {(c["kind"], c["source"]): c for c in res["conflicts"]}
    assert ("explicit-font-redirect", "60-electron-ui-substitutions.conf") in by_kind
    redirect_entry = by_kind[("explicit-font-redirect", "60-electron-ui-substitutions.conf")]
    assert redirect_entry["severity"] == "warning"
    assert {"Arial", "Cantarell", "Inter"}.issubset(set(redirect_entry["families"]))

    assert ("rendering-override", "90-subpixel-override.conf") in by_kind
    assert by_kind[("rendering-override", "90-subpixel-override.conf")]["severity"] == "warning"
    assert ("generic-family-override", "fonts.conf") in by_kind
    assert ("fontconfig-parse-error", "95-broken.conf") in by_kind
    assert ("kitty-include-missing", "kitty.conf") in by_kind
    assert ("qt-platformtheme-mismatch", "QT_QPA_PLATFORMTHEME") in by_kind
    assert ("xresources-rendering", ".Xresources") in by_kind
    assert not any(c["source"] == "70-benign-fallback.conf" for c in res["conflicts"])

    kitty_override_body = "include ~/.local/state/kuwai/look/fonts-kitty.conf\nfont_family Fira Code\n"
    kitty_conf.write_text(kitty_override_body, encoding="utf-8")

    real_families = installed_font_families(env=env) if shutil.which("fc-list") else set()
    st = status_app_fonts(cfg, state, home=home, installed=real_families | {"Inter", "JetBrains Mono"}, env=env)
    st_kinds = {(c["kind"], c["source"]) for c in st["conflicts"]}
    assert ("explicit-font-redirect", "60-electron-ui-substitutions.conf") in st_kinds
    assert ("kitty-font-override", "kitty.conf") in st_kinds
    if shutil.which("fc-match") and "Cantarell" in real_families and "Liberation Sans" in real_families:
        assert st["documentFontChecks"]["Cantarell"]["preserved"] is False
        assert ("document-font-redirected", "Cantarell") in st_kinds

    restore_app_fonts(cfg, state, apply_live=False, env=env)
    assert electron_conf.read_text(encoding="utf-8") == electron_body
    assert benign_conf.read_text(encoding="utf-8") == benign_body
    assert render_override.read_text(encoding="utf-8") == render_override_body
    assert broken_conf.read_text(encoding="utf-8") == broken_body
    assert fonts_conf.read_text(encoding="utf-8") == fonts_conf_body
    assert kitty_conf.read_text(encoding="utf-8") == kitty_override_body
    assert xres.read_text(encoding="utf-8") == xres_body


def test_system_profile_cleanup_and_cli_rendering_flags(tmp_path):
    env = _base_env(tmp_path)
    cfg = Path(env["XDG_CONFIG_HOME"])
    state = Path(env["XDG_STATE_HOME"])
    home = Path(env["HOME"])
    (cfg / "kuwai").mkdir(parents=True)
    (cfg / "kuwai" / "settings.json").write_text(json.dumps({
        "fontProfile": "system",
        "monoFont": "auto",
        "appsUseKuwaiFonts": True,
    }))

    applied = apply_app_fonts(
        cfg, state, home=home, apply_live=False, rendering="grayscale-slight", installed=set(), env=env
    )
    assert applied["ok"] is True
    fc_file = cfg / "fontconfig" / "conf.d" / FONTCONFIG_FILENAME
    gtk3 = cfg / "gtk-3.0" / "settings.ini"
    assert fc_file.is_file()
    assert gtk3.is_file()

    reverted = apply_app_fonts(
        cfg, state, home=home, apply_live=False, rendering="preserve", installed=set(), env=env
    )
    assert reverted["ok"] is True
    assert not fc_file.exists()
    assert not gtk3.exists()

    bad = subprocess.run(
        [sys.executable, str(ROOT / "bin/kuwai-fonts"), "apply", "--rendering=bogus", "--no-apply"],
        env=env, capture_output=True, text=True, timeout=30,
    )
    assert bad.returncode == 2

    cli_apply = subprocess.run(
        [sys.executable, str(ROOT / "bin/kuwai-fonts"), "apply", "--force", "--grayscale-slight", "--no-apply"],
        env=env, capture_output=True, text=True, timeout=30,
    )
    assert cli_apply.returncode == 0, cli_apply.stderr
    cli_data = json.loads(cli_apply.stdout)
    assert cli_data["ok"] is True
    assert cli_data["plan"]["rendering"] == "grayscale-slight"

    cli_status = subprocess.run(
        [sys.executable, str(ROOT / "bin/kuwai-fonts"), "status", "--json"],
        env=env, capture_output=True, text=True, timeout=30,
    )
    assert cli_status.returncode == 0, cli_status.stderr
    st_data = json.loads(cli_status.stdout)
    assert st_data["ok"] is True
    assert "conflicts" in st_data
    assert "fcRendering" in st_data
    assert "documentFontChecks" in st_data

    cli_restore = subprocess.run(
        [sys.executable, str(ROOT / "bin/kuwai-fonts"), "restore", "--no-apply"],
        env=env, capture_output=True, text=True, timeout=30,
    )
    assert cli_restore.returncode == 0, cli_restore.stderr
    assert json.loads(cli_restore.stdout)["restored"] is True
