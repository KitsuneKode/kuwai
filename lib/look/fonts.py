import configparser
import html
import io
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

from look.font_conflicts import (
    FONTCONFIG_FILENAME,
    KUWAI_MONO_GENERICS,
    KUWAI_UI_GENERICS,
    fc_match_family,
    fc_match_info,
    inspect_fontconfig_notes,
    inspect_runtime_fontconfig,
    inspect_static_conflicts,
)

ROOT = Path(__file__).resolve().parents[2]
BUNDLED_FONTS_DIR = ROOT / "shell" / "assets" / "fonts"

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

UI_PT = 10
MONO_PT = 10
X_DPI = 96
XFT_DPI_LINE = re.compile(r"^\s*Xft\.dpi\s*:\s*([0-9.]+)\s*$")

GSETTINGS_SCHEMA = "org.gnome.desktop.interface"
GSETTINGS_KEYS = ("font-name", "document-font-name", "monospace-font-name")
GSETTINGS_CORE_RENDER_KEYS = ("font-antialiasing", "font-hinting")
GSETTINGS_OPTIONAL_RENDER_KEYS = ("font-rendering",)
GSETTINGS_RENDER_KEYS = GSETTINGS_CORE_RENDER_KEYS + GSETTINGS_OPTIONAL_RENDER_KEYS
GSETTINGS_ALL_KEYS = GSETTINGS_KEYS + GSETTINGS_RENDER_KEYS
GSETTINGS_GRAYSCALE_SLIGHT = {
    "font-antialiasing": "grayscale",
    "font-hinting": "slight",
    "font-rendering": "manual",
}

RENDERING_MODES = ("preserve", "grayscale-slight")

GTK_XFT_GRAYSCALE_SLIGHT = {
    "gtk-xft-antialias": "1",
    "gtk-xft-hinting": "1",
    "gtk-xft-hintstyle": "hintslight",
    "gtk-xft-rgba": "none",
}

SANS_FALLBACKS = ("Noto Sans", "Noto Sans CJK SC", "Noto Color Emoji")
MONO_FALLBACKS = ("Noto Sans Mono", "Noto Sans Mono CJK SC", "Noto Color Emoji")

_UNSAFE_FAMILY_RE = re.compile(r"[\x00-\x1f\x7f,]")


def normalize_rendering_mode(value, strict=False):
    if value is None or value is False:
        return "preserve"
    if value is True:
        return "grayscale-slight"
    raw = str(value).strip().lower()
    if raw in ("", "preserve", "default", "off", "none", "false"):
        return "preserve"
    if raw in ("grayscale-slight", "grayscale_slight", "grayscale"):
        return "grayscale-slight"
    if strict:
        raise ValueError(f"unsupported rendering mode: {value}")
    return "preserve"


def _clean_family(name):
    text = str(name or "").strip()
    if not text or _UNSAFE_FAMILY_RE.search(text):
        return ""
    return text


def _safe_run(cmd, timeout=10, env=None):
    try:
        return subprocess.run(
            cmd,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=timeout,
            env=env,
        )
    except (subprocess.TimeoutExpired, OSError):
        return None


def hyde_owner(home=None, env=None):
    adapter = ROOT / "lib/hyde.sh"
    if not adapter.exists():
        return ""
    env_map = dict(os.environ if env is None else env)
    if home is not None:
        env_map["HOME"] = str(home)
    res = _safe_run(["sh", "-c", '. "$1" && hyde_font_owner', "sh", str(adapter)], timeout=5, env=env_map)
    if res is None or res.returncode != 0:
        return ""
    return res.stdout.strip()


def installed_font_families(env=None):
    env_map = os.environ if env is None else env
    if not shutil.which("fc-list", path=env_map.get("PATH")):
        return set()
    res = _safe_run(["fc-list", ":", "family"], timeout=10, env=env_map)
    if res is None or res.returncode != 0:
        return set()
    out = set()
    for line in res.stdout.splitlines():
        for part in line.split(","):
            name = _clean_family(part)
            if name:
                out.add(name)
    return out


def first_installed(names, installed):
    for name in names:
        clean = _clean_family(name)
        if clean and clean in installed:
            return clean
    return ""


