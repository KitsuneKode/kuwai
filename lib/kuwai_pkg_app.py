"""Which app a package puts on the desktop, and the picture a Flatpak app has before it's installed.
Read from disk only: pacman's own file lists, .desktop files, and the catalogues Flatpak keeps."""
import glob
import os
import re
import subprocess

APPLICATIONS = "/usr/share/applications"
APP_ID = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]*(\.[A-Za-z0-9_-]+)+$")
REMOTE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]{0,39}$")
FLATPAK_ROOTS = ("/var/lib/flatpak", os.path.expanduser("~/.local/share/flatpak"))


def _listing(names):
    try:
        return subprocess.run(["pacman", "-Ql", "--", *names], capture_output=True, text=True, timeout=6).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def _shown(path):
    entry, here = {}, False
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            for line in fh:
                line = line.strip()
                if line.startswith("["):
                    if here:
                        break
                    here = line == "[Desktop Entry]"
                elif here and "=" in line:
                    k, v = line.split("=", 1)
                    entry[k.strip()] = v.strip()
    except OSError:
        return False
    return entry.get("Type", "Application") == "Application" and bool(entry.get("Exec")) \
        and "true" not in (entry.get("NoDisplay", "").lower(), entry.get("Hidden", "").lower())


def _best(name, ids):
    plain = re.sub(r"[^a-z0-9]", "", re.sub(r"-(bin|git|fresh|still)$", "", name.lower()))

    def order(app):
        whole = re.sub(r"[^a-z0-9]", "", app.lower())
        last = re.sub(r"[^a-z0-9]", "", app.rsplit(".", 1)[-1].lower())
        return (plain not in (whole, last), "startcenter" not in whole, plain not in whole, len(app), app)
    return min(ids, key=order)


def package_apps(names, listing=_listing, shown=_shown):
    """{package: desktop id} for the packages that have an app to open."""
    if not names:
        return {}
    found = {}
    for line in listing(list(names)).splitlines():
        pkg, _, path = line.partition(" ")
        if path.startswith(APPLICATIONS + "/") and path.endswith(".desktop") and shown(path):
            found.setdefault(pkg, []).append(path[len(APPLICATIONS) + 1:-len(".desktop")].replace("/", "-"))
    return {pkg: _best(pkg, ids) for pkg, ids in found.items()}


def flatpak_app(app, roots=FLATPAK_ROOTS):
    """The app's own id when it has something to open, else ""."""
    if not APP_ID.match(app or ""):
        return ""
    return app if any(_shown(os.path.join(r, "exports/share/applications", app + ".desktop")) for r in roots) else ""


def flatpak_picture(app, remote, roots=FLATPAK_ROOTS):
    """The icon in the remote's catalogue on this computer, else ""."""
    if not APP_ID.match(app or "") or not REMOTE.match(remote or ""):
        return ""
    for root in roots:
        for size in ("128x128", "64x64"):
            hits = glob.glob(os.path.join(glob.escape(root), "appstream", remote, "*", "active/icons", size, app + ".png"))
            if hits:
                return hits[0]
    return ""
