"""Unified registry for app theme syncing, live reload, and reversible undo."""
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
from dataclasses import dataclass
from pathlib import Path

from look.render import render_gtk_css, render_kitty, render_luciole, render_qtct
from look.roles import best_ink, build_palette, contrast_ratio, ensure_contrast_on, mix, relative_luminance

MARKER = "kuwai-look"
PREFS_FILENAME = "look-apps.json"
RECEIPTS_FILENAME = "app-receipts.json"


@dataclass(frozen=True)
class SyncContext:
    home: Path
    config_home: Path
    state_home: Path
    data_home: Path
    runtime_dir: Path
    env: dict
    _bin_cache: dict = None

    @property
    def look_dir(self):
        return self.state_home / "kuwai" / "look"

    @property
    def current_dir(self):
        return self.look_dir / "current"

    @property
    def apps_dir(self):
        return self.look_dir / "apps"

    @property
    def prefs_path(self):
        return self.config_home / "kuwai" / PREFS_FILENAME

    @property
    def receipts_path(self):
        return self.look_dir / RECEIPTS_FILENAME

    def which(self, name):
        cache = self._bin_cache
        if cache is not None and name in cache:
            return cache[name]
        found = shutil.which(name, path=self.env.get("PATH", ""))
        if cache is not None:
            cache[name] = found
        return found

    def allowed_roots(self):
        return (self.home, self.config_home, self.state_home, self.data_home)


def make_context(home=None, config_home=None, state_home=None, data_home=None, runtime_dir=None, env=None):
    env_map = dict(os.environ if env is None else env)
    h = Path(home or env_map.get("HOME") or os.path.expanduser("~"))
    cfg = Path(config_home or env_map.get("XDG_CONFIG_HOME") or (h / ".config"))
    st = Path(state_home or env_map.get("XDG_STATE_HOME") or (h / ".local" / "state"))
    dat = Path(data_home or env_map.get("XDG_DATA_HOME") or (h / ".local" / "share"))
    rt_raw = runtime_dir or env_map.get("XDG_RUNTIME_DIR")
    rt = Path(rt_raw) if rt_raw else (st / "kuwai")
    return SyncContext(h, cfg, st, dat, rt, env_map, {})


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


def _atomic_write_if_changed(path, content, allowed_roots=None):
    target = Path(path)
    if target.is_symlink():
        return False
    if allowed_roots is not None and not _within_roots(target, allowed_roots):
        return False
    if target.is_file():
        try:
            if target.read_text(encoding="utf-8") == content:
                return False
        except (OSError, UnicodeDecodeError):
            pass
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_name(f".{target.name}.{os.getpid()}.{id(content)}.tmp")
    tmp.write_text(content, encoding="utf-8")
    os.replace(tmp, target)
    return True


def _remove_if_exists(path, allowed_roots=None):
    target = Path(path)
    if allowed_roots is not None and not _within_roots(target, allowed_roots):
        return False
    if target.is_symlink() or target.is_file():
        try:
            target.unlink()
            return True
        except OSError:
            return False
    return False


def _prune_empty_dir(path, stop_at):
    cur = Path(path)
    stop = Path(stop_at).resolve(strict=False)
    while cur.resolve(strict=False) != stop:
        try:
            cur.rmdir()
        except OSError:
            break
        cur = cur.parent


def _palette_is_dark(palette, appearance=""):
    eff = appearance or str((palette or {}).get("appearance") or "")
    if eff in ("dark", "light"):
        return eff != "light"
    mode = str((palette or {}).get("mode") or "dark")
    if mode in ("dark", "light"):
        return mode != "light"
    bg = ((palette or {}).get("role") or {}).get("bg") or "#111114"
    return relative_luminance(bg) < 0.5