def ensure_geist_user_fonts(data_home, bundled_dir=None, run_fc_cache=True, env=None):
    env_map = os.environ if env is None else env
    src_dir = Path(bundled_dir) if bundled_dir is not None else BUNDLED_FONTS_DIR
    if not src_dir.is_dir():
        return []
    dst_dir = Path(data_home) / "fonts" / "kuwai"
    try:
        dst_dir.mkdir(parents=True, exist_ok=True)
    except OSError:
        return []
    copied = []
    for ttf in sorted(src_dir.glob("*.ttf")):
        dst = dst_dir / ttf.name
        try:
            raw = ttf.read_bytes()
            if not dst.is_file() or dst.read_bytes() != raw:
                tmp = dst.with_name(f".{dst.name}.{os.getpid()}.tmp")
                tmp.write_bytes(raw)
                os.replace(tmp, dst)
                copied.append(str(dst))
        except OSError:
            return copied
    if copied and run_fc_cache and shutil.which("fc-cache", path=env_map.get("PATH")):
        _safe_run(["fc-cache", "-f", str(dst_dir)], timeout=20, env=env_map)
    return copied


def resolve_desktop_fonts(settings, installed, rendering=None):
    cfg = settings or {}
    profile = str(cfg.get("fontProfile") or "auto").lower()
    mono_pref = str(cfg.get("monoFont") or "auto").lower()
    scale_apps = bool(cfg.get("appsScaleFonts", False))
    render_mode = normalize_rendering_mode(
        rendering if rendering is not None else cfg.get("appsFontRendering")
    )
    try:
        scale = float(cfg.get("textScale") or 1.0) if scale_apps else 1.0
    except (ValueError, TypeError):
        scale = 1.0
    if not (scale == scale):
        scale = 1.0
    scale = max(1.0, min(2.0, scale))

    clean_installed = {n for n in (_clean_family(f) for f in (installed or ())) if n}
    if profile == "system":
        ui = ""
    else:
        ui = first_installed(UI_CANDIDATES.get(profile, UI_CANDIDATES["auto"]), clean_installed)

    sf_profile = profile in ("auto", "sf", "sf-rounded") and "SF Pro Text" in clean_installed
    if mono_pref in MONO_CANDIDATES:
        mono = first_installed(MONO_CANDIDATES[mono_pref], clean_installed)
        if not mono:
            mono = first_installed(AUTO_MONO_SF if sf_profile else AUTO_MONO_DEFAULT, clean_installed)
    else:
        mono = first_installed(AUTO_MONO_SF if sf_profile else AUTO_MONO_DEFAULT, clean_installed)

    pt = max(10, min(22, int(round(UI_PT * scale))))
    mono_pt = max(9, min(20, int(round(MONO_PT * scale))))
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
        "rendering": render_mode,
    }


def _within_roots(path, roots):
    try:
        resolved = Path(path).resolve(strict=False)
    except OSError:
        return False
    for root in roots:
        try:
            resolved.relative_to(Path(root).resolve(strict=False))
            return True
        except ValueError:
            continue
    return False


def _atomic_write_if_changed(path, content, follow_symlinks=True, allowed_roots=None):
    target = Path(path)
    if follow_symlinks and target.is_symlink():
        resolved = target.resolve(strict=False)
        if allowed_roots is None or _within_roots(resolved, allowed_roots):
            target = resolved
    if allowed_roots is not None and not _within_roots(target, allowed_roots):
        return False
    if target.is_file() and not target.is_symlink():
        try:
            if target.read_text(encoding="utf-8") == content:
                return False
        except (OSError, UnicodeDecodeError):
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


def _read_text_safe(path):
    try:
        return Path(path).read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return None


