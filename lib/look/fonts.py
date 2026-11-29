import configparser
import io
import json
import os
import shutil
import subprocess
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parents[2]
BUNDLED_FONTS_DIR = ROOT / "shell" / "assets" / "fonts"
FONTCONFIG_FILENAME = "50-kuwai-fonts.conf"

MONO_CANDIDATES = {
    "sf-mono": ("SF Mono",),
    "geist-mono": ("Geist Mono", "Kuwai Geist Mono 400", "GeistMono Nerd Font"),
    "monolisa": ("MonoLisa", "MonoLisa Nerd Font"),
    "dank-mono": ("Dank Mono", "DankMono Nerd Font", "DankMono Nerd Font Mono"),
    "maple": ("Maple Mono", "Maple Mono NF", "Maple Mono Nerd Font"),
    "jetbrains": ("JetBrains Mono", "JetBrainsMono Nerd Font", "JetBrainsMono NF"),
    "iosevka": ("Iosevka", "Iosevka Nerd Font", "IosevkaTerm Nerd Font"),
}

UI_CANDIDATES = {
    "sf-rounded": ("SF Pro Text", "Inter", "Geist", "Kuwai Geist 400"),
    "sf": ("SF Pro Text", "Inter", "Geist", "Kuwai Geist 400"),
    "auto": ("SF Pro Text", "Inter", "Geist", "Kuwai Geist 400"),
    "inter": ("Inter", "SF Pro Text", "Geist", "Kuwai Geist 400"),
    "geist": ("Geist", "Kuwai Geist 400", "Inter", "SF Pro Text"),
}

AUTO_MONO_SF = ("SF Mono", "JetBrains Mono", "MonoLisa", "Maple Mono", "Dank Mono", "Geist Mono", "Kuwai Geist Mono 400", "Iosevka")
AUTO_MONO_DEFAULT = ("JetBrains Mono", "SF Mono", "MonoLisa", "Maple Mono", "Dank Mono", "Geist Mono", "Kuwai Geist Mono 400", "Iosevka")

GSETTINGS_SCHEMA = "org.gnome.desktop.interface"
GSETTINGS_KEYS = ("font-name", "document-font-name", "monospace-font-name")

SANS_FALLBACKS = ("Noto Sans", "Noto Sans CJK SC", "Noto Color Emoji")
MONO_FALLBACKS = ("Noto Sans Mono", "Noto Sans Mono CJK SC", "Noto Color Emoji")


def is_hyde_managed(home=None, env=None):
    env_map = os.environ if env is None else env
    override = env_map.get("KUWAI_HYDE")
    if override is not None:
        return override not in ("", "0", "false", "False")
    base = Path(home) if home is not None else Path(env_map.get("HOME", os.path.expanduser("~")))
    return (base / ".local" / "lib" / "hyde" / "globalcontrol.sh").exists()


def installed_font_families(env=None):
    if not shutil.which("fc-list"):
        return set()
    res = subprocess.run(
        ["fc-list", ":", "family"],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=10,
        env=env,
    )
    if res.returncode != 0:
        return set()
    out = set()
    for line in res.stdout.splitlines():
        for part in line.split(","):
            name = part.strip()
            if name:
                out.add(name)
    return out


def first_installed(names, installed):
    for name in names:
        if name in installed:
            return name
    return ""


def ensure_geist_user_fonts(data_home, bundled_dir=None, run_fc_cache=True, env=None):
    src_dir = Path(bundled_dir) if bundled_dir is not None else BUNDLED_FONTS_DIR
    if not src_dir.is_dir():
        return []
    dst_dir = Path(data_home) / "fonts" / "kuwai"
    dst_dir.mkdir(parents=True, exist_ok=True)
    copied = []
    for ttf in sorted(src_dir.glob("*.ttf")):
        dst = dst_dir / ttf.name
        if not dst.is_file() or dst.read_bytes() != ttf.read_bytes():
            tmp = dst.with_name(f".{dst.name}.{os.getpid()}.tmp")
            tmp.write_bytes(ttf.read_bytes())
            os.replace(tmp, dst)
            copied.append(str(dst))
    if copied and run_fc_cache and shutil.which("fc-cache"):
        subprocess.run(
            ["fc-cache", "-f", str(dst_dir)],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            timeout=20,
            env=env,
        )
    return copied


