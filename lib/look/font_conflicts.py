import os
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

FONTCONFIG_FILENAME = "50-kuwai-fonts.conf"

KUWAI_UI_GENERICS = ("sans-serif", "system-ui", "ui-sans-serif")
KUWAI_MONO_GENERICS = ("monospace", "ui-monospace")
KUWAI_MANAGED_GENERICS = frozenset(KUWAI_UI_GENERICS + KUWAI_MONO_GENERICS)

GENERIC_FAMILIES = frozenset(
    {
        "sans-serif",
        "serif",
        "monospace",
        "system-ui",
        "ui-sans-serif",
        "ui-serif",
        "ui-monospace",
        "ui-rounded",
        "emoji",
        "math",
        "cursive",
        "fantasy",
        "fangsong",
    }
)

RENDER_PROPERTIES = frozenset({"antialias", "hinting", "hintstyle", "rgba", "lcdfilter", "autohint"})

GRAYSCALE_SLIGHT_FC = {
    "antialias": "true",
    "hinting": "true",
    "hintstyle": "hintslight",
    "rgba": "none",
    "lcdfilter": "lcdnone",
    "autohint": "false",
}

REDIRECT_EDIT_MODES = frozenset({"assign", "assign_replace", "prepend", "prepend_first"})

DOCUMENT_PROBE_FAMILIES = (
    "Inter",
    "Liberation Sans",
    "Cantarell",
    "Noto Sans",
    "DejaVu Sans",
    "FreeSerif",
    "Fira Code",
    "Roboto",
    "IBM Plex Sans",
)

FC_HINTSTYLE_NAMES = {"0": "hintnone", "1": "hintslight", "2": "hintmedium", "3": "hintfull"}
FC_RGBA_NAMES = {"0": "unknown", "1": "rgb", "2": "bgr", "3": "vrgb", "4": "vbgr", "5": "none"}
FC_LCDFILTER_NAMES = {"0": "lcdnone", "1": "lcddefault", "2": "lcdlight", "3": "lcdlegacy"}

_XFT_PROP_RE = re.compile(r"^\s*Xft\.(dpi|antialias|hinting|hintstyle|rgba|lcdfilter)\s*:\s*(.+?)\s*$")
_KITTY_INCLUDE_RE = re.compile(r"^\s*(?:include|globinclude)\s+(.+?)\s*$")
_KITTY_FONT_FAMILY_RE = re.compile(r"^\s*font_family\s+(.+?)\s*$")


def _safe_run(cmd, timeout=5, env=None):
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


def _read_text_safe(path):
    try:
        return Path(path).read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return None


def _fc_escape_value(value):
    return str(value).replace("\\", "\\\\").replace(":", "\\:")


def _fc_pattern(alias):
    text = str(alias or "").strip()
    if not text:
        return ""
    if text.startswith(":"):
        return text
    return f":family={_fc_escape_value(text)}"


def fc_match_info(alias, env=None):
    env_map = os.environ if env is None else env
    if not shutil.which("fc-match", path=env_map.get("PATH")):
        return None
    pattern = _fc_pattern(alias)
    if not pattern:
        return None
    fmt = "%{family}\t%{antialias}\t%{hinting}\t%{hintstyle}\t%{rgba}\t%{lcdfilter}"
    res = _safe_run(["fc-match", "-f", fmt, pattern], timeout=5, env=env_map)
    if res is None or res.returncode != 0:
        return None
    parts = res.stdout.rstrip("\r\n").split("\t")
    while len(parts) < 6:
        parts.append("")
    family = parts[0].strip().split(",")[0].strip()
    aa_raw = parts[1].strip().lower()
    hint_raw = parts[2].strip().lower()
    style_raw = parts[3].strip()
    rgba_raw = parts[4].strip()
    lcd_raw = parts[5].strip()
    return {
        "family": family,
        "antialias": True if aa_raw == "true" else (False if aa_raw == "false" else None),
        "hinting": True if hint_raw == "true" else (False if hint_raw == "false" else None),
        "hintstyle": FC_HINTSTYLE_NAMES.get(style_raw, style_raw),
        "rgba": FC_RGBA_NAMES.get(rgba_raw, rgba_raw),
        "lcdfilter": FC_LCDFILTER_NAMES.get(lcd_raw, lcd_raw),
    }