def upsert_gtk_ini(
    path,
    font_spec,
    rendering=None,
    original_content=None,
    revert_rendering=False,
    allowed_roots=None,
):
    target = Path(path)
    if target.is_symlink():
        resolved = target.resolve(strict=False)
        if allowed_roots is not None and not _within_roots(resolved, allowed_roots):
            return False
        target = resolved
    if allowed_roots is not None and not _within_roots(target, allowed_roots):
        return False
    orig = ""
    if target.is_file():
        orig = _read_text_safe(target)
        if orig is None:
            return False
    try:
        parser = _parse_ini(orig)
    except configparser.Error:
        return False

    changed = False
    if font_spec:
        if not parser.has_section("Settings"):
            parser.add_section("Settings")
        if parser.get("Settings", "gtk-font-name", fallback=None) != font_spec:
            parser.set("Settings", "gtk-font-name", font_spec)
            changed = True
    else:
        if parser.has_section("Settings") and parser.has_option("Settings", "gtk-font-name"):
            parser.remove_option("Settings", "gtk-font-name")
            changed = True

    render_mode = normalize_rendering_mode(rendering) if rendering is not None else None
    if render_mode == "grayscale-slight":
        if not parser.has_section("Settings"):
            parser.add_section("Settings")
        for key, want_val in GTK_XFT_GRAYSCALE_SLIGHT.items():
            if parser.get("Settings", key, fallback=None) != want_val:
                parser.set("Settings", key, want_val)
                changed = True
    elif revert_rendering:
        orig_parser = None
        if isinstance(original_content, str) and original_content.strip():
            try:
                orig_parser = _parse_ini(original_content)
            except configparser.Error:
                orig_parser = None
        for key in GTK_XFT_GRAYSCALE_SLIGHT:
            orig_val = (
                orig_parser.get("Settings", key, fallback=None)
                if orig_parser is not None and orig_parser.has_section("Settings")
                else None
            )
            if orig_val is not None:
                if not parser.has_section("Settings"):
                    parser.add_section("Settings")
                if parser.get("Settings", key, fallback=None) != orig_val:
                    parser.set("Settings", key, orig_val)
                    changed = True
            elif parser.has_section("Settings") and parser.has_option("Settings", key):
                parser.remove_option("Settings", key)
                changed = True

    if not changed:
        return False
    return _atomic_write_if_changed(target, _dump_ini(parser), follow_symlinks=False, allowed_roots=allowed_roots)


def qt_font_string(family, pt):
    clean = _clean_family(family)
    if not clean:
        return ""
    return f"{clean},{pt},-1,5,400,0,0,0,0,0,0,0,0,0,0,1"


def upsert_qtct_conf(path, ui_family, ui_pt, mono_family, mono_pt, clear_general=False, allowed_roots=None):
    target = Path(path)
    if target.is_symlink():
        resolved = target.resolve(strict=False)
        if allowed_roots is not None and not _within_roots(resolved, allowed_roots):
            return False
        target = resolved
    if allowed_roots is not None and not _within_roots(target, allowed_roots):
        return False
    orig = ""
    if target.is_file():
        orig = _read_text_safe(target)
        if orig is None:
            return False
    try:
        parser = _parse_ini(orig)
    except configparser.Error:
        return False
    changed = False
    if clear_general and parser.has_section("Fonts") and parser.has_option("Fonts", "general"):
        parser.remove_option("Fonts", "general")
        changed = True
    if ui_family or mono_family:
        if not parser.has_section("Fonts"):
            parser.add_section("Fonts")
        if ui_family:
            qstr = qt_font_string(ui_family, ui_pt)
            if qstr:
                want_general = f'"{qstr}"'
                if parser.get("Fonts", "general", fallback=None) != want_general:
                    parser.set("Fonts", "general", want_general)
                    changed = True
        if mono_family:
            qstr = qt_font_string(mono_family, mono_pt)
            if qstr:
                want_fixed = f'"{qstr}"'
                if parser.get("Fonts", "fixed", fallback=None) != want_fixed:
                    parser.set("Fonts", "fixed", want_fixed)
                    changed = True
    if not changed:
        return False
    return _atomic_write_if_changed(target, _dump_ini(parser), follow_symlinks=False, allowed_roots=allowed_roots)


