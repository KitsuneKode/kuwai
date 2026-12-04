"""Canonical app identity, default window-class aliases, agent provider labels, and category mapping."""
import json
import os
import re
from pathlib import Path

PRODUCTIVE_CATEGORIES = frozenset({"development", "design", "writing"})

DEFAULT_ALIASES = {
    "float-term": "kitty",
    "drop-term": "kitty",
    "t3code-nightly": "com.t3tools.t3code",
    "t3code": "com.t3tools.t3code",
    "zen-browser": "zen",
    "code-oss": "code",
    "vesktop": "discord",
    "org.telegram.desktop": "telegram-desktop",
    "org.telegram": "telegram-desktop",
    "telegramdesktop": "telegram-desktop",
    "float-term-test": "kitty",
    "kuwai-console": "kitty",
    "kuwai-edit": "kitty",
    "kuwai-monitor": "kitty",
    "com.github.wwmm.easyeffects": "org.kde.easyeffects",
    "io.missioncenter.missioncenter": "missioncenter",
}

TERMINAL_CLASS_PREFIXES = ("float-term", "drop-term", "kittymux-term")

TRANSIENT_KEYS = frozenset({
    "hyprland-dialog",
    "hyprland-share-picker",
    "hyprpolkitagent",
    "polkit-gnome-authentication-agent-1",
    "org.kde.polkit-kde-authentication-agent-1",
    "lxqt-policykit-agent",
    "gcr-prompter",
    "org.gnome.zenity",
    "zenity",
    "yad",
    "org.quickshell",
    "quickshell",
    "kt-launch",
    "kittymux-usage",
    "io.github.kitsunekode.reaper.overlay",
    "reaper-overlay",
})

TRANSIENT_PREFIXES = ("xdg-desktop-portal", "pinentry")

CHROME_APP_RE = re.compile(r"^(chrome|chromium|brave|msedge|vivaldi|helium)-(.+?)__(.*)-([a-z0-9_]+)$")
LOOPBACK_HOSTS = frozenset({"127.0.0.1", "localhost", "0.0.0.0", "[__1]", "__1"})

CURATED_CATEGORIES = {
    "kitty": "development",
    "com.mitchellh.ghostty": "development",
    "foot": "development",
    "alacritty": "development",
    "org.wezfurlong.wezterm": "development",
    "dev.warp.warp": "development",
    "warp": "development",
    "code": "development",
    "cursor": "development",
    "zed": "development",
    "dev.zed.zed": "development",
    "neovide": "development",
    "emacs": "development",
    "com.t3tools.t3code": "development",
    "antigravity": "development",
    "claude": "development",
    "chatgpt": "development",
    "com.openai.chatgpt": "development",
    "devin-desktop-next": "development",
    "devin": "development",
    "postman": "development",
    "bruno": "development",
    "insomnia": "development",
    "dbeaver": "development",
    "beekeeper-studio": "development",
    "linear": "development",
    "google-chrome": "browsing",
    "chromium": "browsing",
    "firefox": "browsing",
    "org.mozilla.firefox": "browsing",
    "librewolf": "browsing",
    "zen": "browsing",
    "brave-browser": "browsing",
    "vivaldi-stable": "browsing",
    "helium": "browsing",
    "figma": "design",
    "figma-linux": "design",
    "org.inkscape.inkscape": "design",
    "gimp": "design",
    "blender": "design",
    "krita": "design",
    "com.gabm.satty": "design",
    "satty": "design",
    "swappy": "design",
    "dev.kuwai.reaper": "design",
    "io.github.kitsunekode.reaper": "design",
    "obsidian": "writing",
    "notion": "writing",
    "libreoffice": "writing",
    "org.pwmt.zathura": "writing",
    "discord": "communication",
    "slack": "communication",
    "zapzap": "communication",
    "telegram-desktop": "communication",
    "signal": "communication",
    "com.rtosta.zapzap": "communication",
    "mpv": "media",
    "vlc": "media",
    "spotify": "media",
    "cider": "media",
    "obs": "media",
    "com.obsproject.studio": "media",
    "dev.kuwai.recorder": "media",
    "imv": "media",
    "org.gnome.loupe": "media",
    "steam": "gaming",
    "gamescope": "gaming",
    "lutris": "gaming",
    "org.gnome.nautilus": "utilities",
    "org.kde.dolphin": "utilities",
    "pavucontrol": "utilities",
    "org.kde.easyeffects": "utilities",
    "hyprpicker": "utilities",
    "missioncenter": "utilities",
    "blueman-manager": "utilities",
    "nm-connection-editor": "utilities",
    "org.gnome.systemmonitor": "utilities",
}

DESKTOP_CATEGORY_MAP = {
    "Development": "development",
    "IDE": "development",
    "TerminalEmulator": "development",
    "WebBrowser": "browsing",
    "Graphics": "design",
    "2DGraphics": "design",
    "3DGraphics": "design",
    "Office": "writing",
    "WordProcessor": "writing",
    "Chat": "communication",
    "InstantMessaging": "communication",
    "Email": "communication",
    "AudioVideo": "media",
    "Audio": "media",
    "Video": "media",
    "Player": "media",
    "Game": "gaming",
    "System": "utilities",
    "Utility": "utilities",
    "FileManager": "utilities",
}