def fc_match_family(alias, env=None):
    info = fc_match_info(alias, env=env)
    return info["family"] if info else ""


def _normalize_render_value(prop, raw_val):
    val = str(raw_val or "").strip().lower()
    if not val:
        return ""
    if prop in ("antialias", "hinting", "autohint"):
        if val in ("true", "1", "yes"):
            return "true"
        if val in ("false", "0", "no"):
            return "false"
        return val
    if prop == "hintstyle":
        return FC_HINTSTYLE_NAMES.get(val, val)
    if prop == "rgba":
        return FC_RGBA_NAMES.get(val, val)
    if prop == "lcdfilter":
        return FC_LCDFILTER_NAMES.get(val, val)
    return val


def _extract_edit_value(edit):
    for tag in ("bool", "const", "int", "string"):
        child = edit.find(tag)
        if child is not None and child.text is not None:
            return child.text.strip()
    return ""


def _local_tag(tag):
    if not isinstance(tag, str):
        return ""
    if "}" in tag:
        return tag.rsplit("}", 1)[1]
    return tag


def iter_third_party_fontconfig_files(config_home, home=None):
    entries = []
    seen = set()
    conf_dir = Path(config_home) / "fontconfig" / "conf.d"
    if conf_dir.is_dir():
        for entry in sorted(conf_dir.iterdir(), key=lambda p: p.name):
            if entry.name == FONTCONFIG_FILENAME or not entry.name.endswith(".conf"):
                continue
            if not entry.is_file():
                continue
            key = str(entry)
            if key not in seen:
                seen.add(key)
                order = "before" if entry.name < FONTCONFIG_FILENAME else "after"
                entries.append((entry, order))
    fonts_conf = Path(config_home) / "fontconfig" / "fonts.conf"
    if fonts_conf.is_file():
        key = str(fonts_conf)
        if key not in seen:
            seen.add(key)
            entries.append((fonts_conf, "after"))
    if home is not None:
        legacy = Path(home) / ".fonts.conf"
        if legacy.is_file():
            key = str(legacy)
            if key not in seen:
                seen.add(key)
                entries.append((legacy, "after"))
    return entries