def upsert_kdeglobals(path, ui_family, ui_pt, mono_family, mono_pt, allowed_roots=None):
    target = Path(path)
    if target.is_symlink():
        resolved = target.resolve(strict=False)
        if allowed_roots is not None and not _within_roots(resolved, allowed_roots):
            return False
        target = resolved
    if allowed_roots is not None and not _within_roots(target, allowed_roots):
        return False
    if not target.is_file():
        return False
    orig = _read_text_safe(target)
    if orig is None:
        return False
    try:
        parser = _parse_ini(orig)
    except configparser.Error:
        return False
    if not parser.has_section("General"):
        return False
    if not (parser.has_option("General", "font") or parser.has_option("General", "fixed")):
        return False
    changed = False
    if ui_family and parser.has_option("General", "font"):
        want = qt_font_string(ui_family, ui_pt)
        if want and parser.get("General", "font", fallback=None) != want:
            parser.set("General", "font", want)
            changed = True
    if mono_family and parser.has_option("General", "fixed"):
        want = qt_font_string(mono_family, mono_pt)
        if want and parser.get("General", "fixed", fallback=None) != want:
            parser.set("General", "fixed", want)
            changed = True
    if not changed:
        return False
    return _atomic_write_if_changed(target, _dump_ini(parser), follow_symlinks=False, allowed_roots=allowed_roots)


def render_fontconfig_xml(ui_family, mono_family, rendering="preserve"):
    ui = _clean_family(ui_family)
    mono = _clean_family(mono_family)
    render_mode = normalize_rendering_mode(rendering)
    lines = [
        '<?xml version="1.0"?>',
        '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">',
        "<fontconfig>",
    ]
    if ui:
        sans_fallbacks = [f for f in SANS_FALLBACKS if f != ui]
        sans_list = [ui] + sans_fallbacks
        for alias in KUWAI_UI_GENERICS:
            if alias == "system-ui":
                lines.append('  <alias binding="same">')
                lines.append("    <family>system-ui</family>")
                lines.append("    <prefer>")
                lines.append(f"      <family>{html.escape(ui, quote=False)}</family>")
                lines.append("    </prefer>")
                lines.append("  </alias>")
                if sans_fallbacks:
                    lines.append("  <alias>")
                    lines.append("    <family>system-ui</family>")
                    lines.append("    <prefer>")
                    for fam in sans_fallbacks:
                        lines.append(f"      <family>{html.escape(fam, quote=False)}</family>")
                    lines.append("    </prefer>")
                    lines.append("  </alias>")
            else:
                lines.append("  <alias>")
                lines.append(f"    <family>{html.escape(alias, quote=False)}</family>")
                lines.append("    <prefer>")
                for fam in sans_list:
                    lines.append(f"      <family>{html.escape(fam, quote=False)}</family>")
                lines.append("    </prefer>")
                lines.append("  </alias>")
    if mono:
        mono_list = [mono] + [f for f in MONO_FALLBACKS if f != mono]
        for alias in KUWAI_MONO_GENERICS:
            lines.append("  <alias>")
            lines.append(f"    <family>{html.escape(alias, quote=False)}</family>")
            lines.append("    <prefer>")
            for fam in mono_list:
                lines.append(f"      <family>{html.escape(fam, quote=False)}</family>")
            lines.append("    </prefer>")
            lines.append("  </alias>")
    if render_mode == "grayscale-slight":
        lines.extend(
            [
                '  <match target="font">',
                '    <edit name="antialias" mode="assign"><bool>true</bool></edit>',
                '    <edit name="hinting" mode="assign"><bool>true</bool></edit>',
                '    <edit name="hintstyle" mode="assign"><const>hintslight</const></edit>',
                '    <edit name="rgba" mode="assign"><const>none</const></edit>',
                '    <edit name="lcdfilter" mode="assign"><const>lcdnone</const></edit>',
                "  </match>",
            ]
        )
    lines.append("</fontconfig>")
    return "\n".join(lines) + "\n"


def render_kitty_fonts(mono_family):
    safe = _clean_family(mono_family) or "monospace"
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
    except (OSError, UnicodeDecodeError, ValueError):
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
    except (OSError, UnicodeDecodeError, ValueError):
        return None


def _write_receipt(state_home, receipt):
    path = receipt_path(state_home)
    return _atomic_write_if_changed(path, json.dumps(receipt, indent=2, sort_keys=True) + "\n")


def _has_gsettings_binary(env):
    env_map = os.environ if env is None else env
    return bool(shutil.which("gsettings", path=env_map.get("PATH")))


def _can_gsettings(env):
    env_map = os.environ if env is None else env
    if not _has_gsettings_binary(env_map):
        return False
    return bool(env_map.get("DBUS_SESSION_BUS_ADDRESS") or env_map.get("KUWAI_FAKE_GSETTINGS"))