def resolve_desktop_fonts(settings, installed):
    cfg = settings or {}
    profile = str(cfg.get("fontProfile") or "auto").lower()
    mono_pref = str(cfg.get("monoFont") or "auto").lower()
    scale_apps = bool(cfg.get("appsScaleFonts", False))
    scale = float(cfg.get("textScale") or 1.0) if scale_apps else 1.0
    scale = max(1.0, min(2.0, scale))

    if profile == "system":
        ui = ""
    else:
        ui = first_installed(UI_CANDIDATES.get(profile, UI_CANDIDATES["auto"]), installed)

    sf_profile = profile in ("auto", "sf", "sf-rounded") and "SF Pro Text" in installed
    if mono_pref in MONO_CANDIDATES:
        mono = first_installed(MONO_CANDIDATES[mono_pref], installed)
        if not mono:
            mono = first_installed(AUTO_MONO_SF if sf_profile else AUTO_MONO_DEFAULT, installed)
    else:
        mono = first_installed(AUTO_MONO_SF if sf_profile else AUTO_MONO_DEFAULT, installed)

    pt = max(10, min(22, int(round(12 * scale))))
    mono_pt = max(9, min(20, int(round(11 * scale))))
    return {
        "profile": profile,
        "monoProfile": mono_pref,
        "uiFamily": ui,
        "uiSpec": f"{ui} {pt}" if ui else "",
        "docSpec": f"{ui} {pt}" if ui else "",
        "monoFamily": mono,
        "monoSpec": f"{mono} {mono_pt}" if mono else "",
        "pt": pt,
        "monoPt": mono_pt,
    }


def _atomic_write_if_changed(path, content):
    target = Path(path)
    if target.is_symlink():
        target = target.resolve()
    if target.is_file():
        try:
            if target.read_text(encoding="utf-8") == content:
                return False
        except OSError:
            pass
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_name(f".{target.name}.{os.getpid()}.tmp")
    tmp.write_text(content, encoding="utf-8")
    os.replace(tmp, target)
    return True


def _parse_ini(text):
    parser = configparser.ConfigParser(interpolation=None, strict=False)
    parser.optionxform = str
    if text.strip():
        parser.read_string(text)
    return parser


def _dump_ini(parser):
    buf = io.StringIO()
    parser.write(buf, space_around_delimiters=False)
    return buf.getvalue().rstrip("\n") + "\n"


def upsert_gtk_ini(path, font_spec):
    target = Path(path)
    if target.is_symlink():
        target = target.resolve()
    orig = target.read_text(encoding="utf-8") if target.is_file() else ""
    parser = _parse_ini(orig)
    if font_spec:
        if not parser.has_section("Settings"):
            parser.add_section("Settings")
        if parser.get("Settings", "gtk-font-name", fallback=None) == font_spec:
            return False
        parser.set("Settings", "gtk-font-name", font_spec)
    else:
        if not parser.has_section("Settings") or not parser.has_option("Settings", "gtk-font-name"):
            return False
        parser.remove_option("Settings", "gtk-font-name")
    return _atomic_write_if_changed(target, _dump_ini(parser))


def qt_font_string(family, pt):
    return f"{family},{pt},-1,5,400,0,0,0,0,0,0,0,0,0,0,1"


