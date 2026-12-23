"""What must not be stopped from here, and what needs a person to say so first."""
import re

from .names import MULTIPLEXERS, TERMINALS, bare
from .table import ME

SESSION = re.compile(r"(Hyprland|start-hyprland|uwsm|systemd|\(sd-pam\)|dbus-broker(-launch)?|dbus-daemon|pipewire(-pulse)?|wireplumber"
                     r"|xdg-desktop-portal.*|xdg-desktop-por|xdg-document-portal|xdg-permission-store|polkitd|gnome-keyring-d.*|kwalletd.*|awww-daemon|hypridle|hyprlock"
                     r"|greetd|agreety|sshd|ssh-agent|gcr-ssh-agent|gpg-agent|keyboxd|NetworkManager|Xwayland)")
SESSION_UNITS = ("kuwai-shell.service", "kuwai-auth.service", "kuwai-wallpaper.service", "kuwai-sleepguard.service", "kuwai-screentime.service")


def named(name):
    return bool(SESSION.fullmatch(name))


def unit_kept(unit, app, comms, own=False):
    """A unit the session lives on: kuwai's own, a portal, a key or login agent, or the one this helper runs in."""
    return (own or app.lower().startswith("kuwai") or "portal" in app.lower() or unit in SESSION_UNITS or unit == "init.scope"
            or named(app) or any(named(c) for c in comms))


def process_kept(p, path=""):
    """Stopping it would take the session, the screen or the password prompt with it. `path` is its cgroup."""
    leaf = path.rstrip().rsplit("/", 1)[-1]
    return p.pid <= 1 or named(p.name) or named(p.comm) or "/init.scope" in path or "/session.slice/" in path or leaf in SESSION_UNITS


def verdict(row):
    """("", ""): stops when asked. ("ask", why): a person confirms first. ("no", why): never from here.

    `row` says protected, uid, windows (None when the compositor didn't say), current, agents, main and section."""
    if row["protected"]:
        return "no", "session"
    if row["uid"] not in (ME, None):
        return "no", "root" if row["uid"] == 0 else "user"
    if row["current"]:
        return "ask", "current"
    if row["agents"]:
        return "ask", "agents"
    if row["windows"]:
        return "ask", "windows"
    main = bare(row["main"])
    if main in TERMINALS or main in MULTIPLEXERS:
        return "ask", "terminal"
    if row["section"] == "service":
        return "ask", "service"
    if row["section"] == "app" and row["windows"] is None:
        return "ask", "app"
    return "", ""