def _gsettings_get(key, env=None):
    if not _can_gsettings(env):
        return None
    res = _safe_run(["gsettings", "get", GSETTINGS_SCHEMA, key], timeout=5, env=env)
    if res is None or res.returncode != 0:
        return None
    val = res.stdout.strip()
    if len(val) >= 2 and val[0] == "'" and val[-1] == "'":
        val = val[1:-1]
    return val


def _gsettings_set(key, value, env=None):
    if not _can_gsettings(env):
        return (False, False)
    current = _gsettings_get(key, env=env)
    if current == value or (value == "" and current is None):
        return (True, False)
    cmd = (
        ["gsettings", "set", GSETTINGS_SCHEMA, key, value]
        if value
        else ["gsettings", "reset", GSETTINGS_SCHEMA, key]
    )
    res = _safe_run(cmd, timeout=5, env=env)
    if res is None or res.returncode != 0:
        return (False, False)
    return (True, True)


def strip_stale_xft_dpi(text):
    kept = []
    for line in text.splitlines(keepends=True):
        m = XFT_DPI_LINE.match(line.rstrip("\r\n"))
        if m:
            try:
                if abs(float(m.group(1)) - X_DPI) > 0.5:
                    continue
            except ValueError:
                pass
        kept.append(line)
    return "".join(kept)


def _xresources_path(home):
    return Path(home) / ".Xresources" if home is not None else None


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
            content = _read_text_safe(target)
            if content is not None:
                files[name] = {"path": str(path), "exists": True, "content": content}
            else:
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
        "rendering": plan.get("rendering", "preserve"),
    }, sort_keys=True)


def _is_empty_ini(path):
    text = _read_text_safe(path)
    if text is None:
        return False
    try:
        parser = _parse_ini(text)
    except configparser.Error:
        return False
    return all(len(parser.options(sec)) == 0 for sec in parser.sections())


def restore_app_fonts(config_home, state_home, apply_live=True, dry_run=False, env=None):
    env_map = os.environ if env is None else env
    receipt = _read_receipt(state_home)
    if not receipt:
        return {"ok": True, "restored": False, "written": [], "gsettings": []}
    allowed_roots = (Path(config_home), Path(state_home))
    restored_files = []
    restored_gsettings = []
    errors = []

    files = receipt.get("files")
    if isinstance(files, dict):
        for name, meta in files.items():
            if not isinstance(meta, dict):
                continue
            raw_path = meta.get("path")
            if not isinstance(raw_path, str) or not raw_path:
                continue
            path = Path(raw_path)
            if name == "xresources":
                if path != _xresources_path(env_map.get("HOME") or Path.home()):
                    errors.append(f"refused path: {raw_path}")
                    continue
                if path.is_symlink():
                    errors.append(f"left a linked file alone: {raw_path}")
                    continue
                if meta.get("exists") and isinstance(meta.get("content"), str):
                    current = _read_text_safe(path) if path.is_file() else None
                    if current == meta["content"]:
                        continue
                    if current != strip_stale_xft_dpi(meta["content"]):
                        errors.append(f"left a changed or missing file alone: {raw_path}")
                        continue
                    if not dry_run:
                        try:
                            if _atomic_write_if_changed(path, meta["content"], follow_symlinks=False, allowed_roots=(path.parent,)):
                                restored_files.append(str(path))
                        except OSError as exc:
                            errors.append(f"restore failed for {raw_path}: {exc}")
                    else:
                        restored_files.append(str(path))
                continue
            if not _within_roots(path, allowed_roots):
                errors.append(f"refused path outside XDG roots: {raw_path}")
                continue
            if meta.get("exists"):
                want = meta.get("content")
                if not isinstance(want, str):
                    want = ""
                if not dry_run:
                    try:
                        if path.is_symlink():
                            path.unlink()
                        if _atomic_write_if_changed(path, want, follow_symlinks=False, allowed_roots=allowed_roots):
                            restored_files.append(str(path))
                    except OSError as exc:
                        errors.append(f"restore failed for {raw_path}: {exc}")
                else:
                    restored_files.append(str(path))
            else:
                if path.exists() or path.is_symlink():
                    if not dry_run:
                        try:
                            path.unlink(missing_ok=True)
                            restored_files.append(str(path))
                        except OSError as exc:
                            errors.append(f"remove failed for {raw_path}: {exc}")
                    else:
                        restored_files.append(str(path))

    saved_gs = receipt.get("gsettings")
    gs_items = list(saved_gs.items()) if isinstance(saved_gs, dict) else []
    gs_complete = True
    if gs_items:
        if not apply_live:
            gs_complete = False
        else:
            for key, val in gs_items:
                if key not in GSETTINGS_ALL_KEYS:
                    continue
                if not dry_run:
                    ok, changed = _gsettings_set(key, val, env=env_map)
                    if not ok:
                        gs_complete = False
                        errors.append(f"gsettings restore failed for {key}")
                    elif changed:
                        restored_gsettings.append(key)
                else:
                    restored_gsettings.append(key)

    receipt_kept = not gs_complete or bool(errors)
    if not dry_run:
        if not receipt_kept:
            receipt_path(state_home).unlink(missing_ok=True)
        if apply_live and shutil.which("pkill", path=env_map.get("PATH")) and any("fonts-kitty.conf" in p for p in restored_files):
            _safe_run(["pkill", "-USR1", "-x", "kitty"], timeout=5, env=env_map)

    return {
        "ok": not errors,
        "restored": True,
        "dryRun": bool(dry_run),
        "receiptKept": receipt_kept,
        "written": restored_files,
        "gsettings": restored_gsettings,
        "errors": errors,
    }