def inspect_fontconfig_file(path, order="after"):
    p = Path(path)
    result = {
        "source": p.name,
        "path": str(p),
        "order": order,
        "explicitRedirects": [],
        "genericOverrides": [],
        "rendering": {},
        "parseError": "",
    }
    text = _read_text_safe(p)
    if text is None:
        return result
    try:
        root = ET.fromstring(text)
    except ET.ParseError as exc:
        result["parseError"] = str(exc)
        return result

    for elem in root.iter():
        tag = _local_tag(elem.tag)
        if tag == "alias":
            sources = []
            prefers = []
            for child in elem:
                ctag = _local_tag(child.tag)
                if ctag == "family" and child.text:
                    fam = child.text.strip()
                    if fam:
                        sources.append(fam)
                elif ctag == "prefer":
                    for pchild in child:
                        if _local_tag(pchild.tag) == "family" and pchild.text:
                            pfam = pchild.text.strip()
                            if pfam:
                                prefers.append(pfam)
            if not sources or not prefers:
                continue
            for src in sources:
                low = src.lower()
                if low in KUWAI_MANAGED_GENERICS:
                    result["genericOverrides"].append(
                        {"family": src, "targets": list(prefers), "rule": "alias-prefer", "binding": "weak"}
                    )
                elif low not in GENERIC_FAMILIES:
                    if prefers[0].lower() != low:
                        result["explicitRedirects"].append(
                            {"family": src, "targets": list(prefers), "rule": "alias-prefer", "scoped": False}
                        )
        elif tag == "match":
            tested_families = []
            prgnames = []
            for child in elem:
                if _local_tag(child.tag) != "test":
                    continue
                tname = (child.get("name") or "").strip().lower()
                compare = (child.get("compare") or "eq").strip().lower()
                if compare in ("not_eq", "not_contains"):
                    continue
                strings = [
                    s.text.strip()
                    for s in child.iter()
                    if _local_tag(s.tag) == "string" and s.text and s.text.strip()
                ]
                if tname == "family":
                    tested_families.extend(strings)
                elif tname == "prgname":
                    prgnames.extend(strings)
            for child in elem:
                if _local_tag(child.tag) != "edit":
                    continue
                ename = (child.get("name") or "").strip().lower()
                mode = (child.get("mode") or "assign").strip().lower()
                binding = (child.get("binding") or "weak").strip().lower()
                if ename in RENDER_PROPERTIES and not tested_families:
                    val = _normalize_render_value(ename, _extract_edit_value(child))
                    if val:
                        result["rendering"][ename] = val
                elif ename == "family" and mode in REDIRECT_EDIT_MODES:
                    targets = [
                        s.text.strip()
                        for s in child.iter()
                        if _local_tag(s.tag) == "string" and s.text and s.text.strip()
                    ]
                    if not targets:
                        continue
                    if tested_families:
                        for src in tested_families:
                            low = src.lower()
                            if low in KUWAI_MANAGED_GENERICS:
                                result["genericOverrides"].append(
                                    {"family": src, "targets": list(targets), "rule": f"match-{mode}", "binding": binding}
                                )
                            elif low not in GENERIC_FAMILIES:
                                if any(t.lower() != low for t in targets):
                                    result["explicitRedirects"].append(
                                        {
                                            "family": src,
                                            "targets": list(targets),
                                            "rule": f"match-{mode}",
                                            "scoped": bool(prgnames),
                                        }
                                    )
                    elif mode in ("assign", "assign_replace", "prepend_first") and binding == "strong":
                        result["explicitRedirects"].append(
                            {
                                "family": "*",
                                "targets": list(targets),
                                "rule": f"match-{mode}",
                                "scoped": bool(prgnames),
                            }
                        )
    return result


def _inspect_kitty_conflicts(config_home, plan):
    conflicts = []
    if not plan.get("monoFamily"):
        return conflicts
    kitty_conf = Path(config_home) / "kitty" / "kitty.conf"
    if not kitty_conf.is_file():
        return conflicts
    text = _read_text_safe(kitty_conf)
    if text is None:
        return conflicts
    include_line = -1
    last_font_line = -1
    last_font_val = ""
    for idx, raw in enumerate(text.splitlines(), start=1):
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            continue
        inc = _KITTY_INCLUDE_RE.match(raw)
        if inc and "fonts-kitty.conf" in inc.group(1):
            include_line = idx
            continue
        fm = _KITTY_FONT_FAMILY_RE.match(raw)
        if fm:
            last_font_line = idx
            val = fm.group(1).strip()
            if val.startswith("family="):
                val = val[7:].strip()
            last_font_val = val.strip('"').strip("'")
    if include_line < 0:
        conflicts.append(
            {
                "kind": "kitty-include-missing",
                "severity": "info",
                "layer": "kitty",
                "source": "kitty.conf",
                "path": str(kitty_conf),
                "order": "",
                "families": [],
                "targets": [plan["monoFamily"]],
                "detail": "kitty.conf does not include fonts-kitty.conf, so Kitty will not pick up synced mono fonts",
            }
        )
    elif last_font_line > include_line and last_font_val.lower() != plan["monoFamily"].lower():
        conflicts.append(
            {
                "kind": "kitty-font-override",
                "severity": "warning",
                "layer": "kitty",
                "source": "kitty.conf",
                "path": str(kitty_conf),
                "order": "after",
                "families": ["font_family"],
                "targets": [last_font_val],
                "detail": f"kitty.conf sets font_family ({last_font_val}) after including fonts-kitty.conf",
            }
        )
    return conflicts