def _cached_font_plan(ctx):
    cfg = {}
    try:
        cfg = json.loads((ctx.config_home / "kuwai" / "settings.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        cfg = {}
    if not cfg.get("appsUseKuwaiFonts"):
        return {"monoFamily": "", "monoPt": 10, "uiFamily": "", "pt": 10}
    mono_family = ""
    kitty_fonts = ctx.look_dir / "fonts-kitty.conf"
    if kitty_fonts.is_file():
        try:
            for line in kitty_fonts.read_text(encoding="utf-8").splitlines():
                if line.startswith("font_family "):
                    mono_family = line.split(" ", 1)[1].strip()
                    break
        except OSError:
            pass
    return {"monoFamily": mono_family, "monoPt": 10, "uiFamily": "", "pt": 10}


def _scan_running_comms():
    comms = {}
    proc = Path("/proc")
    if not proc.is_dir():
        return comms
    uid = os.getuid()
    for entry in proc.iterdir():
        name = entry.name
        if not name.isdigit():
            continue
        try:
            if entry.stat().st_uid != uid:
                continue
            comm = (entry / "comm").read_text(encoding="utf-8", errors="replace").strip()
        except OSError:
            continue
        if comm:
            comms.setdefault(comm, []).append(int(name))
    return comms


def _signal_comm(running, names, sig):
    sent = 0
    for name in names:
        for pid in running.get(name, ()):
            try:
                os.kill(pid, sig)
                sent += 1
            except OSError:
                pass
    return sent


def _build_osc_sequence(palette):
    r = palette["role"]
    ansi = palette["ansi"]
    parts = [
        f"\033]10;{r['fg']}\007",
        f"\033]11;{r['bg']}\007",
        f"\033]12;{r['accent']}\007",
        f"\033]17;{r['selection']}\007",
        f"\033]19;{r['fg']}\007",
    ]
    for i, c in enumerate(ansi[:16]):
        parts.append(f"\033]4;{i};{c}\007")
    return "".join(parts).encode("ascii")


def _push_foot_osc(running, palette):
    pids = running.get("foot", ())
    if not pids:
        return 0
    payload = _build_osc_sequence(palette)
    seen = set()
    pushed = 0
    for pid in pids:
        fdinfo_dir = Path(f"/proc/{pid}/fdinfo")
        if not fdinfo_dir.is_dir():
            continue
        try:
            entries = list(fdinfo_dir.iterdir())
        except OSError:
            continue
        for entry in entries:
            try:
                text = entry.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            for line in text.splitlines():
                if line.startswith("tty-index:"):
                    idx = line.split(":", 1)[1].strip()
                    if idx.isdigit():
                        tty = f"/dev/pts/{idx}"
                        if tty in seen:
                            continue
                        seen.add(tty)
                        try:
                            fd = os.open(tty, os.O_WRONLY | os.O_NONBLOCK)
                            try:
                                os.write(fd, payload)
                                pushed += 1
                            finally:
                                os.close(fd)
                        except OSError:
                            pass
    return pushed


def _render_ghostty(palette, fonts):
    r = palette["role"]
    ansi = palette["ansi"]
    lines = [
        f"background = {r['bg']}",
        f"foreground = {r['fg']}",
        f"cursor-color = {r['accent']}",
        f"cursor-text = {r['onAccent']}",
        f"selection-background = {r['selection']}",
        f"selection-foreground = {r['fg']}",
    ]
    for i, c in enumerate(ansi[:16]):
        lines.append(f"palette = {i}={c}")
    if fonts.get("monoFamily"):
        lines.append(f"font-family = {fonts['monoFamily']}")
    return "\n".join(lines) + "\n"


def _render_alacritty(palette, fonts):
    r = palette["role"]
    a = palette["ansi"]
    lines = [
        "[colors.primary]",
        f'background = "{r["bg"]}"',
        f'foreground = "{r["fg"]}"',
        "",
        "[colors.cursor]",
        f'text = "{r["onAccent"]}"',
        f'cursor = "{r["accent"]}"',
        "",
        "[colors.selection]",
        f'text = "{r["fg"]}"',
        f'background = "{r["selection"]}"',
        "",
        "[colors.normal]",
        f'black = "{a[0]}"',
        f'red = "{a[1]}"',
        f'green = "{a[2]}"',
        f'yellow = "{a[3]}"',
        f'blue = "{a[4]}"',
        f'magenta = "{a[5]}"',
        f'cyan = "{a[6]}"',
        f'white = "{a[7]}"',
        "",
        "[colors.bright]",
        f'black = "{a[8]}"',
        f'red = "{a[9]}"',
        f'green = "{a[10]}"',
        f'yellow = "{a[11]}"',
        f'blue = "{a[12]}"',
        f'magenta = "{a[13]}"',
        f'cyan = "{a[14]}"',
        f'white = "{a[15]}"',
    ]
    if fonts.get("monoFamily"):
        fam = json.dumps(fonts["monoFamily"])
        lines.extend(["", "[font.normal]", f"family = {fam}"])
    return "\n".join(lines) + "\n"


def _render_foot(palette, fonts):
    r = palette["role"]
    a = palette["ansi"]
    s = lambda hx: hx.lstrip("#")
    lines = [
        "[colors]",
        f"background={s(r['bg'])}",
        f"foreground={s(r['fg'])}",
        f"cursor={s(r['onAccent'])} {s(r['accent'])}",
        f"selection-background={s(r['selection'])}",
        f"selection-foreground={s(r['fg'])}",
    ]
    for i in range(8):
        lines.append(f"regular{i}={s(a[i])}")
    for i in range(8):
        lines.append(f"bright{i}={s(a[8 + i])}")
    if fonts.get("monoFamily"):
        lines.extend(["", "[main]", f"font={fonts['monoFamily']}:size={fonts.get('monoPt', 10)}"])
    return "\n".join(lines) + "\n"


def _render_wezterm(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    ansi_list = ", ".join(f'"{c}"' for c in a[:8])
    bright_list = ", ".join(f'"{c}"' for c in a[8:16])
    return "\n".join([
        "[colors]",
        f'foreground = "{r["fg"]}"',
        f'background = "{r["bg"]}"',
        f'cursor_bg = "{r["accent"]}"',
        f'cursor_fg = "{r["onAccent"]}"',
        f'cursor_border = "{r["accent"]}"',
        f'selection_fg = "{r["fg"]}"',
        f'selection_bg = "{r["selection"]}"',
        f"ansi = [{ansi_list}]",
        f"brights = [{bright_list}]",
        "",
    ])


def _render_neovim_colors(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    dark = _palette_is_dark(palette)
    bg_mode = "dark" if dark else "light"
    lines = [
        f'vim.o.background = "{bg_mode}"',
        'vim.g.colors_name = "kuwai"',
        "vim.cmd('highlight clear')",
        "local s = vim.api.nvim_set_hl",
        f's(0, "Normal", {{ fg = "{r["fg"]}", bg = "{r["bg"]}" }})',
        f's(0, "NormalFloat", {{ fg = "{r["fg"]}", bg = "{r["surface"]}" }})',
        f's(0, "FloatBorder", {{ fg = "{r["border"]}", bg = "{r["surface"]}" }})',
        f's(0, "CursorLine", {{ bg = "{r["surface"]}" }})',
        f's(0, "Visual", {{ bg = "{r["selection"]}" }})',
        f's(0, "LineNr", {{ fg = "{r["fgDim"]}" }})',
        f's(0, "CursorLineNr", {{ fg = "{r["accent"]}", bold = true }})',
        f's(0, "StatusLine", {{ fg = "{r["fg"]}", bg = "{r["surface"]}" }})',
        f's(0, "StatusLineNC", {{ fg = "{r["fgDim"]}", bg = "{r["bg"]}" }})',
        f's(0, "VertSplit", {{ fg = "{r["border"]}" }})',
        f's(0, "WinSeparator", {{ fg = "{r["border"]}" }})',
        f's(0, "Search", {{ fg = "{r["onAccent"]}", bg = "{r["accent"]}" }})',
        f's(0, "Pmenu", {{ fg = "{r["fg"]}", bg = "{r["surface"]}" }})',
        f's(0, "PmenuSel", {{ fg = "{r["onAccent"]}", bg = "{r["accent"]}" }})',
        f's(0, "Comment", {{ fg = "{r["fgDim"]}", italic = true }})',
        f's(0, "String", {{ fg = "{a[2]}" }})',
        f's(0, "Number", {{ fg = "{a[3]}" }})',
        f's(0, "Keyword", {{ fg = "{a[5]}" }})',
        f's(0, "Function", {{ fg = "{a[4]}" }})',
        f's(0, "Type", {{ fg = "{a[6]}" }})',
        f's(0, "Identifier", {{ fg = "{r["fg"]}" }})',
        f's(0, "Constant", {{ fg = "{a[3]}" }})',
        f's(0, "DiagnosticError", {{ fg = "{a[1]}" }})',
        f's(0, "DiagnosticWarn", {{ fg = "{a[3]}" }})',
        f's(0, "DiagnosticInfo", {{ fg = "{a[4]}" }})',
        f's(0, "DiagnosticHint", {{ fg = "{a[6]}" }})',
        f's(0, "DiffAdd", {{ fg = "{a[2]}" }})',
        f's(0, "DiffChange", {{ fg = "{a[4]}" }})',
        f's(0, "DiffDelete", {{ fg = "{a[1]}" }})',
    ]
    for i, c in enumerate(a[:16]):
        lines.append(f'vim.g.terminal_color_{i} = "{c}"')
    return "\n".join(lines) + "\n"


def _render_neovim_plugin(colors_path):
    target = json.dumps(str(colors_path))
    return "\n".join([
        'if vim.g.loaded_kuwai_look then return end',
        'vim.g.loaded_kuwai_look = 1',
        f'local target = {target}',
        'local function apply()',
        '  if vim.fn.filereadable(target) == 1 then',
        '    pcall(vim.cmd.colorscheme, "kuwai")',
        '  end',
        'end',
        'apply()',
        'local uv = vim.uv or vim.loop',
        'if uv and uv.new_fs_event then',
        '  local watcher = uv.new_fs_event()',
        '  if watcher then',
        '    local dir = vim.fn.fnamemodify(target, ":h")',
        '    local base = vim.fn.fnamemodify(target, ":t")',
        '    watcher:start(dir, {}, vim.schedule_wrap(function(err, fname)',
        '      if not err and (not fname or fname == base) then apply() end',
        '    end))',
        '    vim.api.nvim_create_autocmd("VimLeavePre", { callback = function() pcall(watcher.stop, watcher) end })',
        '  end',
        'end',
        "",
    ])


def _render_helix(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    return "\n".join([
        f'"ui.background" = {{ bg = "{r["bg"]}" }}',
        f'"ui.text" = "{r["fg"]}"',
        f'"ui.text.focus" = {{ fg = "{r["accent"]}", modifiers = ["bold"] }}',
        f'"ui.cursor" = {{ fg = "{r["onAccent"]}", bg = "{r["accent"]}" }}',
        f'"ui.selection" = {{ bg = "{r["selection"]}" }}',
        f'"ui.linenr" = "{r["fgDim"]}"',
        f'"ui.linenr.selected" = "{r["accent"]}"',
        f'"ui.statusline" = {{ fg = "{r["fg"]}", bg = "{r["surface"]}" }}',
        f'"ui.statusline.inactive" = {{ fg = "{r["fgDim"]}", bg = "{r["bg"]}" }}',
        f'"ui.popup" = {{ fg = "{r["fg"]}", bg = "{r["surface"]}" }}',
        f'"ui.window" = {{ fg = "{r["border"]}" }}',
        f'"ui.menu" = {{ fg = "{r["fg"]}", bg = "{r["surface"]}" }}',
        f'"ui.menu.selected" = {{ fg = "{r["onAccent"]}", bg = "{r["accent"]}" }}',
        f'"comment" = {{ fg = "{r["fgDim"]}", modifiers = ["italic"] }}',
        f'"keyword" = "{a[5]}"',
        f'"function" = "{a[4]}"',
        f'"string" = "{a[2]}"',
        f'"constant" = "{a[3]}"',
        f'"type" = "{a[6]}"',
        f'"variable" = "{r["fg"]}"',
        f'"error" = "{a[1]}"',
        f'"warning" = "{a[3]}"',
        f'"info" = "{a[4]}"',
        f'"hint" = "{a[6]}"',
        f'"diff.plus" = "{a[2]}"',
        f'"diff.delta" = "{a[4]}"',
        f'"diff.minus" = "{a[1]}"',
        "",
    ])


def _render_zed(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    dark = _palette_is_dark(palette)
    doc = {
        "$schema": "https://zed.dev/schema/themes/v0.2.0.json",
        "name": "Kuwai",
        "author": "kuwai",
        "themes": [
            {
                "name": "Kuwai",
                "appearance": "dark" if dark else "light",
                "style": {
                    "background": r["bg"],
                    "surface.background": r["surface"],
                    "elevated_surface.background": r["surface"],
                    "editor.background": r["bg"],
                    "editor.foreground": r["fg"],
                    "editor.gutter.background": r["bg"],
                    "editor.active_line.background": r["surface"],
                    "editor.line_number": r["fgDim"],
                    "editor.active_line_number": r["accent"],
                    "border": r["border"],
                    "border.focused": r["accent"],
                    "text": r["fg"],
                    "text.muted": r["fgDim"],
                    "text.accent": r["accent"],
                    "panel.background": r["surface"],
                    "status_bar.background": r["surface"],
                    "title_bar.background": r["surface"],
                    "tab_bar.background": r["surface"],
                    "tab.active_background": r["bg"],
                    "tab.inactive_background": r["surface"],
                    "terminal.background": r["bg"],
                    "terminal.foreground": r["fg"],
                    "terminal.ansi.black": a[0],
                    "terminal.ansi.red": a[1],
                    "terminal.ansi.green": a[2],
                    "terminal.ansi.yellow": a[3],
                    "terminal.ansi.blue": a[4],
                    "terminal.ansi.magenta": a[5],
                    "terminal.ansi.cyan": a[6],
                    "terminal.ansi.white": a[7],
                    "terminal.ansi.bright_black": a[8],
                    "terminal.ansi.bright_red": a[9],
                    "terminal.ansi.bright_green": a[10],
                    "terminal.ansi.bright_yellow": a[11],
                    "terminal.ansi.bright_blue": a[12],
                    "terminal.ansi.bright_magenta": a[13],
                    "terminal.ansi.bright_cyan": a[14],
                    "terminal.ansi.bright_white": a[15],
                    "syntax": {
                        "comment": {"color": r["fgDim"], "font_style": "italic"},
                        "keyword": {"color": a[5]},
                        "function": {"color": a[4]},
                        "string": {"color": a[2]},
                        "number": {"color": a[3]},
                        "type": {"color": a[6]},
                        "variable": {"color": r["fg"]},
                    },
                },
            }
        ],
    }
    return json.dumps(doc, indent=2) + "\n"


def _render_vscode_theme(palette):
    r = palette["role"]
    a = palette["ansi"]
    dark = _palette_is_dark(palette)
    doc = {
        "name": "Kuwai",
        "type": "dark" if dark else "light",
        "colors": {
            "editor.background": r["bg"],
            "editor.foreground": r["fg"],
            "editor.selectionBackground": r["selection"],
            "editor.lineHighlightBackground": r["surface"],
            "editorCursor.foreground": r["accent"],
            "editorLineNumber.foreground": r["fgDim"],
            "editorLineNumber.activeForeground": r["accent"],
            "sideBar.background": r["surface"],
            "sideBar.foreground": r["fg"],
            "activityBar.background": r["surface"],
            "activityBar.foreground": r["fg"],
            "statusBar.background": r["surface"],
            "statusBar.foreground": r["fg"],
            "titleBar.activeBackground": r["surface"],
            "titleBar.activeForeground": r["fg"],
            "panel.background": r["bg"],
            "panel.border": r["border"],
            "focusBorder": r["accent"],
            "button.background": r["accent"],
            "button.foreground": r["onAccent"],
            "terminal.background": r["bg"],
            "terminal.foreground": r["fg"],
            "terminal.ansiBlack": a[0],
            "terminal.ansiRed": a[1],
            "terminal.ansiGreen": a[2],
            "terminal.ansiYellow": a[3],
            "terminal.ansiBlue": a[4],
            "terminal.ansiMagenta": a[5],
            "terminal.ansiCyan": a[6],
            "terminal.ansiWhite": a[7],
            "terminal.ansiBrightBlack": a[8],
            "terminal.ansiBrightRed": a[9],
            "terminal.ansiBrightGreen": a[10],
            "terminal.ansiBrightYellow": a[11],
            "terminal.ansiBrightBlue": a[12],
            "terminal.ansiBrightMagenta": a[13],
            "terminal.ansiBrightCyan": a[14],
            "terminal.ansiBrightWhite": a[15],
        },
        "tokenColors": [
            {"scope": ["comment"], "settings": {"foreground": r["fgDim"], "fontStyle": "italic"}},
            {"scope": ["keyword", "storage"], "settings": {"foreground": a[5]}},
            {"scope": ["entity.name.function", "support.function"], "settings": {"foreground": a[4]}},
            {"scope": ["string"], "settings": {"foreground": a[2]}},
            {"scope": ["constant.numeric", "constant.language"], "settings": {"foreground": a[3]}},
            {"scope": ["entity.name.type", "support.type"], "settings": {"foreground": a[6]}},
            {"scope": ["invalid"], "settings": {"foreground": a[1]}},
        ],
    }
    return json.dumps(doc, indent=2) + "\n"


def _render_vscode_package(theme_json, dark):
    digest = hashlib.sha256(theme_json.encode("utf-8")).hexdigest()[:8]
    doc = {
        "name": "kuwai-theme",
        "displayName": "Kuwai",
        "description": "Kuwai synced color theme",
        "publisher": "local",
        "version": f"1.0.{int(digest, 16) % 1000000}",
        "engines": {"vscode": "^1.70.0"},
        "categories": ["Themes"],
        "contributes": {
            "themes": [
                {
                    "label": "Kuwai",
                    "uiTheme": "vs-dark" if dark else "vs",
                    "path": "./themes/kuwai-color-theme.json",
                    "_watch": True,
                }
            ]
        },
    }
    return json.dumps(doc, indent=2) + "\n"


def _render_btop(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    return "\n".join([
        f'theme[main_bg]="{r["bg"]}"',
        f'theme[main_fg]="{r["fg"]}"',
        f'theme[title]="{r["fg"]}"',
        f'theme[hi_fg]="{r["accent"]}"',
        f'theme[selected_bg]="{r["selection"]}"',
        f'theme[selected_fg]="{r["fg"]}"',
        f'theme[inactive_fg]="{r["fgDim"]}"',
        f'theme[graph_text]="{r["fg"]}"',
        f'theme[meter_bg]="{r["surface"]}"',
        f'theme[proc_misc]="{r["fgDim"]}"',
        f'theme[cpu_box]="{a[5]}"',
        f'theme[mem_box]="{a[2]}"',
        f'theme[net_box]="{a[1]}"',
        f'theme[proc_box]="{r["accent"]}"',
        f'theme[div_line]="{r["border"]}"',
        f'theme[temp_start]="{a[2]}"',
        f'theme[temp_mid]="{a[3]}"',
        f'theme[temp_end]="{a[1]}"',
        f'theme[cpu_start]="{a[6]}"',
        f'theme[cpu_mid]="{a[4]}"',
        f'theme[cpu_end]="{a[5]}"',
        f'theme[free_start]="{a[5]}"',
        f'theme[free_mid]="{a[4]}"',
        f'theme[free_end]="{a[6]}"',
        f'theme[cached_start]="{a[4]}"',
        f'theme[cached_mid]="{a[6]}"',
        f'theme[cached_end]="{a[5]}"',
        f'theme[available_start]="{a[3]}"',
        f'theme[available_mid]="{a[1]}"',
        f'theme[available_end]="{a[1]}"',
        f'theme[used_start]="{a[2]}"',
        f'theme[used_mid]="{a[6]}"',
        f'theme[used_end]="{a[4]}"',
        f'theme[download_start]="{a[6]}"',
        f'theme[download_mid]="{a[4]}"',
        f'theme[download_end]="{a[5]}"',
        f'theme[upload_start]="{a[2]}"',
        f'theme[upload_mid]="{a[3]}"',
        f'theme[upload_end]="{a[1]}"',
        "",
    ])


def _render_tmux(palette, _fonts):
    r = palette["role"]
    return "\n".join([
        f'set -g status-style "bg={r["surface"]},fg={r["fg"]}"',
        f'set -g message-style "bg={r["accent"]},fg={r["onAccent"]}"',
        f'set -g mode-style "bg={r["selection"]},fg={r["fg"]}"',
        f'set -g pane-border-style "fg={r["border"]}"',
        f'set -g pane-active-border-style "fg={r["accent"]}"',
        f'set -g window-status-current-style "bg={r["accent"]},fg={r["onAccent"]},bold"',
        f'set -g window-status-style "bg={r["surface"]},fg={r["fgDim"]}"',
        "",
    ])


def _render_zellij(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    return "\n".join([
        "themes {",
        "    kuwai {",
        f'        fg "{r["fg"]}"',
        f'        bg "{r["bg"]}"',
        f'        black "{a[0]}"',
        f'        red "{a[1]}"',
        f'        green "{a[2]}"',
        f'        yellow "{a[3]}"',
        f'        blue "{a[4]}"',
        f'        magenta "{a[5]}"',
        f'        cyan "{a[6]}"',
        f'        white "{a[7]}"',
        f'        orange "{a[3]}"',
        "    }",
        "}",
        "",
    ])


def _render_yazi(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    return "\n".join([
        "[mgr]",
        f'cwd = {{ fg = "{r["accent"]}" }}',
        f'hovered = {{ fg = "{r["onAccent"]}", bg = "{r["accent"]}" }}',
        f'preview_hovered = {{ underline = true }}',
        f'find_keyword = {{ fg = "{a[3]}", bold = true }}',
        f'marker_selected = {{ fg = "{a[2]}", bg = "{a[2]}" }}',
        f'border_style = {{ fg = "{r["border"]}" }}',
        "",
        "[status]",
        f'overall = {{ fg = "{r["fg"]}", bg = "{r["surface"]}" }}',
        f'mode_normal = {{ fg = "{r["onAccent"]}", bg = "{r["accent"]}", bold = true }}',
        f'mode_select = {{ fg = "{r["onAccent"]}", bg = "{a[2]}", bold = true }}',
        "",
    ])


def _render_cava(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    return "\n".join([
        "[color]",
        f"background = '{r['bg']}'",
        f"foreground = '{r['accent']}'",
        "gradient = 1",
        f"gradient_color_1 = '{a[6]}'",
        f"gradient_color_2 = '{a[4]}'",
        f"gradient_color_3 = '{r['accent']}'",
        f"gradient_color_4 = '{a[5]}'",
        "",
    ])


def _render_fzf(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    spec = ",".join([
        f"bg:{r['bg']}",
        f"bg+:{r['surface']}",
        f"fg:{r['fg']}",
        f"fg+:{r['fg']}",
        f"hl:{r['accent']}",
        f"hl+:{r['accent']}",
        f"info:{a[6]}",
        f"prompt:{r['accent']}",
        f"pointer:{r['accent']}",
        f"marker:{a[2]}",
        f"spinner:{a[5]}",
        f"header:{r['fgDim']}",
        f"border:{r['border']}",
    ])
    return f"--color={spec}\n"


def _render_bat(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    return "\n".join([
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
        '<plist version="1.0"><dict>',
        '  <key>name</key><string>Kuwai</string>',
        '  <key>settings</key><array>',
        '    <dict><key>settings</key><dict>',
        f'      <key>background</key><string>{r["bg"]}</string>',
        f'      <key>foreground</key><string>{r["fg"]}</string>',
        f'      <key>caret</key><string>{r["accent"]}</string>',
        f'      <key>selection</key><string>{r["selection"]}</string>',
        f'      <key>lineHighlight</key><string>{r["surface"]}</string>',
        '    </dict></dict>',
        f'    <dict><key>scope</key><string>comment</string><key>settings</key><dict><key>foreground</key><string>{r["fgDim"]}</string></dict></dict>',
        f'    <dict><key>scope</key><string>string</string><key>settings</key><dict><key>foreground</key><string>{a[2]}</string></dict></dict>',
        f'    <dict><key>scope</key><string>keyword</string><key>settings</key><dict><key>foreground</key><string>{a[5]}</string></dict></dict>',
        f'    <dict><key>scope</key><string>entity.name.function</string><key>settings</key><dict><key>foreground</key><string>{a[4]}</string></dict></dict>',
        f'    <dict><key>scope</key><string>constant.numeric</string><key>settings</key><dict><key>foreground</key><string>{a[3]}</string></dict></dict>',
        f'    <dict><key>scope</key><string>entity.name.type</string><key>settings</key><dict><key>foreground</key><string>{a[6]}</string></dict></dict>',
        '  </array>',
        '</dict></plist>',
        "",
    ])


def _render_delta(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    dark = _palette_is_dark(palette)
    plus_bg = mix(r["bg"], a[2], 0.16)
    minus_bg = mix(r["bg"], a[1], 0.16)
    return "\n".join([
        "[delta]",
        f"    dark = {'true' if dark else 'false'}",
        f"    light = {'false' if dark else 'true'}",
        f'    plus-style = "syntax {plus_bg}"',
        f'    minus-style = "syntax {minus_bg}"',
        f'    hunk-header-style = "file line-number syntax"',
        f'    hunk-header-decoration-style = "{r["border"]} box"',
        f'    file-style = "{r["accent"]} bold"',
        f'    file-decoration-style = "{r["border"]} ul"',
        "",
    ])


def _render_lazygit(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    return "\n".join([
        "gui:",
        "  theme:",
        "    activeBorderColor:",
        f'      - "{r["accent"]}"',
        "      - bold",
        "    inactiveBorderColor:",
        f'      - "{r["border"]}"',
        "    selectedLineBgColor:",
        f'      - "{r["selection"]}"',
        "    defaultFgColor:",
        f'      - "{r["fg"]}"',
        "    searchingActiveBorderColor:",
        f'      - "{a[3]}"',
        "",
    ])


def _render_starship(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    return "\n".join([
        'palette = "kuwai"',
        "",
        "[palettes.kuwai]",
        f'bg = "{r["bg"]}"',
        f'surface = "{r["surface"]}"',
        f'fg = "{r["fg"]}"',
        f'muted = "{r["fgDim"]}"',
        f'accent = "{r["accent"]}"',
        f'red = "{a[1]}"',
        f'green = "{a[2]}"',
        f'yellow = "{a[3]}"',
        f'blue = "{a[4]}"',
        f'magenta = "{a[5]}"',
        f'cyan = "{a[6]}"',
        "",
    ])


def _render_fish(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    s = lambda hx: hx.lstrip("#")
    fzf_opt = _render_fzf(palette, _fonts).strip()
    return "\n".join([
        f"set -g fish_color_normal {s(r['fg'])}",
        f"set -g fish_color_command {s(a[4])}",
        f"set -g fish_color_keyword {s(a[5])}",
        f"set -g fish_color_quote {s(a[2])}",
        f"set -g fish_color_redirection {s(a[6])}",
        f"set -g fish_color_end {s(a[3])}",
        f"set -g fish_color_error {s(a[1])}",
        f"set -g fish_color_param {s(r['fg'])}",
        f"set -g fish_color_comment {s(r['fgDim'])}",
        f"set -g fish_color_selection --background={s(r['selection'])}",
        f"set -g fish_color_autosuggestion {s(r['fgDim'])}",
        f"set -g fish_color_operator {s(r['accent'])}",
        f"set -gx FZF_DEFAULT_OPTS {json.dumps(fzf_opt)}",
        "",
    ])


def _render_zsh(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    fzf_opt = _render_fzf(palette, _fonts).strip()
    return "\n".join([
        f'export FZF_DEFAULT_OPTS={json.dumps(fzf_opt)}',
        'typeset -gA ZSH_HIGHLIGHT_STYLES 2>/dev/null || true',
        f'ZSH_HIGHLIGHT_STYLES[command]="fg={a[4]}"',
        f'ZSH_HIGHLIGHT_STYLES[builtin]="fg={a[4]}"',
        f'ZSH_HIGHLIGHT_STYLES[reserved-word]="fg={a[5]}"',
        f'ZSH_HIGHLIGHT_STYLES[single-quoted-argument]="fg={a[2]}"',
        f'ZSH_HIGHLIGHT_STYLES[double-quoted-argument]="fg={a[2]}"',
        f'ZSH_HIGHLIGHT_STYLES[comment]="fg={r["fgDim"]}"',
        f'ZSH_HIGHLIGHT_STYLES[unknown-token]="fg={a[1]}"',
        "",
    ])


def _render_claude(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    dark = _palette_is_dark(palette)
    doc = {
        "name": "Kuwai",
        "base": "dark" if dark else "light",
        "overrides": {
            "claude": r["accent"],
            "claudeShimmer": mix(r["accent"], r["fg"], 0.35),
            "text": r["fg"],
            "inverseText": r["bg"],
            "inactive": r["fgDim"],
            "subtle": r["fgDim"],
            "suggestion": a[6],
            "permission": a[4],
            "remember": a[3],
            "success": a[2],
            "error": a[1],
            "warning": a[3],
            "merged": a[5],
            "promptBorder": r["accent"],
            "planMode": a[6],
            "autoAccept": a[3],
            "bashBorder": a[11],
            "ide": a[14],
            "diffAdded": mix(r["bg"], a[2], 0.15),
            "diffRemoved": mix(r["bg"], a[1], 0.15),
            "userMessageBackground": r["surface"],
            "selectionBg": r["selection"],
            "rate_limit_fill": r["accent"],
            "rate_limit_empty": r["surface"],
        },
    }
    return json.dumps(doc, indent=2) + "\n"


def _render_t3code(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    dark = _palette_is_dark(palette)
    doc = {
        "name": "Kuwai",
        "appearance": "dark" if dark else "light",
        "canvas": r["bg"],
        "accent": r["accent"],
        "colors": {
            "chrome": r["bg"],
            "toolbar": r["bg"],
            "toolbarForeground": r["fg"],
            "toolbarBorder": r["border"],
            "toolbarControl": r["bg"],
            "toolbarControlForeground": r["fg"],
            "toolbarControlHover": r["surface"],
            "text": r["fg"],
            "border": r["border"],
            "input": r["border"],
            "focus": r["accent"],
            "surface": r["bg"],
            "surfaceRaised": r["surface"],
            "surfaceOverlay": r["bg"],
            "secondary": r["surface"],
            "secondaryForeground": r["fg"],
            "messageSurface": r["surface"],
            "messageForeground": r["fg"],
            "messageActionHover": r["selection"],
            "sidebar": r["bg"],
            "sidebarForeground": r["fg"],
            "sidebarBorder": r["border"],
            "sidebarControlSurface": r["surface"],
            "sidebarRowHover": r["surface"],
            "sidebarRowActive": r["selection"],
            "sidebarRowSelected": r["selection"],
            "error": a[1],
            "warning": a[3],
            "codeBackground": r["surface"],
            "codeForeground": r["fg"],
            "terminalBackground": r["bg"],
            "terminalForeground": r["fg"],
            "terminalCursor": r["accent"],
            "terminalSelection": r["selection"],
            "terminalScrollbar": r["border"],
            "terminalScrollbarHover": r["fgDim"],
        },
    }
    return json.dumps(doc, indent=2) + "\n"


def _render_obsidian_css(palette):
    r = palette["role"]
    a = palette["ansi"]
    return "\n".join([
        ".theme-dark, .theme-light {",
        f"  --background-primary: {r['bg']};",
        f"  --background-primary-alt: {r['surface']};",
        f"  --background-secondary: {r['surface']};",
        f"  --background-secondary-alt: {r['bg']};",
        f"  --text-normal: {r['fg']};",
        f"  --text-muted: {r['fgDim']};",
        f"  --text-faint: {r['fgDim']};",
        f"  --text-selection: {r['selection']};",
        f"  --background-modifier-border: {r['border']};",
        f"  --text-accent: {r['accent']};",
        f"  --text-accent-hover: {r['accent']};",
        f"  --interactive-accent: {r['accent']};",
        f"  --interactive-accent-hover: {r['accent']};",
        f"  --text-title-h1: {a[1]};",
        f"  --text-title-h2: {a[2]};",
        f"  --text-title-h3: {a[3]};",
        f"  --text-title-h4: {a[4]};",
        f"  --text-title-h5: {a[5]};",
        f"  --text-title-h6: {a[6]};",
        f"  --code-normal: {a[6]};",
        f"  --text-error: {a[1]};",
        f"  --text-success: {a[2]};",
        "}",
        "",
    ])


def _render_obsidian_manifest():
    return json.dumps({
        "name": "Kuwai",
        "version": "1.0.0",
        "minAppVersion": "0.16.0",
        "description": "Synced Kuwai desktop palette",
        "author": "kuwai",
    }, indent=2) + "\n"


def _render_vesktop(palette, _fonts):
    r = palette["role"]
    a = palette["ansi"]
    return "\n".join([
        "/**",
        " * @name Kuwai",
        " * @description Synced Kuwai desktop palette",
        " * @version 1.0.0",
        " */",
        ":root {",
        f"  --background-primary: {r['bg']};",
        f"  --background-secondary: {r['surface']};",
        f"  --background-tertiary: {r['bg']};",
        f"  --background-floating: {r['surface']};",
        f"  --text-normal: {r['fg']};",
        f"  --text-muted: {r['fgDim']};",
        f"  --brand-experiment: {r['accent']};",
        f"  --brand-500: {r['accent']};",
        f"  --status-danger: {a[1]};",
        f"  --status-positive: {a[2]};",
        f"  --status-warning: {a[3]};",
        "}",
        "",
    ])


def _render_spicetify(palette, _fonts):
    r = palette["role"]
    s = lambda hx: hx.lstrip("#")
    return "\n".join([
        "[kuwai]",
        f"text               = {s(r['fg'])}",
        f"subtext            = {s(r['fgDim'])}",
        f"main               = {s(r['bg'])}",
        f"sidebar            = {s(r['surface'])}",
        f"player             = {s(r['surface'])}",
        f"card               = {s(r['surface'])}",
        f"shadow             = {s(r['bg'])}",
        f"selected-row       = {s(r['selection'])}",
        f"button             = {s(r['accent'])}",
        f"button-active      = {s(r['accent'])}",
        f"button-disabled    = {s(r['border'])}",
        f"tab-active         = {s(r['surface'])}",
        f"notification       = {s(r['accent'])}",
        f"notification-error = {s(palette['ansi'][1])}",
        f"misc               = {s(r['border'])}",
        "",
    ])


def _add_include_line(path, line, position, already_patterns, allowed_roots):
    target = Path(path)
    if target.is_symlink() or not _within_roots(target, allowed_roots):
        return {"path": str(target), "added": False, "skipped": "unsafe"}, False
    if not target.exists():
        _atomic_write_if_changed(target, line + "\n", allowed_roots=allowed_roots)
        return {"path": str(target), "existed": False, "added": True, "line": line, "inserted": line + "\n", "position": position}, True
    try:
        raw = target.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return {"path": str(target), "existed": True, "added": False, "skipped": "unreadable"}, False
    if line in raw.splitlines() or any(pat in raw for pat in already_patterns):
        return {"path": str(target), "existed": True, "added": False, "line": line, "already": True}, False
    if position == "top":
        inserted = line + "\n"
        updated = inserted + raw
    elif position == "after_section_main":
        m = re.search(r"^\[main\]\s*\n", raw, re.M)
        if m:
            inserted = line + "\n"
            updated = raw[:m.end()] + inserted + raw[m.end():]
        else:
            inserted = line + "\n"
            updated = inserted + raw
    elif position == "after_section_general":
        m = re.search(r"^\[general\]\s*\n", raw, re.M)
        if m:
            inserted = line + "\n"
            updated = raw[:m.end()] + inserted + raw[m.end():]
        else:
            inserted = line + "\n"
            updated = inserted + raw
    else:
        if not raw or raw.endswith("\n"):
            inserted = line + "\n"
        else:
            inserted = "\n" + line
        updated = raw + inserted
    _atomic_write_if_changed(target, updated, allowed_roots=allowed_roots)
    return {"path": str(target), "existed": True, "added": True, "line": line, "inserted": inserted, "position": position}, True


def _remove_include_line(rec, allowed_roots):
    if not isinstance(rec, dict) or not rec.get("added"):
        return False
    target = Path(rec["path"])
    if target.is_symlink() or not target.is_file() or not _within_roots(target, allowed_roots):
        return False
    try:
        cur = target.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return False
    line = rec.get("line", "")
    inserted = rec.get("inserted", line + "\n")
    pos = rec.get("position", "bottom")
    if not rec.get("existed") and cur == inserted:
        return _remove_if_exists(target, allowed_roots=allowed_roots)
    if pos == "bottom" and inserted and cur.endswith(inserted):
        restored = cur[:-len(inserted)]
    elif pos == "top" and inserted and cur.startswith(inserted):
        restored = cur[len(inserted):]
    elif inserted and inserted in cur:
        restored = cur.replace(inserted, "", 1)
    else:
        kept = [ln for ln in cur.splitlines(keepends=True) if ln.rstrip("\r\n") != line]
        restored = "".join(kept)
    if not rec.get("existed") and restored == "":
        return _remove_if_exists(target, allowed_roots=allowed_roots)
    if restored == cur:
        return False
    return _atomic_write_if_changed(target, restored, allowed_roots=allowed_roots)


def _obsidian_vaults(ctx):
    cfg = ctx.config_home / "obsidian" / "obsidian.json"
    if not cfg.is_file():
        return []
    try:
        doc = json.loads(cfg.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    vaults = doc.get("vaults")
    if not isinstance(vaults, dict):
        return []
    out = []
    for info in vaults.values():
        if not isinstance(info, dict):
            continue
        raw_path = info.get("path")
        if not isinstance(raw_path, str) or not raw_path:
            continue
        vp = Path(raw_path)
        if (vp / ".obsidian").is_dir() and _within_roots(vp, ctx.allowed_roots()):
            out.append(vp)
    return out


def _vscode_targets(ctx):
    candidates = [
        ("code", ctx.config_home / "Code", ctx.home / ".vscode" / "extensions"),
        ("cursor", ctx.config_home / "Cursor", ctx.home / ".cursor" / "extensions"),
        ("codium", ctx.config_home / "VSCodium", ctx.home / ".vscode-oss" / "extensions"),
    ]
    out = []
    for cmd, cfg_dir, ext_base in candidates:
        if ctx.which(cmd) or cfg_dir.is_dir() or ext_base.is_dir():
            out.append((cmd, ext_base / "local.kuwai-theme"))
    return out


def _vesktop_dirs(ctx):
    dirs = []
    for name in ("vesktop", "Vencord"):
        d = ctx.config_home / name
        if d.is_dir():
            dirs.append(d / "themes")
    if not dirs and ctx.which("vesktop"):
        dirs.append(ctx.config_home / "vesktop" / "themes")
    return dirs


def _tmux_user_conf(ctx):
    xdg_conf = ctx.config_home / "tmux" / "tmux.conf"
    legacy = ctx.home / ".tmux.conf"
    if xdg_conf.is_file():
        return xdg_conf
    if legacy.is_file():
        return legacy
    return xdg_conf


def _zsh_user_rc(ctx):
    zdot = ctx.env.get("ZDOTDIR")
    if zdot and _within_roots(Path(zdot), ctx.allowed_roots()):
        return Path(zdot) / ".zshrc"
    return ctx.home / ".zshrc"


def _tmux_socket_exists(ctx):
    if ctx.env.get("TMUX"):
        return True
    uid = os.getuid()
    bases = [ctx.env.get("TMUX_TMPDIR"), "/tmp"]
    for base in bases:
        if not base:
            continue
        sock_dir = Path(base) / f"tmux-{uid}"
        if sock_dir.is_dir():
            try:
                if any(sock_dir.iterdir()):
                    return True
            except OSError:
                pass
    return False


def _gsettings_current_scheme(ctx):
    if not ctx.which("gsettings") or not ctx.env.get("DBUS_SESSION_BUS_ADDRESS"):
        return None
    try:
        r = subprocess.run(
            ["gsettings", "get", "org.gnome.desktop.interface", "color-scheme"],
            env=ctx.env,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=3,
        )
        if r.returncode == 0:
            return r.stdout.strip().strip("'")
    except (OSError, subprocess.TimeoutExpired):
        pass
    return None


def _gsettings_set_scheme(ctx, scheme):
    if not ctx.which("gsettings") or not ctx.env.get("DBUS_SESSION_BUS_ADDRESS"):
        return False
    cur = _gsettings_current_scheme(ctx)
    if cur == scheme:
        return False
    try:
        r = subprocess.run(
            ["gsettings", "set", "org.gnome.desktop.interface", "color-scheme", scheme],
            env=ctx.env,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=3,
        )
        return r.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def _merge_includes(prev_includes, new_includes):
    prev_by_path = {}
    for inc in prev_includes or ():
        if isinstance(inc, dict) and inc.get("path") and inc.get("added"):
            prev_by_path[inc["path"]] = inc
    out = []
    seen = set()
    for inc in new_includes or ():
        if not isinstance(inc, dict):
            continue
        p = inc.get("path", "")
        if not inc.get("added") and p in prev_by_path:
            out.append(prev_by_path[p])
        else:
            out.append(inc)
        if p:
            seen.add(p)
    for p, inc in prev_by_path.items():
        if p not in seen:
            out.append(inc)
    return out


def _apply_kitty(ctx, palette, fonts, receipt, apply_live, running):
    owned = ctx.apps_dir / "kitty.conf"
    roots = ctx.allowed_roots()
    content = render_kitty(palette)
    if fonts.get("monoFamily"):
        content += f"font_family {fonts['monoFamily']}\n"
    changed = _atomic_write_if_changed(owned, content, allowed_roots=roots)
    inc_line = f"include {owned}"
    inc_rec, inc_changed = _add_include_line(
        ctx.config_home / "kitty" / "kitty.conf",
        inc_line,
        "bottom",
        ("look/apps/kitty.conf",),
        roots,
    )
    changed = changed or inc_changed
    merged = _merge_includes(receipt.get("includes"), [inc_rec])
    new_rec = {"owned": [str(owned)], "includes": merged}
    if apply_live and changed:
        _signal_comm(running, ("kitty",), signal.SIGUSR1)
    return new_rec, changed


def _undo_kitty(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for inc in receipt.get("includes", []):
        changed = _remove_include_line(inc, roots) or changed
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    if apply_live and changed:
        _signal_comm(running, ("kitty",), signal.SIGUSR1)
    return changed


def _apply_ghostty(ctx, palette, fonts, receipt, apply_live, running):
    owned = ctx.apps_dir / "ghostty.conf"
    roots = ctx.allowed_roots()
    changed = _atomic_write_if_changed(owned, _render_ghostty(palette, fonts), allowed_roots=roots)
    inc_line = f"config-file = ?{owned}"
    inc_rec, inc_changed = _add_include_line(
        ctx.config_home / "ghostty" / "config",
        inc_line,
        "bottom",
        ("look/apps/ghostty.conf",),
        roots,
    )
    changed = changed or inc_changed
    if apply_live and changed:
        _signal_comm(running, ("ghostty",), signal.SIGUSR2)
    return {"owned": [str(owned)], "includes": _merge_includes(receipt.get("includes"), [inc_rec])}, changed


def _undo_ghostty(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for inc in receipt.get("includes", []):
        changed = _remove_include_line(inc, roots) or changed
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    if apply_live and changed:
        _signal_comm(running, ("ghostty",), signal.SIGUSR2)
    return changed


def _apply_alacritty(ctx, palette, fonts, receipt, apply_live, running):
    owned = ctx.apps_dir / "alacritty.toml"
    roots = ctx.allowed_roots()
    changed = _atomic_write_if_changed(owned, _render_alacritty(palette, fonts), allowed_roots=roots)
    user_conf = ctx.config_home / "alacritty" / "alacritty.toml"
    raw_user = user_conf.read_text(encoding="utf-8", errors="replace") if user_conf.is_file() else ""
    has_general = bool(re.search(r"^\[general\]\s*$", raw_user, re.M))
    has_import = bool(re.search(r"^\s*(?:general\.)?import\s*=", raw_user, re.M))
    if has_general and not has_import:
        inc_line = f"import = [{json.dumps(str(owned))}]"
        inc_rec, inc_changed = _add_include_line(
            user_conf, inc_line, "after_section_general", ("look/apps/alacritty.toml",), roots
        )
        changed = changed or inc_changed
    elif not has_general:
        inc_line = f"general.import = [{json.dumps(str(owned))}]"
        inc_rec, inc_changed = _add_include_line(
            user_conf, inc_line, "top", ("look/apps/alacritty.toml",), roots
        )
        changed = changed or inc_changed
    else:
        inc_line = f"import = [{json.dumps(str(owned))}]"
        inc_rec = {"path": str(user_conf), "existed": True, "added": False, "line": inc_line, "manual": True}
    if apply_live and changed and user_conf.is_file():
        try:
            os.utime(user_conf, None)
        except OSError:
            pass
    return {"owned": [str(owned)], "includes": _merge_includes(receipt.get("includes"), [inc_rec])}, changed


def _undo_alacritty(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for inc in receipt.get("includes", []):
        changed = _remove_include_line(inc, roots) or changed
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    user_conf = ctx.config_home / "alacritty" / "alacritty.toml"
    if apply_live and changed and user_conf.is_file():
        try:
            os.utime(user_conf, None)
        except OSError:
            pass
    return changed


def _apply_foot(ctx, palette, fonts, receipt, apply_live, running):
    owned = ctx.apps_dir / "foot.ini"
    roots = ctx.allowed_roots()
    changed = _atomic_write_if_changed(owned, _render_foot(palette, fonts), allowed_roots=roots)
    inc_line = f"include={owned}"
    inc_rec, inc_changed = _add_include_line(
        ctx.config_home / "foot" / "foot.ini",
        inc_line,
        "after_section_main",
        ("look/apps/foot.ini",),
        roots,
    )
    changed = changed or inc_changed
    if apply_live and changed:
        _push_foot_osc(running, palette)
    return {"owned": [str(owned)], "includes": _merge_includes(receipt.get("includes"), [inc_rec])}, changed


def _undo_foot(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for inc in receipt.get("includes", []):
        changed = _remove_include_line(inc, roots) or changed
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    return changed


def _apply_simple_dropin(path_fn, render_fn, sig_comms=None, sig_num=None):
    def _apply(ctx, palette, fonts, receipt, apply_live, running):
        roots = ctx.allowed_roots()
        target = path_fn(ctx)
        changed = _atomic_write_if_changed(target, render_fn(palette, fonts), allowed_roots=roots)
        if apply_live and changed and sig_comms and sig_num:
            _signal_comm(running, sig_comms, sig_num)
        return {"owned": [str(target)], "includes": []}, changed

    def _undo(ctx, receipt, apply_live, running):
        roots = ctx.allowed_roots()
        changed = False
        for p in receipt.get("owned", []):
            changed = _remove_if_exists(p, allowed_roots=roots) or changed
        if apply_live and changed and sig_comms and sig_num:
            _signal_comm(running, sig_comms, sig_num)
        return changed

    return _apply, _undo


def _apply_gtk(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    css = render_gtk_css(palette)
    owned = []
    includes = []
    changed = False
    for ver in ("gtk-3.0", "gtk-4.0"):
        d = ctx.config_home / ver
        kuwai_css = d / "kuwai.css"
        if _atomic_write_if_changed(kuwai_css, css, allowed_roots=roots):
            changed = True
        owned.append(str(kuwai_css))
        inc_rec, inc_changed = _add_include_line(
            d / "gtk.css",
            '@import url("kuwai.css");',
            "top",
            ("kuwai.css", "look/current/gtk.css"),
            roots,
        )
        includes.append(inc_rec)
        changed = changed or inc_changed
    prev_scheme = receipt.get("prevScheme")
    if apply_live:
        if prev_scheme is None:
            prev_scheme = _gsettings_current_scheme(ctx)
        want = "prefer-dark" if _palette_is_dark(palette) else "prefer-light"
        if _gsettings_set_scheme(ctx, want):
            changed = True
    return {"owned": owned, "includes": _merge_includes(receipt.get("includes"), includes), "prevScheme": prev_scheme}, changed


def _undo_gtk(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for inc in receipt.get("includes", []):
        changed = _remove_include_line(inc, roots) or changed
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    if apply_live and receipt.get("prevScheme"):
        if _gsettings_set_scheme(ctx, receipt["prevScheme"]):
            changed = True
    return changed


def _apply_qt(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    content = render_qtct(palette)
    owned = []
    changed = False
    for name in ("qt5ct", "qt6ct"):
        if ctx.which(name) or (ctx.config_home / name).is_dir():
            target = ctx.config_home / name / "colors" / "kuwai.conf"
            if _atomic_write_if_changed(target, content, allowed_roots=roots):
                changed = True
            owned.append(str(target))
    return {"owned": owned, "includes": []}, changed


def _undo_qt(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    return changed


def _apply_neovim(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    colors_file = ctx.config_home / "nvim" / "colors" / "kuwai.lua"
    plugin_file = ctx.config_home / "nvim" / "plugin" / "kuwai-look.lua"
    c1 = _atomic_write_if_changed(colors_file, _render_neovim_colors(palette, fonts), allowed_roots=roots)
    c2 = _atomic_write_if_changed(plugin_file, _render_neovim_plugin(colors_file), allowed_roots=roots)
    return {"owned": [str(colors_file), str(plugin_file)], "includes": []}, (c1 or c2)


def _undo_neovim(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    return changed


def _apply_vscode(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    dark = _palette_is_dark(palette)
    theme_json = _render_vscode_theme(palette)
    pkg_json = _render_vscode_package(theme_json, dark)
    owned = []
    ext_dirs = []
    changed = False
    for _cmd, ext_dir in _vscode_targets(ctx):
        t_path = ext_dir / "themes" / "kuwai-color-theme.json"
        p_path = ext_dir / "package.json"
        c1 = _atomic_write_if_changed(t_path, theme_json, allowed_roots=roots)
        c2 = _atomic_write_if_changed(p_path, pkg_json, allowed_roots=roots)
        changed = changed or c1 or c2
        owned.extend([str(t_path), str(p_path)])
        ext_dirs.append(str(ext_dir))
    return {"owned": owned, "extDirs": ext_dirs, "includes": []}, changed


def _undo_vscode(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    for d in receipt.get("extDirs", []):
        dp = Path(d)
        if dp.is_dir() and _within_roots(dp, roots):
            _prune_empty_dir(dp / "themes", dp.parent)
            _prune_empty_dir(dp, dp.parent)
    return changed


def _apply_tmux(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    owned = ctx.apps_dir / "tmux.conf"
    changed = _atomic_write_if_changed(owned, _render_tmux(palette, fonts), allowed_roots=roots)
    user_conf = _tmux_user_conf(ctx)
    inc_line = f"source-file -q {owned}"
    inc_rec, inc_changed = _add_include_line(user_conf, inc_line, "bottom", ("look/apps/tmux.conf",), roots)
    changed = changed or inc_changed
    if apply_live and changed and ctx.which("tmux") and _tmux_socket_exists(ctx):
        try:
            subprocess.run(
                ["tmux", "source-file", str(owned)],
                env=ctx.env,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                timeout=2,
            )
        except (OSError, subprocess.TimeoutExpired):
            pass
    return {"owned": [str(owned)], "includes": _merge_includes(receipt.get("includes"), [inc_rec])}, changed


def _undo_tmux(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for inc in receipt.get("includes", []):
        changed = _remove_include_line(inc, roots) or changed
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    return changed


def _apply_bat(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    target = ctx.config_home / "bat" / "themes" / "kuwai.tmTheme"
    changed = _atomic_write_if_changed(target, _render_bat(palette, fonts), allowed_roots=roots)
    if apply_live and changed and ctx.which("bat"):
        try:
            subprocess.Popen(
                ["bat", "cache", "--build"],
                env=ctx.env,
                start_new_session=True,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except OSError:
            pass
    return {"owned": [str(target)], "includes": []}, changed


def _undo_bat(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    return changed


def _apply_fish(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    target = ctx.config_home / "fish" / "conf.d" / "kuwai-look.fish"
    changed = _atomic_write_if_changed(target, _render_fish(palette, fonts), allowed_roots=roots)
    return {"owned": [str(target)], "includes": []}, changed


def _undo_fish(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    return changed


def _apply_zsh(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    owned = ctx.apps_dir / "zsh.zsh"
    changed = _atomic_write_if_changed(owned, _render_zsh(palette, fonts), allowed_roots=roots)
    inc_line = f'[ -r "{owned}" ] && source "{owned}"'
    inc_rec, inc_changed = _add_include_line(
        _zsh_user_rc(ctx),
        inc_line,
        "bottom",
        ("look/apps/zsh.zsh",),
        roots,
    )
    changed = changed or inc_changed
    return {"owned": [str(owned)], "includes": _merge_includes(receipt.get("includes"), [inc_rec])}, changed


def _undo_zsh(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for inc in receipt.get("includes", []):
        changed = _remove_include_line(inc, roots) or changed
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    return changed


def _apply_obsidian(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    css = _render_obsidian_css(palette)
    manifest = _render_obsidian_manifest()
    owned = []
    theme_dirs = []
    changed = False
    for vault in _obsidian_vaults(ctx):
        td = vault / ".obsidian" / "themes" / "Kuwai"
        c1 = _atomic_write_if_changed(td / "manifest.json", manifest, allowed_roots=roots)
        c2 = _atomic_write_if_changed(td / "theme.css", css, allowed_roots=roots)
        changed = changed or c1 or c2
        owned.extend([str(td / "manifest.json"), str(td / "theme.css")])
        theme_dirs.append(str(td))
    return {"owned": owned, "themeDirs": theme_dirs, "includes": []}, changed


def _undo_obsidian(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    for d in receipt.get("themeDirs", []):
        dp = Path(d)
        if dp.is_dir() and _within_roots(dp, roots):
            _prune_empty_dir(dp, dp.parent)
    return changed


def _apply_vesktop(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    css = _render_vesktop(palette, fonts)
    owned = []
    changed = False
    for d in _vesktop_dirs(ctx):
        target = d / "kuwai.theme.css"
        if _atomic_write_if_changed(target, css, allowed_roots=roots):
            changed = True
        owned.append(str(target))
    return {"owned": owned, "includes": []}, changed


def _undo_vesktop(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    return changed


def _apply_portal_browser(ctx, palette, fonts, receipt, apply_live, running):
    prev_scheme = receipt.get("prevScheme")
    changed = False
    if apply_live:
        if prev_scheme is None:
            prev_scheme = _gsettings_current_scheme(ctx)
        want = "prefer-dark" if _palette_is_dark(palette) else "prefer-light"
        if _gsettings_set_scheme(ctx, want):
            changed = True
    return {"owned": [], "includes": [], "prevScheme": prev_scheme}, changed


def _undo_portal_browser(ctx, receipt, apply_live, running):
    if apply_live and receipt.get("prevScheme"):
        return _gsettings_set_scheme(ctx, receipt["prevScheme"])
    return False


def _apply_luciole(ctx, palette, fonts, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    target = ctx.config_home / "luciole" / "colors.toml"
    changed = _atomic_write_if_changed(target, render_luciole(palette), allowed_roots=roots)
    return {"owned": [str(target)], "includes": []}, changed


def _undo_luciole(ctx, receipt, apply_live, running):
    roots = ctx.allowed_roots()
    changed = False
    for p in receipt.get("owned", []):
        changed = _remove_if_exists(p, allowed_roots=roots) or changed
    return changed


@dataclass(frozen=True)
class AppSpec:
    id: str
    name: str
    category: str
    follows: tuple
    needs_restart: bool
    restart_note: str
    detect: object
    apply_fn: object
    undo_fn: object
    live_method: str


_wezterm_apply, _wezterm_undo = _apply_simple_dropin(
    lambda ctx: ctx.config_home / "wezterm" / "colors" / "kuwai.toml", _render_wezterm
)
_helix_apply, _helix_undo = _apply_simple_dropin(
    lambda ctx: ctx.config_home / "helix" / "themes" / "kuwai.toml", _render_helix, ("hx", "helix"), signal.SIGUSR1
)
_zed_apply, _zed_undo = _apply_simple_dropin(
    lambda ctx: ctx.config_home / "zed" / "themes" / "kuwai.json", _render_zed
)
_btop_apply, _btop_undo = _apply_simple_dropin(
    lambda ctx: ctx.config_home / "btop" / "themes" / "kuwai.theme", _render_btop, ("btop",), signal.SIGUSR2
)
_zellij_apply, _zellij_undo = _apply_simple_dropin(
    lambda ctx: ctx.config_home / "zellij" / "themes" / "kuwai.kdl", _render_zellij
)
_yazi_apply, _yazi_undo = _apply_simple_dropin(
    lambda ctx: ctx.config_home / "yazi" / "flavors" / "kuwai.yazi" / "flavor.toml", _render_yazi
)
_cava_apply, _cava_undo = _apply_simple_dropin(
    lambda ctx: ctx.config_home / "cava" / "themes" / "kuwai", _render_cava, ("cava",), signal.SIGUSR1
)
_fzf_apply, _fzf_undo = _apply_simple_dropin(
    lambda ctx: ctx.apps_dir / "fzf.opts", _render_fzf
)
_delta_apply, _delta_undo = _apply_simple_dropin(
    lambda ctx: ctx.config_home / "git" / "kuwai-delta.gitconfig", _render_delta
)
_lazygit_apply, _lazygit_undo = _apply_simple_dropin(
    lambda ctx: ctx.config_home / "lazygit" / "kuwai.yml", _render_lazygit
)
_starship_apply, _starship_undo = _apply_simple_dropin(
    lambda ctx: ctx.apps_dir / "starship.toml", _render_starship
)
_claude_apply, _claude_undo = _apply_simple_dropin(
    lambda ctx: Path(ctx.env.get("CLAUDE_CONFIG_DIR") or (ctx.home / ".claude")) / "themes" / "kuwai.json",
    _render_claude,
)
_t3code_apply, _t3code_undo = _apply_simple_dropin(
    lambda ctx: Path(ctx.env.get("T3CODE_HOME") or (ctx.home / ".t3")) / "userdata" / "themes" / "kuwai.json",
    _render_t3code,
)
_spicetify_apply, _spicetify_undo = _apply_simple_dropin(
    lambda ctx: ctx.config_home / "spicetify" / "Themes" / "kuwai" / "color.ini", _render_spicetify
)


REGISTRY = (
    AppSpec(
        id="kitty", name="Kitty", category="terminal",
        follows=("colors", "font", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("kitty") or (c.config_home / "kitty").is_dir()),
        apply_fn=_apply_kitty, undo_fn=_undo_kitty, live_method="signal:SIGUSR1",
    ),
    AppSpec(
        id="ghostty", name="Ghostty", category="terminal",
        follows=("colors", "font", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("ghostty") or (c.config_home / "ghostty").is_dir()),
        apply_fn=_apply_ghostty, undo_fn=_undo_ghostty, live_method="signal:SIGUSR2",
    ),
    AppSpec(
        id="alacritty", name="Alacritty", category="terminal",
        follows=("colors", "font", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("alacritty") or (c.config_home / "alacritty").is_dir()),
        apply_fn=_apply_alacritty, undo_fn=_undo_alacritty, live_method="watch:utime",
    ),
    AppSpec(
        id="foot", name="Foot", category="terminal",
        follows=("colors", "font", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("foot") or (c.config_home / "foot").is_dir()),
        apply_fn=_apply_foot, undo_fn=_undo_foot, live_method="osc:pty",
    ),
    AppSpec(
        id="wezterm", name="WezTerm", category="terminal",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("wezterm") or (c.config_home / "wezterm").is_dir()),
        apply_fn=_wezterm_apply, undo_fn=_wezterm_undo, live_method="watch",
    ),
    AppSpec(
        id="gtk", name="GTK apps", category="toolkit",
        follows=("colors", "font", "light/dark"), needs_restart=True,
        restart_note="Reopen GTK apps for full colour updates",
        detect=lambda c: bool(c.which("gsettings") or (c.config_home / "gtk-3.0").is_dir() or (c.config_home / "gtk-4.0").is_dir()),
        apply_fn=_apply_gtk, undo_fn=_undo_gtk, live_method="gsettings",
    ),
    AppSpec(
        id="qt", name="Qt apps", category="toolkit",
        follows=("colors", "font", "light/dark"), needs_restart=True,
        restart_note="Reopen Qt apps to apply new colors",
        detect=lambda c: bool(c.which("qt5ct") or c.which("qt6ct") or (c.config_home / "qt5ct").is_dir() or (c.config_home / "qt6ct").is_dir()),
        apply_fn=_apply_qt, undo_fn=_undo_qt, live_method="none",
    ),
    AppSpec(
        id="neovim", name="Neovim", category="editor",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("nvim") or (c.config_home / "nvim").is_dir()),
        apply_fn=_apply_neovim, undo_fn=_undo_neovim, live_method="watch:fs_event",
    ),
    AppSpec(
        id="helix", name="Helix", category="editor",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("hx") or c.which("helix") or (c.config_home / "helix").is_dir()),
        apply_fn=_helix_apply, undo_fn=_helix_undo, live_method="signal:SIGUSR1",
    ),
    AppSpec(
        id="zed", name="Zed", category="editor",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("zed") or c.which("zeditor") or (c.config_home / "zed").is_dir()),
        apply_fn=_zed_apply, undo_fn=_zed_undo, live_method="watch",
    ),
    AppSpec(
        id="vscode", name="VS Code & Cursor", category="editor",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(_vscode_targets(c)),
        apply_fn=_apply_vscode, undo_fn=_undo_vscode, live_method="watch",
    ),
    AppSpec(
        id="chromium", name="Chrome & Brave", category="browser",
        follows=("light/dark",), needs_restart=False, restart_note="",
        detect=lambda c: bool(any(c.which(b) for b in ("chromium", "google-chrome", "google-chrome-stable", "brave"))),
        apply_fn=_apply_portal_browser, undo_fn=_undo_portal_browser, live_method="gsettings",
    ),
    AppSpec(
        id="firefox", name="Firefox & Zen", category="browser",
        follows=("light/dark",), needs_restart=False, restart_note="",
        detect=lambda c: bool(any(c.which(b) for b in ("firefox", "zen-browser", "zen"))),
        apply_fn=_apply_portal_browser, undo_fn=_undo_portal_browser, live_method="gsettings",
    ),
    AppSpec(
        id="btop", name="btop", category="tool",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("btop") or (c.config_home / "btop").is_dir()),
        apply_fn=_btop_apply, undo_fn=_btop_undo, live_method="signal:SIGUSR2",
    ),
    AppSpec(
        id="tmux", name="tmux", category="tool",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("tmux") or (c.config_home / "tmux").is_dir() or (c.home / ".tmux.conf").is_file()),
        apply_fn=_apply_tmux, undo_fn=_undo_tmux, live_method="socket:tmux",
    ),
    AppSpec(
        id="zellij", name="Zellij", category="tool",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("zellij") or (c.config_home / "zellij").is_dir()),
        apply_fn=_zellij_apply, undo_fn=_zellij_undo, live_method="watch",
    ),
    AppSpec(
        id="yazi", name="Yazi", category="tool",
        follows=("colors", "light/dark"), needs_restart=True,
        restart_note="New Yazi windows use updated colors",
        detect=lambda c: bool(c.which("yazi") or (c.config_home / "yazi").is_dir()),
        apply_fn=_yazi_apply, undo_fn=_yazi_undo, live_method="none",
    ),
    AppSpec(
        id="cava", name="Cava", category="tool",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("cava") or (c.config_home / "cava").is_dir()),
        apply_fn=_cava_apply, undo_fn=_cava_undo, live_method="signal:SIGUSR1",
    ),
    AppSpec(
        id="fzf", name="fzf", category="tool",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("fzf")),
        apply_fn=_fzf_apply, undo_fn=_fzf_undo, live_method="none",
    ),
    AppSpec(
        id="bat", name="bat", category="tool",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("bat") or (c.config_home / "bat").is_dir()),
        apply_fn=_apply_bat, undo_fn=_undo_bat, live_method="none",
    ),
    AppSpec(
        id="delta", name="delta", category="tool",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("delta")),
        apply_fn=_delta_apply, undo_fn=_delta_undo, live_method="none",
    ),
    AppSpec(
        id="lazygit", name="lazygit", category="tool",
        follows=("colors", "light/dark"), needs_restart=True,
        restart_note="New lazygit sessions use updated colors",
        detect=lambda c: bool(c.which("lazygit") or (c.config_home / "lazygit").is_dir()),
        apply_fn=_lazygit_apply, undo_fn=_lazygit_undo, live_method="none",
    ),
    AppSpec(
        id="starship", name="Starship", category="tool",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("starship") or (c.config_home / "starship.toml").is_file()),
        apply_fn=_starship_apply, undo_fn=_starship_undo, live_method="none",
    ),
    AppSpec(
        id="fish", name="Fish", category="tool",
        follows=("colors", "light/dark"), needs_restart=True,
        restart_note="New Fish shells use updated colors",
        detect=lambda c: bool(c.which("fish") or (c.config_home / "fish").is_dir()),
        apply_fn=_apply_fish, undo_fn=_undo_fish, live_method="none",
    ),
    AppSpec(
        id="zsh", name="Zsh", category="tool",
        follows=("colors", "light/dark"), needs_restart=True,
        restart_note="New Zsh shells use updated colors",
        detect=lambda c: bool(c.which("zsh") or _zsh_user_rc(c).is_file()),
        apply_fn=_apply_zsh, undo_fn=_undo_zsh, live_method="none",
    ),
    AppSpec(
        id="claude", name="Claude Code", category="agent",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("claude") or Path(c.env.get("CLAUDE_CONFIG_DIR") or (c.home / ".claude")).is_dir()),
        apply_fn=_claude_apply, undo_fn=_claude_undo, live_method="watch",
    ),
    AppSpec(
        id="t3code", name="T3 Code", category="agent",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("t3") or c.which("t3-code") or (Path(c.env.get("T3CODE_HOME") or (c.home / ".t3")) / "userdata").is_dir()),
        apply_fn=_t3code_apply, undo_fn=_t3code_undo, live_method="watch",
    ),
    AppSpec(
        id="obsidian", name="Obsidian", category="desktop",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("obsidian") or (c.config_home / "obsidian" / "obsidian.json").is_file()),
        apply_fn=_apply_obsidian, undo_fn=_undo_obsidian, live_method="watch",
    ),
    AppSpec(
        id="vesktop", name="Vesktop & Vencord", category="desktop",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("vesktop") or (c.config_home / "vesktop").is_dir() or (c.config_home / "Vencord").is_dir()),
        apply_fn=_apply_vesktop, undo_fn=_undo_vesktop, live_method="watch",
    ),
    AppSpec(
        id="spicetify", name="Spotify (Spicetify)", category="desktop",
        follows=("colors", "light/dark"), needs_restart=True,
        restart_note="Run spicetify refresh or reopen Spotify",
        detect=lambda c: bool(c.which("spicetify") or (c.config_home / "spicetify").is_dir()),
        apply_fn=_spicetify_apply, undo_fn=_spicetify_undo, live_method="none",
    ),
    AppSpec(
        id="luciole", name="Luciole", category="desktop",
        follows=("colors", "light/dark"), needs_restart=False, restart_note="",
        detect=lambda c: bool(c.which("luciole") or (c.config_home / "luciole").is_dir()),
        apply_fn=_apply_luciole, undo_fn=_undo_luciole, live_method="watch",
    ),
)

REGISTRY_BY_ID = {spec.id: spec for spec in REGISTRY}


def load_app_prefs(ctx):
    try:
        doc = json.loads(ctx.prefs_path.read_text(encoding="utf-8"))
        if isinstance(doc, dict):
            disabled = doc.get("disabled")
            if isinstance(disabled, list):
                return {"disabled": sorted({str(x) for x in disabled if str(x) in REGISTRY_BY_ID})}
    except (OSError, ValueError):
        pass
    return {"disabled": []}


def save_app_prefs(ctx, prefs):
    disabled = sorted({str(x) for x in (prefs.get("disabled") or []) if str(x) in REGISTRY_BY_ID})
    content = json.dumps({"schema": 1, "disabled": disabled}, indent=2) + "\n"
    _atomic_write_if_changed(ctx.prefs_path, content, allowed_roots=ctx.allowed_roots())
    return {"disabled": disabled}


def load_receipts(ctx):
    try:
        doc = json.loads(ctx.receipts_path.read_text(encoding="utf-8"))
        if isinstance(doc, dict):
            return doc
    except (OSError, ValueError):
        pass
    return {"schema": 1, "signature": "", "apps": {}}


def save_receipts(ctx, receipts):
    content = json.dumps(receipts, indent=2) + "\n"
    _atomic_write_if_changed(ctx.receipts_path, content, allowed_roots=ctx.allowed_roots())


def _sync_signature(palette, appearance, fonts, disabled_ids, installed_ids):
    payload = {
        "role": (palette or {}).get("role") or {},
        "ansi": (palette or {}).get("ansi") or [],
        "mode": (palette or {}).get("mode") or "",
        "appearance": appearance or "",
        "fonts": fonts or {},
        "disabled": sorted(disabled_ids),
        "installed": sorted(installed_ids),
    }
    return hashlib.sha256(json.dumps(payload, sort_keys=True).encode("utf-8")).hexdigest()


def restart_notice_for(apps):
    names = [a["name"] for a in apps if a.get("installed") and a.get("enabled") and a.get("needsRestart")]
    if not names:
        return ""
    if len(names) == 1:
        return f"Reopen {names[0]} to finish applying changes."
    if len(names) == 2:
        return f"Reopen {names[0]} and {names[1]} to finish applying changes."
    return f"Reopen {', '.join(names[:-1])} and {names[-1]} to finish applying changes."


def app_status(ctx):
    prefs = load_app_prefs(ctx)
    disabled = set(prefs["disabled"])
    receipts = load_receipts(ctx)
    rec_apps = receipts.get("apps") if isinstance(receipts.get("apps"), dict) else {}
    rows = []
    for spec in REGISTRY:
        installed = bool(spec.detect(ctx))
        if not installed:
            continue
        rec = rec_apps.get(spec.id) if isinstance(rec_apps.get(spec.id), dict) else {}
        recorded = [inc for inc in (rec.get("includes") or []) if isinstance(inc, dict)]
        includes = [inc["line"] for inc in recorded if inc.get("added")]
        left_alone = [inc["path"] for inc in recorded if inc.get("skipped")]
        rows.append({
            "id": spec.id,
            "name": spec.name,
            "category": spec.category,
            "installed": True,
            "enabled": spec.id not in disabled,
            "follows": list(spec.follows),
            "needsRestart": spec.needs_restart,
            "restartNote": spec.restart_note,
            "live": spec.live_method,
            "applied": spec.id in rec_apps,
            "ownedFiles": list(rec.get("owned") or []),
            "includes": includes,
            "leftAlone": left_alone,
        })
    return {
        "apps": rows,
        "restartNotice": restart_notice_for(rows),
    }


def palette_in(palette, appearance):
    """The same theme in the asked-for appearance, so one switch turns the apps as well as the shell."""
    if appearance not in ("dark", "light"):
        return dict(palette)
    if _palette_is_dark(palette) == (appearance == "dark"):
        return dict(palette, appearance=appearance)
    role = palette.get("role") or {}
    turned = build_palette(
        {"bg": role.get("bg"), "accent": role.get("accent"), "ansi": palette.get("ansi")},
        palette.get("source") or {}, palette.get("generation") or "", mode=appearance,
    )
    return dict(turned, appearance=appearance)


def sync_all_apps(ctx, palette, appearance="", apply_live=True, force=False, only_ids=None):
    prefs = load_app_prefs(ctx)
    disabled = set(prefs["disabled"])
    fonts = _cached_font_plan(ctx)
    receipts = load_receipts(ctx)
    rec_apps = receipts.setdefault("apps", {})

    specs = [REGISTRY_BY_ID[i] for i in only_ids if i in REGISTRY_BY_ID] if only_ids else list(REGISTRY)
    installed_specs = [spec for spec in specs if spec.detect(ctx)]
    installed_ids = [spec.id for spec in installed_specs]

    effective_palette = palette_in(palette, appearance)
    sig = _sync_signature(palette, appearance, fonts, disabled, installed_ids)
    if not force and only_ids is None and receipts.get("signature") == sig:
        return {"ok": True, "skipped": "unchanged", "applied": [], "undone": [], "announced": []}

    running = _scan_running_comms() if apply_live else {}
    applied = []
    undone = []
    announced = []
    failed = []

    for spec in installed_specs:
        prev_rec = rec_apps.get(spec.id) if isinstance(rec_apps.get(spec.id), dict) else {}
        if spec.id in disabled:
            if spec.id in rec_apps:
                spec.undo_fn(ctx, prev_rec, apply_live, running)
                rec_apps.pop(spec.id, None)
                undone.append(spec.id)
            continue
        try:
            new_rec, changed = spec.apply_fn(ctx, effective_palette, fonts, prev_rec, apply_live, running)
        except OSError as err:
            failed.append({"app": spec.id, "name": spec.name, "why": err.strerror or type(err).__name__})
            continue
        rec_apps[spec.id] = new_rec
        if changed:
            applied.append(spec.id)
        known = {inc.get("path") for inc in prev_rec.get("includes") or [] if isinstance(inc, dict) and inc.get("added")}
        for inc in new_rec.get("includes", []):
            if isinstance(inc, dict) and inc.get("added") and inc["path"] not in known:
                announced.append({"app": spec.id, "name": spec.name, "path": inc["path"], "line": inc["line"]})

    if only_ids is None:
        for stale_id in list(rec_apps.keys()):
            if stale_id not in installed_ids and stale_id in REGISTRY_BY_ID:
                REGISTRY_BY_ID[stale_id].undo_fn(ctx, rec_apps[stale_id], apply_live, running)
                rec_apps.pop(stale_id, None)
                undone.append(stale_id)
        receipts["signature"] = "" if failed else sig

    save_receipts(ctx, receipts)
    return {
        "ok": True,
        "skipped": "",
        "applied": applied,
        "undone": undone,
        "announced": announced,
        "failed": failed,
    }


def set_app_enabled(ctx, app_id, enabled, palette=None, appearance="", apply_live=True):
    if app_id not in REGISTRY_BY_ID:
        raise ValueError(f"unknown app: {app_id}")
    prefs = load_app_prefs(ctx)
    disabled = set(prefs["disabled"])
    if enabled:
        disabled.discard(app_id)
    else:
        disabled.add(app_id)
    save_app_prefs(ctx, {"disabled": sorted(disabled)})

    receipts = load_receipts(ctx)
    rec_apps = receipts.setdefault("apps", {})
    receipts["signature"] = ""
    spec = REGISTRY_BY_ID[app_id]
    running = _scan_running_comms() if apply_live else {}
    changed = False
    if not enabled:
        prev = rec_apps.pop(app_id, None)
        if isinstance(prev, dict):
            changed = bool(spec.undo_fn(ctx, prev, apply_live, running))
        save_receipts(ctx, receipts)
        return {"ok": True, "app": app_id, "enabled": False, "undone": changed}
    if palette and spec.detect(ctx):
        fonts = _cached_font_plan(ctx)
        prev = rec_apps.get(app_id) if isinstance(rec_apps.get(app_id), dict) else {}
        new_rec, changed = spec.apply_fn(ctx, palette_in(palette, appearance), fonts, prev, apply_live, running)
        rec_apps[app_id] = new_rec
    save_receipts(ctx, receipts)
    return {"ok": True, "app": app_id, "enabled": True, "applied": changed}


def undo_all_apps(ctx, apply_live=True):
    receipts = load_receipts(ctx)
    rec_apps = receipts.get("apps") if isinstance(receipts.get("apps"), dict) else {}
    if not rec_apps:
        return {"ok": True, "undone": []}
    running = _scan_running_comms() if apply_live else {}
    undone, failed = [], []
    for app_id in list(rec_apps.keys()):
        spec = REGISTRY_BY_ID.get(app_id)
        if spec:
            try:
                spec.undo_fn(ctx, rec_apps[app_id], apply_live, running)
            except OSError:
                failed.append(app_id)
                continue
            undone.append(app_id)
        rec_apps.pop(app_id, None)
    receipts["signature"] = ""
    save_receipts(ctx, receipts)
    if not rec_apps:
        _remove_if_exists(ctx.receipts_path, allowed_roots=ctx.allowed_roots())
    return {"ok": not failed, "undone": undone, "failed": failed}