def _needs_bundled_geist(profile, mono_pref, families):
    geist_ui_present = bool({"Geist", "Kuwai Geist 400"} & families)
    geist_mono_present = bool({"Geist Mono", "Kuwai Geist Mono 400", "GeistMono Nerd Font"} & families)
    if profile == "geist" and not geist_ui_present:
        return True
    if mono_pref == "geist-mono" and not geist_mono_present:
        return True
    if profile != "system" and not geist_ui_present:
        chain = UI_CANDIDATES.get(profile, UI_CANDIDATES["auto"])
        non_geist = [f for f in chain if "Geist" not in f]
        if not first_installed(non_geist, families):
            return True
    return False


def apply_app_fonts(
    config_home,
    state_home,
    data_home=None,
    home=None,
    apply_live=True,
    dry_run=False,
    if_changed=False,
    force=False,
    rendering=None,
    installed=None,
    env=None,
):
    env_map = os.environ if env is None else env
    owner = hyde_owner(home=home, env=env_map)
    if owner:
        if _read_receipt(state_home) is not None:
            res = restore_app_fonts(config_home, state_home, apply_live=apply_live, dry_run=dry_run, env=env_map)
            res["skipped"] = owner
            res["changed"] = bool(res.get("written") or res.get("gsettings"))
            return res
        return {"ok": True, "skipped": owner, "changed": False, "written": [], "gsettings": []}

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
    if _needs_bundled_geist(profile, mono_pref, families) and not dry_run and installed is None:
        copied = ensure_geist_user_fonts(data_home, run_fc_cache=apply_live, env=env_map)
        if copied:
            families = installed_font_families(env=env_map)

    plan = resolve_desktop_fonts(settings, families, rendering=rendering)
    sig = _plan_signature(plan)
    receipt = _read_receipt(state_home)
    if if_changed and receipt is not None and receipt.get("appliedSignature") == sig:
        return {"ok": True, "skipped": "unchanged", "changed": False, "plan": plan, "written": [], "gsettings": []}

    paths = _managed_paths(config_home, state_home)
    cfg_root = (Path(config_home),)
    written = []
    gsettings_changed = []
    errors = []
    live_complete = True
    want_render = plan["rendering"] == "grayscale-slight"

    if not dry_run:
        if receipt is None:
            receipt = _capture_originals(paths, env=env_map)
            _write_receipt(state_home, receipt)

        was_managed_rendering = bool(receipt.get("managedRendering", False))
        revert_render = (not want_render) and was_managed_rendering

        if plan["uiFamily"] or plan["monoFamily"] or want_render:
            fc_xml = render_fontconfig_xml(plan["uiFamily"], plan["monoFamily"], rendering=plan["rendering"])
            if _atomic_write_if_changed(paths["fontconfig"], fc_xml, allowed_roots=cfg_root):
                written.append(str(paths["fontconfig"]))
        elif (paths["fontconfig"].exists() or paths["fontconfig"].is_symlink()) and _within_roots(
            paths["fontconfig"], cfg_root
        ):
            try:
                paths["fontconfig"].unlink(missing_ok=True)
                written.append(str(paths["fontconfig"]))
            except OSError as exc:
                errors.append(f"remove failed for {paths['fontconfig']}: {exc}")

        receipt_files = receipt.get("files") if isinstance(receipt.get("files"), dict) else {}
        for key in ("gtk3", "gtk4"):
            ini = paths[key]
            orig_meta = receipt_files.get(key) if isinstance(receipt_files.get(key), dict) else {}
            orig_exists = bool(orig_meta.get("exists", False))
            orig_content = orig_meta.get("content") if orig_exists else None
            if plan["uiSpec"] or want_render or revert_render or ini.exists():
                ini_changed = upsert_gtk_ini(
                    ini,
                    plan["uiSpec"],
                    rendering=plan["rendering"] if want_render else None,
                    original_content=orig_content,
                    revert_rendering=revert_render,
                    allowed_roots=cfg_root,
                )
                if (
                    revert_render
                    and not plan["uiSpec"]
                    and not orig_exists
                    and ini.is_file()
                    and not ini.is_symlink()
                    and _within_roots(ini, cfg_root)
                    and _is_empty_ini(ini)
                ):
                    try:
                        ini.unlink(missing_ok=True)
                        ini_changed = True
                    except OSError as exc:
                        errors.append(f"remove failed for {ini}: {exc}")
                if ini_changed:
                    written.append(str(ini))

        if _qtct_active(config_home, env=env_map):
            for key in ("qt5ct", "qt6ct"):
                conf = paths[key]
                if conf.exists() or str(env_map.get("QT_QPA_PLATFORMTHEME") or "").lower() == key:
                    if upsert_qtct_conf(
                        conf,
                        plan["uiFamily"],
                        plan["pt"],
                        plan["monoFamily"],
                        plan["monoPt"],
                        clear_general=(profile == "system"),
                        allowed_roots=cfg_root,
                    ):
                        written.append(str(conf))

        if upsert_kdeglobals(
            paths["kdeglobals"],
            plan["uiFamily"],
            plan["pt"],
            plan["monoFamily"],
            plan["monoPt"],
            allowed_roots=cfg_root,
        ):
            written.append(str(paths["kdeglobals"]))

        if plan["monoFamily"]:
            if _atomic_write_if_changed(paths["kitty"], render_kitty_fonts(plan["monoFamily"])):
                written.append(str(paths["kitty"]))

        xres = _xresources_path(home)
        if xres is not None and xres.is_file() and not xres.is_symlink():
            before = _read_text_safe(xres)
            after = strip_stale_xft_dpi(before) if before is not None else None
            if after is not None and after != before:
                files = receipt.setdefault("files", {})
                if "xresources" not in files:
                    files["xresources"] = {"path": str(xres), "exists": True, "content": before}
                    _write_receipt(state_home, receipt)
                if _atomic_write_if_changed(xres, after, follow_symlinks=False, allowed_roots=(xres.parent,)):
                    written.append(str(xres))

        saved_gs = receipt.setdefault("gsettings", {})
        if apply_live:
            want_gs = []
            if plan["uiSpec"]:
                want_gs.append(("font-name", plan["uiSpec"]))
                want_gs.append(("document-font-name", plan["docSpec"]))
            elif profile == "system":
                want_gs.append(("font-name", ""))
                want_gs.append(("document-font-name", ""))
            if plan["monoSpec"]:
                want_gs.append(("monospace-font-name", plan["monoSpec"]))
            if want_render:
                for rkey in GSETTINGS_CORE_RENDER_KEYS:
                    want_gs.append((rkey, GSETTINGS_GRAYSCALE_SLIGHT[rkey]))
                if _can_gsettings(env_map):
                    for rkey in GSETTINGS_OPTIONAL_RENDER_KEYS:
                        if rkey in saved_gs or _gsettings_get(rkey, env=env_map) is not None:
                            want_gs.append((rkey, GSETTINGS_GRAYSCALE_SLIGHT[rkey]))
            elif revert_render:
                for rkey in GSETTINGS_RENDER_KEYS:
                    if rkey in saved_gs:
                        want_gs.append((rkey, saved_gs[rkey]))

            if want_gs and _has_gsettings_binary(env_map):
                if not _can_gsettings(env_map):
                    live_complete = False
                else:
                    captured_new = False
                    for key, _ in want_gs:
                        if key not in saved_gs:
                            orig_val = _gsettings_get(key, env=env_map)
                            saved_gs[key] = orig_val if orig_val is not None else ""
                            captured_new = True
                    if captured_new:
                        _write_receipt(state_home, receipt)
                    for key, val in want_gs:
                        ok, changed = _gsettings_set(key, val, env=env_map)
                        if not ok:
                            live_complete = False
                            errors.append(f"gsettings set failed for {key}")
                        elif changed:
                            gsettings_changed.append(key)
            if shutil.which("pkill", path=env_map.get("PATH")) and any("fonts-kitty.conf" in p for p in written):
                _safe_run(["pkill", "-USR1", "-x", "kitty"], timeout=5, env=env_map)
        else:
            live_complete = False

        if want_render:
            if not receipt.get("managedRendering"):
                receipt["managedRendering"] = True
                _write_receipt(state_home, receipt)
        elif revert_render:
            has_pending_render_gs = any(k in saved_gs for k in GSETTINGS_RENDER_KEYS)
            if live_complete or not has_pending_render_gs:
                receipt["managedRendering"] = False
                _write_receipt(state_home, receipt)

        if live_complete and not errors:
            receipt["appliedSignature"] = sig
            _write_receipt(state_home, receipt)

    static_diag = inspect_static_conflicts(config_home, plan, home=home, env=env_map)
    return {
        "ok": not errors,
        "dryRun": bool(dry_run),
        "changed": bool(written or gsettings_changed),
        "liveComplete": live_complete,
        "plan": plan,
        "written": written,
        "gsettings": gsettings_changed,
        "fontconfigNotes": static_diag["notes"],
        "conflicts": static_diag["conflicts"],
        "errors": errors,
    }


