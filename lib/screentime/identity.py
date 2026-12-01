"""Canonical app identity and category mapping without storing window titles."""
import json
import os
from pathlib import Path

CURATED_CATEGORIES = {
    "kitty": "development",
    "com.mitchellh.ghostty": "development",
    "foot": "development",
    "alacritty": "development",
    "org.wezfurlong.wezterm": "development",
    "code": "development",
    "code-oss": "development",
    "cursor": "development",
    "zed": "development",
    "dev.zed.zed": "development",
    "t3code": "development",
    "com.t3tools.t3code": "development",
    "antigravity": "development",
    "google-chrome": "browsing",
    "chromium": "browsing",
    "firefox": "browsing",
    "zen": "browsing",
    "zen-browser": "browsing",
    "brave-browser": "browsing",
    "figma": "design",
    "figma-linux": "design",
    "org.inkscape.inkscape": "design",
    "gimp": "design",
    "blender": "design",
    "krita": "design",
    "obsidian": "writing",
    "notion": "writing",
    "libreoffice": "writing",
    "discord": "communication",
    "vesktop": "communication",
    "slack": "communication",
    "zapzap": "communication",
    "telegram-desktop": "communication",
    "org.telegram.desktop": "communication",
    "signal": "communication",
    "mpv": "media",
    "vlc": "media",
    "spotify": "media",
    "cider": "media",
    "obs": "media",
    "com.obsproject.studio": "media",
    "steam": "gaming",
    "gamescope": "gaming",
    "lutris": "gaming",
    "org.gnome.nautilus": "utilities",
    "org.kde.dolphin": "utilities",
    "pavucontrol": "utilities",
    "org.kde.easyeffects": "utilities",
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
    "zen-browser": "Zen",
    "t3code": "T3 Code",
    "com.t3tools.t3code": "T3 Code",
    "code": "VS Code",
    "code-oss": "VS Code",
    "cursor": "Cursor",
    "dev.zed.zed": "Zed",
    "obsidian": "Obsidian",
    "vesktop": "Discord",
    "discord": "Discord",
    "zapzap": "WhatsApp",
    "mpv": "mpv",
}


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


def canonical_key(app_class, initial_class="", aliases=None):
    raw = (app_class or "").strip() or (initial_class or "").strip()
    if not raw:
        return "unknown"
    key = raw.lower()
    if key.endswith(".desktop"):
        key = key[:-8]
    if aliases and key in aliases:
        return str(aliases[key]).strip().lower() or key
    return key


def label_for(key):
    if not key or key == "unknown":
        return "Unknown app"
    if key in FRIENDLY_LABELS:
        return FRIENDLY_LABELS[key]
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
    if key in CURATED_CATEGORIES:
        return CURATED_CATEGORIES[key]
    if key.startswith("steam_app_"):
        return "gaming"
    found = desktop_category_for(key, desktop_dirs=desktop_dirs)
    if found:
        return found
    return "uncategorized"