def upsert_qtct_conf(path, ui_family, ui_pt, mono_family, mono_pt):
    target = Path(path)
    if target.is_symlink():
        target = target.resolve()
    orig = target.read_text(encoding="utf-8") if target.is_file() else ""
    parser = _parse_ini(orig)
    changed = False
    if ui_family or mono_family:
        if not parser.has_section("Fonts"):
            parser.add_section("Fonts")
        if ui_family:
            want_general = f'"{qt_font_string(ui_family, ui_pt)}"'
            if parser.get("Fonts", "general", fallback=None) != want_general:
                parser.set("Fonts", "general", want_general)
                changed = True
        if mono_family:
            want_fixed = f'"{qt_font_string(mono_family, mono_pt)}"'
            if parser.get("Fonts", "fixed", fallback=None) != want_fixed:
                parser.set("Fonts", "fixed", want_fixed)
                changed = True
    if not changed:
        return False
    return _atomic_write_if_changed(target, _dump_ini(parser))


def upsert_kdeglobals(path, ui_family, ui_pt, mono_family, mono_pt):
    target = Path(path)
    if target.is_symlink():
        target = target.resolve()
    if not target.is_file():
        return False
    orig = target.read_text(encoding="utf-8")
    parser = _parse_ini(orig)
    if not parser.has_section("General"):
        return False
    if not (parser.has_option("General", "font") or parser.has_option("General", "fixed")):
        return False
    changed = False
    if ui_family and parser.has_option("General", "font"):
        want = qt_font_string(ui_family, ui_pt)
        if parser.get("General", "font", fallback=None) != want:
            parser.set("General", "font", want)
            changed = True
    if mono_family and parser.has_option("General", "fixed"):
        want = qt_font_string(mono_family, mono_pt)
        if parser.get("General", "fixed", fallback=None) != want:
            parser.set("General", "fixed", want)
            changed = True
    if not changed:
        return False
    return _atomic_write_if_changed(target, _dump_ini(parser))


def render_fontconfig_xml(ui_family, mono_family):
    lines = [
        '<?xml version="1.0"?>',
        '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">',
        "<fontconfig>",
    ]
    if ui_family:
        sans_list = [ui_family] + [f for f in SANS_FALLBACKS if f != ui_family]
        for alias in ("sans-serif", "system-ui"):
            lines.append("  <alias>")
            lines.append(f"    <family>{escape(alias)}</family>")
            lines.append("    <prefer>")
            for fam in sans_list:
                lines.append(f"      <family>{escape(fam)}</family>")
            lines.append("    </prefer>")
            lines.append("  </alias>")
    if mono_family:
        mono_list = [mono_family] + [f for f in MONO_FALLBACKS if f != mono_family]
        lines.append("  <alias>")
        lines.append("    <family>monospace</family>")
        lines.append("    <prefer>")
        for fam in mono_list:
            lines.append(f"      <family>{escape(fam)}</family>")
        lines.append("    </prefer>")
        lines.append("  </alias>")
    lines.append("</fontconfig>")
    return "\n".join(lines) + "\n"


def render_kitty_fonts(mono_family):
    safe = str(mono_family).replace("\n", " ").strip()
    return "\n".join([
        f"font_family {safe}",
        "bold_font auto",
        "italic_font auto",
        "bold_italic_font auto",
        "",
    ])


def read_kuwai_settings(config_home):
    path = Path(config_home) / "kuwai" / "settings.json"
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def receipt_path(state_home):
    return Path(state_home) / "kuwai" / "look" / "fonts-receipt.json"


def _read_receipt(state_home):
    path = receipt_path(state_home)
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else None
    except (OSError, ValueError):
        return None


def _write_receipt(state_home, receipt):
    path = receipt_path(state_home)
    return _atomic_write_if_changed(path, json.dumps(receipt, indent=2, sort_keys=True) + "\n")


def _can_gsettings(env):
    env_map = os.environ if env is None else env
    path_val = env_map.get("PATH")
    if not shutil.which("gsettings", path=path_val):
        return False
    return bool(env_map.get("DBUS_SESSION_BUS_ADDRESS") or env_map.get("KUWAI_FAKE_GSETTINGS"))