def status_app_fonts(config_home, state_home, home=None, installed=None, env=None):
    env_map = os.environ if env is None else env
    settings = read_kuwai_settings(config_home)
    families = set(installed) if installed is not None else installed_font_families(env=env_map)
    plan = resolve_desktop_fonts(settings, families)
    receipt = _read_receipt(state_home)
    static_diag = inspect_static_conflicts(config_home, plan, home=home, env=env_map)
    check_applied = bool(settings.get("appsUseKuwaiFonts", False)) or (receipt is not None)
    runtime_diag = inspect_runtime_fontconfig(
        plan,
        families,
        redirected_families=static_diag["redirectedExplicitFamilies"],
        check_applied=check_applied,
        env=env_map,
    )
    severity_rank = {"warning": 0, "info": 1}
    all_conflicts = static_diag["conflicts"] + runtime_diag["conflicts"]
    all_conflicts.sort(key=lambda c: (severity_rank.get(c["severity"], 2), c["layer"], c["source"], c["kind"]))
    return {
        "ok": True,
        "enabled": bool(settings.get("appsUseKuwaiFonts", False)),
        "externalManager": bool(hyde_owner(home=home, env=env_map)),
        "receiptActive": receipt is not None,
        "inSync": receipt is not None and receipt.get("appliedSignature") == _plan_signature(plan),
        "rendering": plan["rendering"],
        "plan": plan,
        "fcMatch": runtime_diag["fcMatch"],
        "fcRendering": runtime_diag["fcRendering"],
        "documentFontChecks": runtime_diag["documentFontChecks"],
        "fontconfigNotes": static_diag["notes"],
        "conflicts": all_conflicts,
    }


def sync_desktop_fonts(config_home, state_home, apply_live=True, dry_run=False, rendering=None, installed=None, env=None):
    return apply_app_fonts(
        config_home,
        state_home,
        apply_live=apply_live,
        dry_run=dry_run,
        force=True,
        rendering=rendering,
        installed=installed,
        env=env,
    )