def _inspect_qt_conflicts(config_home, env):
    conflicts = []
    cfg = Path(config_home)
    has_qtct = (cfg / "qt6ct" / "qt6ct.conf").is_file() or (cfg / "qt5ct" / "qt5ct.conf").is_file()
    if not has_qtct:
        return conflicts
    env_map = os.environ if env is None else env
    theme = str(env_map.get("QT_QPA_PLATFORMTHEME") or "").strip()
    if theme and theme.lower() not in ("qt6ct", "qt5ct"):
        conflicts.append(
            {
                "kind": "qt-platformtheme-mismatch",
                "severity": "info",
                "layer": "qt",
                "source": "QT_QPA_PLATFORMTHEME",
                "path": "",
                "order": "",
                "families": [],
                "targets": [theme],
                "detail": f"QT_QPA_PLATFORMTHEME={theme} overrides qt5ct/qt6ct font configuration",
            }
        )
    return conflicts


def _inspect_xresources_conflicts(home, rendering):
    conflicts = []
    if home is None:
        return conflicts
    xres = Path(home) / ".Xresources"
    if not xres.is_file():
        return conflicts
    text = _read_text_safe(xres)
    if text is None:
        return conflicts
    mismatches = []
    stale_dpi = ""
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("!"):
            continue
        m = _XFT_PROP_RE.match(line)
        if not m:
            continue
        prop = m.group(1).lower()
        raw_val = m.group(2).strip()
        if prop == "dpi":
            try:
                if abs(float(raw_val) - 96.0) > 0.5:
                    stale_dpi = raw_val
            except ValueError:
                pass
        elif rendering == "grayscale-slight":
            norm = _normalize_render_value(prop, raw_val)
            want = GRAYSCALE_SLIGHT_FC.get(prop)
            if want and norm and norm != want:
                mismatches.append(f"Xft.{prop}={raw_val}")
    if stale_dpi:
        conflicts.append(
            {
                "kind": "xresources-dpi",
                "severity": "info",
                "layer": "xresources",
                "source": ".Xresources",
                "path": str(xres),
                "order": "",
                "families": [],
                "targets": [stale_dpi],
                "detail": f".Xresources sets Xft.dpi={stale_dpi} (non-96 Xft DPI can oversize X11 apps)",
            }
        )
    if mismatches:
        conflicts.append(
            {
                "kind": "xresources-rendering",
                "severity": "info",
                "layer": "xresources",
                "source": ".Xresources",
                "path": str(xres),
                "order": "",
                "families": [],
                "targets": mismatches,
                "detail": f".Xresources sets Xft rendering options ({', '.join(mismatches)}) differing from grayscale-slight",
            }
        )
    return conflicts


def _expected_generic_family(generic_name, plan):
    low = generic_name.lower()
    if low in KUWAI_UI_GENERICS:
        return plan.get("uiFamily") or ""
    if low in KUWAI_MONO_GENERICS:
        return plan.get("monoFamily") or ""
    return ""