FRIENDLY_LABELS = {
    "kitty": "Kitty",
    "com.mitchellh.ghostty": "Ghostty",
    "google-chrome": "Chrome",
    "zen": "Zen",
    "com.t3tools.t3code": "T3 Code",
    "code": "VS Code",
    "cursor": "Cursor",
    "dev.zed.zed": "Zed",
    "obsidian": "Obsidian",
    "discord": "Discord",
    "telegram-desktop": "Telegram",
    "zapzap": "WhatsApp",
    "com.gabm.satty": "Satty",
    "dev.kuwai.recorder": "Kuwai Recorder",
    "dev.kuwai.reaper": "Reaper",
    "io.github.kitsunekode.reaper": "Reaper",
    "mpv": "mpv",
    "cider": "Cider",
    "chatgpt": "ChatGPT",
    "com.rtosta.zapzap": "WhatsApp",
    "missioncenter": "Mission Center",
    "blueman-manager": "Bluetooth",
    "org.kde.easyeffects": "EasyEffects",
    "org.kde.dolphin": "Dolphin",
    "brave-browser": "Brave",
    "devin-desktop-next": "Devin",
}

AGENT_PROVIDER_LABELS = {
    "t3": "T3 Code",
    "claude": "Claude",
    "codex": "Codex",
    "antigravity": "Antigravity",
    "agy": "Antigravity",
    "cursor": "Cursor",
    "opencode": "OpenCode",
    "gemini": "Gemini",
    "grok": "Grok",
    "aider": "Aider",
    "devin": "Devin",
    "kiro": "Kiro",
    "qwen": "Qwen",
}


def normalize_agent_provider(name):
    raw = str(name or "").strip().lower().replace("-agent", "")
    raw = re.sub(r"^acpregistry[_-]", "", raw)
    raw = re.sub(r"[_-]\d+$", "", raw)
    parts = [p for p in re.split(r"[_-]", raw) if p]
    if len(parts) == 2 and parts[0] == parts[1]:
        raw = parts[0]
    if raw in ("agy", "antigravity"):
        return "antigravity"
    if raw in ("claudeagent", "claude-code", "claudecode", "claude"):
        return "claude"
    if raw in ("t3code", "t3-code", "t3"):
        return "t3"
    return raw or "agent"


def agent_provider_label(provider):
    p = normalize_agent_provider(provider)
    return AGENT_PROVIDER_LABELS.get(p, p[:1].upper() + p[1:])


def config_path():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return Path(base) / "kuwai" / "screentime.json"


def load_user_config(path=None):
    p = Path(path) if path else config_path()
    try:
        data = json.loads(p.read_text())
        if isinstance(data, dict):
            return data
    except (OSError, ValueError):
        pass
    return {}


def effective_aliases(aliases=None):
    merged = dict(DEFAULT_ALIASES)
    if aliases:
        for k, v in aliases.items():
            kk = str(k or "").strip().lower()
            vv = str(v or "").strip().lower()
            if kk:
                if vv:
                    merged[kk] = vv
                else:
                    merged.pop(kk, None)
    return merged


def canonical_key(app_class, initial_class="", aliases=None):
    raw = (app_class or "").strip() or (initial_class or "").strip()
    if not raw:
        return "unknown"
    key = raw.lower()
    if key.endswith(".desktop"):
        key = key[:-8]
    table = effective_aliases(aliases)
    if key in table:
        return table[key]
    if key.startswith(TERMINAL_CLASS_PREFIXES):
        return table.get("float-term", "kitty")
    return key


def is_transient(key):
    k = str(key or "")
    return k in TRANSIENT_KEYS or k.startswith(TRANSIENT_PREFIXES)


def chrome_app(key):
    m = CHROME_APP_RE.match(str(key or ""))
    if not m:
        return None
    host = m.group(2)
    path = m.group(3).strip("_").replace("_", "/")
    profile = m.group(4)
    return {"host": host, "path": path, "profile": profile, "loopback": host in LOOPBACK_HOSTS}


def _chrome_app_label(info):
    if info["loopback"]:
        name = "Local web app"
    else:
        host = info["host"][4:] if info["host"].startswith("www.") else info["host"]
        name = host + ("/" + info["path"] if info["path"] else "")
    prof = info["profile"]
    if prof and prof != "default":
        name += " (" + prof.replace("_", " ").title() + ")"
    return name


def label_for(key):
    if not key or key == "unknown":
        return "Unknown app"
    if key in FRIENDLY_LABELS:
        return FRIENDLY_LABELS[key]
    info = chrome_app(key)
    if info:
        return _chrome_app_label(info)
    tail = key.split(".")[-1]
    return tail[:1].upper() + tail[1:] if tail else key


def desktop_category_for(key, desktop_dirs=None):
    dirs = desktop_dirs
    if dirs is None:
        dirs = [
            Path.home() / ".local/share/applications",
            Path("/usr/local/share/applications"),
            Path("/usr/share/applications"),
        ]
    candidates = [f"{key}.desktop"]
    if "." not in key:
        candidates.append(f"org.{key}.{key}.desktop")
    for d in dirs:
        for name in candidates:
            p = Path(d) / name
            if not p.is_file():
                continue
            try:
                for line in p.read_text(errors="replace").splitlines():
                    if line.startswith("Categories="):
                        for cat in line.split("=", 1)[1].split(";"):
                            if cat in DESKTOP_CATEGORY_MAP:
                                return DESKTOP_CATEGORY_MAP[cat]
            except OSError:
                continue
    return None


def category_for(key, overrides=None, desktop_dirs=None):
    if overrides and key in overrides:
        return str(overrides[key])
    canonical = DEFAULT_ALIASES.get(key, key)
    if canonical in CURATED_CATEGORIES:
        return CURATED_CATEGORIES[canonical]
    if canonical.startswith("steam_app_"):
        return "gaming"
    if canonical.startswith("jetbrains-"):
        return "development"
    info = chrome_app(canonical)
    if info:
        return "development" if info["loopback"] else "browsing"
    found = desktop_category_for(canonical, desktop_dirs=desktop_dirs)
    if found:
        return found
    return "uncategorized"