def _gsettings_get(key, env=None):
    if not _can_gsettings(env):
        return None
    res = subprocess.run(
        ["gsettings", "get", GSETTINGS_SCHEMA, key],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=5,
        env=env,
    )
    if res.returncode != 0:
        return None
    val = res.stdout.strip()
    if len(val) >= 2 and val[0] == "'" and val[-1] == "'":
        val = val[1:-1]
    return val


def _gsettings_set(key, value, env=None):
    if not _can_gsettings(env):
        return False
    current = _gsettings_get(key, env=env)
    if current == value:
        return False
    if value:
        cmd = ["gsettings", "set", GSETTINGS_SCHEMA, key, value]
    else:
        cmd = ["gsettings", "reset", GSETTINGS_SCHEMA, key]
    res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=5, env=env)
    return res.returncode == 0


def _managed_paths(config_home, state_home):
    cfg = Path(config_home)
    st = Path(state_home)
    return {
        "fontconfig": cfg / "fontconfig" / "conf.d" / FONTCONFIG_FILENAME,
        "gtk3": cfg / "gtk-3.0" / "settings.ini",
        "gtk4": cfg / "gtk-4.0" / "settings.ini",
        "qt5ct": cfg / "qt5ct" / "qt5ct.conf",
        "qt6ct": cfg / "qt6ct" / "qt6ct.conf",
        "kdeglobals": cfg / "kdeglobals",
        "kitty": st / "kuwai" / "look" / "fonts-kitty.conf",
    }


def _qtct_active(config_home, env=None):
    env_map = os.environ if env is None else env
    theme = str(env_map.get("QT_QPA_PLATFORMTHEME") or "").lower()
    if theme in ("qt6ct", "qt5ct"):
        return True
    cfg = Path(config_home)
    return (cfg / "qt6ct" / "qt6ct.conf").is_file() or (cfg / "qt5ct" / "qt5ct.conf").is_file()


def _capture_originals(paths, env=None):
    files = {}
    for name, path in paths.items():
        target = path.resolve() if path.is_symlink() else path
        if target.is_file():
            try:
                files[name] = {"path": str(path), "exists": True, "content": target.read_text(encoding="utf-8")}
            except OSError:
                files[name] = {"path": str(path), "exists": False, "content": None}
        else:
            files[name] = {"path": str(path), "exists": False, "content": None}
    gsettings = {}
    for key in GSETTINGS_KEYS:
        val = _gsettings_get(key, env=env)
        if val is not None:
            gsettings[key] = val
    return {"version": 1, "files": files, "gsettings": gsettings, "appliedSignature": ""}


def _plan_signature(plan):
    return json.dumps({
        "uiFamily": plan["uiFamily"],
        "uiSpec": plan["uiSpec"],
        "docSpec": plan["docSpec"],
        "monoFamily": plan["monoFamily"],
        "monoSpec": plan["monoSpec"],
        "pt": plan["pt"],
        "monoPt": plan["monoPt"],
    }, sort_keys=True)


def inspect_fontconfig_notes(config_home):
    conf_dir = Path(config_home) / "fontconfig" / "conf.d"
    notes = []
    if not conf_dir.is_dir():
        return notes
    for entry in sorted(conf_dir.iterdir()):
        if entry.name == FONTCONFIG_FILENAME or not entry.is_file():
            continue
        try:
            text = entry.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        if 'name="rgba"' in text or 'name="hinting"' in text or 'name="hintstyle"' in text:
            notes.append(f"{entry.name}: sets rendering options (preserved)")
    return notes


def fc_match_family(alias, env=None):
    if not shutil.which("fc-match"):
        return ""
    res = subprocess.run(
        ["fc-match", "-f", "%{family}", alias],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=5,
        env=env,
    )
    if res.returncode != 0:
        return ""
    return res.stdout.strip().split(",")[0].strip()