def inspect_static_conflicts(config_home, plan, home=None, env=None):
    conflicts = []
    notes = []
    explicit_redirect_families = set()
    rendering_mode = str(plan.get("rendering") or "preserve")

    for path, order in iter_third_party_fontconfig_files(config_home, home=home):
        parsed = inspect_fontconfig_file(path, order=order)
        source = parsed["source"]
        if parsed["parseError"]:
            notes.append(f"{source}: invalid XML (skipped)")
            conflicts.append(
                {
                    "kind": "fontconfig-parse-error",
                    "severity": "info",
                    "layer": "fontconfig",
                    "source": source,
                    "path": parsed["path"],
                    "order": order,
                    "families": [],
                    "targets": [],
                    "detail": f"{source}: could not parse fontconfig XML",
                }
            )
            continue

        if parsed["explicitRedirects"]:
            fams = sorted({r["family"] for r in parsed["explicitRedirects"]})
            targets = sorted({t for r in parsed["explicitRedirects"] for t in r["targets"]})
            explicit_redirect_families.update(f for f in fams if f != "*")
            fam_label = ", ".join(fams[:6]) + ("..." if len(fams) > 6 else "")
            tgt_label = ", ".join(targets[:4]) + ("..." if len(targets) > 4 else "")
            notes.append(f"{source}: redirects explicit fonts ({fam_label} -> {tgt_label})")
            conflicts.append(
                {
                    "kind": "explicit-font-redirect",
                    "severity": "warning",
                    "layer": "fontconfig",
                    "source": source,
                    "path": parsed["path"],
                    "order": order,
                    "families": fams,
                    "targets": targets,
                    "detail": f"{source} redirects explicit document fonts ({fam_label}) to {tgt_label}; left untouched",
                }
            )

        if parsed["genericOverrides"]:
            competing_fams = []
            competing_targets = []
            strong_or_after = order == "after"
            for item in parsed["genericOverrides"]:
                want = _expected_generic_family(item["family"], plan)
                first_target = item["targets"][0] if item["targets"] else ""
                if want and first_target.lower() == want.lower():
                    continue
                competing_fams.append(item["family"])
                competing_targets.extend(item["targets"])
                if item.get("binding") == "strong":
                    strong_or_after = True
            if competing_fams:
                uniq_fams = sorted(set(competing_fams))
                uniq_targets = sorted(set(competing_targets))
                severity = "warning" if strong_or_after else "info"
                notes.append(f"{source}: overrides generic families ({', '.join(uniq_fams)})")
                conflicts.append(
                    {
                        "kind": "generic-family-override",
                        "severity": severity,
                        "layer": "fontconfig",
                        "source": source,
                        "path": parsed["path"],
                        "order": order,
                        "families": uniq_fams,
                        "targets": uniq_targets,
                        "detail": f"{source} ({order} {FONTCONFIG_FILENAME}) overrides {', '.join(uniq_fams)} with {', '.join(uniq_targets[:4])}",
                    }
                )

        if parsed["rendering"]:
            render_map = parsed["rendering"]
            if rendering_mode == "grayscale-slight":
                differing = [
                    f"{k}={v}"
                    for k, v in sorted(render_map.items())
                    if GRAYSCALE_SLIGHT_FC.get(k) and v != GRAYSCALE_SLIGHT_FC[k]
                ]
                if differing and order == "after":
                    notes.append(f"{source}: overrides rendering options ({', '.join(differing)})")
                    conflicts.append(
                        {
                            "kind": "rendering-override",
                            "severity": "warning",
                            "layer": "fontconfig",
                            "source": source,
                            "path": parsed["path"],
                            "order": order,
                            "families": [],
                            "targets": differing,
                            "detail": f"{source} loads after {FONTCONFIG_FILENAME} and overrides grayscale-slight rendering ({', '.join(differing)})",
                        }
                    )
                else:
                    notes.append(f"{source}: sets rendering options (preserved)")
            else:
                notes.append(f"{source}: sets rendering options (preserved)")

    conflicts.extend(_inspect_kitty_conflicts(config_home, plan))
    conflicts.extend(_inspect_qt_conflicts(config_home, env))
    conflicts.extend(_inspect_xresources_conflicts(home, rendering_mode))

    severity_rank = {"warning": 0, "info": 1}
    conflicts.sort(key=lambda c: (severity_rank.get(c["severity"], 2), c["layer"], c["source"], c["kind"]))
    return {
        "conflicts": conflicts,
        "notes": notes,
        "redirectedExplicitFamilies": sorted(explicit_redirect_families),
    }