def restore_app_fonts(config_home, state_home, apply_live=True, dry_run=False, env=None):
    receipt = _read_receipt(state_home)
    if not receipt:
        return {"ok": True, "restored": False, "written": [], "gsettings": []}
    restored_files = []
    restored_gsettings = []
    files = receipt.get("files") or {}
    for name, meta in files.items():
        path = Path(meta["path"])
        target = path.resolve() if path.is_symlink() else path
        if meta.get("exists"):
            want = meta.get("content") or ""
            if not dry_run:
                if _atomic_write_if_changed(target, want):
                    restored_files.append(str(path))
            else:
                restored_files.append(str(path))
        else:
            if path.exists() or path.is_symlink():
                if not dry_run:
                    path.unlink(missing_ok=True)
                restored_files.append(str(path))
    if apply_live:
        for key, val in (receipt.get("gsettings") or {}).items():
            if not dry_run:
                if _gsettings_set(key, val, env=env):
                    restored_gsettings.append(key)
            else:
                restored_gsettings.append(key)
    if not dry_run:
        receipt_path(state_home).unlink(missing_ok=True)
        if apply_live and shutil.which("pkill") and any("fonts-kitty.conf" in p for p in restored_files):
            subprocess.run(["pkill", "-USR1", "-x", "kitty"], stdin=subprocess.DEVNULL, capture_output=True, env=env)
    return {
        "ok": True,
        "restored": True,
        "dryRun": bool(dry_run),
        "written": restored_files,
        "gsettings": restored_gsettings,
    }