def inspect_runtime_fontconfig(plan, installed, redirected_families=(), check_applied=False, env=None):
    fc_match = {}
    fc_rendering = {}
    runtime_conflicts = []
    doc_checks = {}

    for alias in KUWAI_UI_GENERICS + KUWAI_MONO_GENERICS:
        info = fc_match_info(alias, env=env)
        fc_match[alias] = info["family"] if info else ""
        if alias == "sans-serif" and info is not None:
            fc_rendering = {
                "antialias": info["antialias"],
                "hinting": info["hinting"],
                "hintstyle": info["hintstyle"],
                "rgba": info["rgba"],
                "lcdfilter": info["lcdfilter"],
            }
        if check_applied and info is not None:
            want = _expected_generic_family(alias, plan)
            actual = info["family"]
            if want and actual and actual.lower() != want.lower():
                runtime_conflicts.append(
                    {
                        "kind": "fc-match-mismatch",
                        "severity": "warning",
                        "layer": "fontconfig",
                        "source": alias,
                        "path": "",
                        "order": "",
                        "families": [alias],
                        "targets": [actual],
                        "detail": f"fc-match {alias} resolved to {actual} instead of planned {want}",
                    }
                )

    if check_applied and plan.get("rendering") == "grayscale-slight" and fc_rendering:
        mismatches = []
        if fc_rendering.get("antialias") is not True:
            mismatches.append(f"antialias={fc_rendering.get('antialias')}")
        if fc_rendering.get("hinting") is not True:
            mismatches.append(f"hinting={fc_rendering.get('hinting')}")
        if fc_rendering.get("hintstyle") != "hintslight":
            mismatches.append(f"hintstyle={fc_rendering.get('hintstyle') or 'unset'}")
        if fc_rendering.get("rgba") != "none":
            mismatches.append(f"rgba={fc_rendering.get('rgba') or 'unset'}")
        if mismatches:
            runtime_conflicts.append(
                {
                    "kind": "fc-rendering-mismatch",
                    "severity": "warning",
                    "layer": "fontconfig",
                    "source": "sans-serif",
                    "path": "",
                    "order": "",
                    "families": [],
                    "targets": mismatches,
                    "detail": f"Effective Fontconfig rendering differs from grayscale-slight ({', '.join(mismatches)})",
                }
            )

    installed_map = {str(f).lower(): str(f) for f in (installed or ()) if str(f).strip()}
    probe_list = []
    seen_probe = set()
    for fam in tuple(redirected_families) + DOCUMENT_PROBE_FAMILIES:
        low = fam.lower()
        if low in installed_map and low not in seen_probe:
            seen_probe.add(low)
            probe_list.append(installed_map[low])

    for fam in probe_list:
        resolved = fc_match_family(fam, env=env)
        if not resolved:
            continue
        preserved = resolved.lower() == fam.lower()
        doc_checks[fam] = {"requested": fam, "resolved": resolved, "preserved": preserved}
        if not preserved:
            runtime_conflicts.append(
                {
                    "kind": "document-font-redirected",
                    "severity": "warning",
                    "layer": "fontconfig",
                    "source": fam,
                    "path": "",
                    "order": "",
                    "families": [fam],
                    "targets": [resolved],
                    "detail": f"Explicitly requested installed font {fam} resolves to {resolved}",
                }
            )

    return {
        "fcMatch": fc_match,
        "fcRendering": fc_rendering,
        "documentFontChecks": doc_checks,
        "conflicts": runtime_conflicts,
    }


def inspect_fontconfig_notes(config_home, home=None, rendering="preserve", plan=None):
    effective_plan = dict(plan) if isinstance(plan, dict) else {"rendering": rendering}
    if "rendering" not in effective_plan:
        effective_plan["rendering"] = rendering
    return inspect_static_conflicts(config_home, effective_plan, home=home)["notes"]