def apply_app_fonts(
    config_home,
    state_home,
    data_home=None,
    home=None,
    apply_live=True,
    dry_run=False,
    if_changed=False,
    force=False,
    installed=None,
    env=None,
):
    env_map = os.environ if env is None else env
    if is_hyde_managed(home=home, env=env_map):
        return {"ok": True, "skipped": "hyde", "changed": False, "written": [], "gsettings": []}

    settings = read_kuwai_settings(config_home)
    enabled = bool(settings.get("appsUseKuwaiFonts", False))
    if not enabled and not force:
        if _read_receipt(state_home) is not None:
            res = restore_app_fonts(config_home, state_home, apply_live=apply_live, dry_run=dry_run, env=env_map)
            res["skipped"] = "disabled"
            res["changed"] = bool(res.get("written") or res.get("gsettings"))
            return res
        return {"ok": True, "skipped": "disabled", "changed": False, "written": [], "gsettings": []}

    if data_home is None:
        base_home = Path(home) if home is not None else Path(env_map.get("HOME", os.path.expanduser("~")))
        data_home = Path(env_map.get("XDG_DATA_HOME") or (base_home / ".local" / "share"))

    families = set(installed) if installed is not None else installed_font_families(env=env_map)
    profile = str(settings.get("fontProfile") or "auto").lower()
    mono_pref = str(settings.get("monoFont") or "auto").lower()
    needs_geist_ui = profile == "geist" and not ({"Geist", "Kuwai Geist 400"} & families)
    needs_geist_mono = mono_pref == "geist-mono" and not ({"Geist Mono", "Kuwai Geist Mono 400", "GeistMono Nerd Font"} & families)
    if (needs_geist_ui or needs_geist_mono) and not dry_run and installed is None:
        copied = ensure_geist_user_fonts(data_home, run_fc_cache=apply_live, env=env_map)
        if copied:
            families = installed_font_families(env=env_map)

    plan = resolve_desktop_fonts(settings, families)
    sig = _plan_signature(plan)
    receipt = _read_receipt(state_home)
    if if_changed and receipt is not None and receipt.get("appliedSignature") == sig:
        return {"ok": True, "skipped": "unchanged", "changed": False, "plan": plan, "written": [], "gsettings": []}

    paths = _managed_paths(config_home, state_home)
    written = []
    gsettings_changed = []

    if not dry_run:
        if receipt is None:
            receipt = _capture_originals(paths, env=env_map)
            _write_receipt(state_home, receipt)

        if plan["uiFamily"] or plan["monoFamily"]:
            fc_xml = render_fontconfig_xml(plan["uiFamily"], plan["monoFamily"])
            if _atomic_write_if_changed(paths["fontconfig"], fc_xml):
                written.append(str(paths["fontconfig"]))

        for key in ("gtk3", "gtk4"):
            ini = paths[key]
            if plan["uiSpec"] or ini.exists():
                if upsert_gtk_ini(ini, plan["uiSpec"]):
                    written.append(str(ini))

        if _qtct_active(config_home, env=env_map):
            for key in ("qt5ct", "qt6ct"):
                conf = paths[key]
                if conf.exists() or str(env_map.get("QT_QPA_PLATFORMTHEME") or "").lower() == key:
                    if upsert_qtct_conf(conf, plan["uiFamily"], plan["pt"], plan["monoFamily"], plan["monoPt"]):
                        written.append(str(conf))

        if upsert_kdeglobals(paths["kdeglobals"], plan["uiFamily"], plan["pt"], plan["monoFamily"], plan["monoPt"]):
            written.append(str(paths["kdeglobals"]))

        if plan["monoFamily"]:
            if _atomic_write_if_changed(paths["kitty"], render_kitty_fonts(plan["monoFamily"])):
                written.append(str(paths["kitty"]))

        if apply_live:
            if plan["uiSpec"]:
                if _gsettings_set("font-name", plan["uiSpec"], env=env_map):
                    gsettings_changed.append("font-name")
                if _gsettings_set("document-font-name", plan["docSpec"], env=env_map):
                    gsettings_changed.append("document-font-name")
            elif profile == "system":
                if _gsettings_set("font-name", "", env=env_map):
                    gsettings_changed.append("font-name")
                if _gsettings_set("document-font-name", "", env=env_map):
                    gsettings_changed.append("document-font-name")
            if plan["monoSpec"]:
                if _gsettings_set("monospace-font-name", plan["monoSpec"], env=env_map):
                    gsettings_changed.append("monospace-font-name")
            if shutil.which("pkill") and any("fonts-kitty.conf" in p for p in written):
                subprocess.run(["pkill", "-USR1", "-x", "kitty"], stdin=subprocess.DEVNULL, capture_output=True, env=env_map)

        receipt["appliedSignature"] = sig
        _write_receipt(state_home, receipt)

    return {
        "ok": True,
        "dryRun": bool(dry_run),
        "changed": bool(written or gsettings_changed),
        "plan": plan,
        "written": written,
        "gsettings": gsettings_changed,
    }


def status_app_fonts(config_home, state_home, home=None, installed=None, env=None):
    env_map = os.environ if env is None else env
    settings = read_kuwai_settings(config_home)
    families = set(installed) if installed is not None else installed_font_families(env=env_map)
    plan = resolve_desktop_fonts(settings, families)
    receipt = _read_receipt(state_home)
    return {
        "ok": True,
        "enabled": bool(settings.get("appsUseKuwaiFonts", False)),
        "hydeManaged": is_hyde_managed(home=home, env=env_map),
        "receiptActive": receipt is not None,
        "inSync": receipt is not None and receipt.get("appliedSignature") == _plan_signature(plan),
        "plan": plan,
        "fcMatch": {
            "sans-serif": fc_match_family("sans-serif", env=env_map),
            "system-ui": fc_match_family("system-ui", env=env_map),
            "monospace": fc_match_family("monospace", env=env_map),
        },
        "fontconfigNotes": inspect_fontconfig_notes(config_home),
    }


def sync_desktop_fonts(config_home, state_home, apply_live=True, dry_run=False, installed=None, env=None):
    return apply_app_fonts(
        config_home,
        state_home,
        apply_live=apply_live,
        dry_run=dry_run,
        force=True,
        installed=installed,
        env=env,
    )
