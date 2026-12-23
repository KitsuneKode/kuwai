"""What a person calls a running thing: the app, the server and its project, never a unit or a truncated command."""
import os
import re

from kuwai_agent_registry import PROCESSES, process_agent

from .table import words_of

NAMES = {"zen": "Zen", "zen-bin": "Zen", "zen-browser": "Zen", "firefox": "Firefox", "chromium": "Chromium",
         "chrome": "Chrome", "google-chrome": "Chrome", "t3code": "T3 Code", "code": "VS Code",
         "chatgpt": "ChatGPT", "zapzap": "ZapZap", "cider": "Cider", "discord": "Discord", "vesktop": "Discord",
         "kitty": "Kitty", "ghostty": "Ghostty", "hyprland": "Hyprland", "start-hyprland": "Hyprland",
         "qs": "kuwai", "quickshell": "kuwai", "networkmanager": "NetworkManager", "sshd": "SSH server",
         "ollama": "Ollama", "obs": "OBS", "easyeffects": "EasyEffects", "spotify": "Spotify", "steam": "Steam",
         "postgres": "Postgres", "redis-server": "Redis", "mariadbd": "MariaDB", "mysqld": "MySQL", "mongod": "MongoDB",
         "nginx": "nginx", "caddy": "Caddy", "syncthing": "Syncthing", "docker-proxy": "Docker"}
NAMES.update({word: a["name"] for word, a in PROCESSES.items() if word not in NAMES})

UNIT = re.compile(r"(app|run)-[^/\x00]+\.(scope|service)")
SERVERS = [(re.compile(p), n) for p, n in (
    (r"\bnext(-server|/dist/bin/next)?\b", "Next.js"), (r"\bstorybook\b", "Storybook"), (r"\bastro\b", "Astro"),
    (r"\bnuxt|\bnuxi\b", "Nuxt"), (r"\bremix\b|\breact-router\b", "React Router"), (r"\bsvelte-kit\b", "SvelteKit"),
    (r"\bwrangler\b|\bworkerd\b", "Wrangler"), (r"\bexpo\b", "Expo"), (r"\bvite\b|\bvitest\b", "Vite"),
    (r"\bwebpack\b", "webpack"), (r"\bjupyter", "Jupyter"), (r"\buvicorn\b|\bfastapi\b", "FastAPI"), (r"\bgunicorn\b", "Gunicorn"),
    (r"manage\.py\s+runserver", "Django"), (r"\bflask\b", "Flask"), (r"-m\s+http\.server", "Python file server"),
    (r"\brails\s+s|\bpuma\b", "Rails"), (r"\bphp\b.*\s-S\s", "PHP"), (r"\bartisan\s+serve", "Laravel"),
    (r"\bhugo\b.*\bserver\b", "Hugo"), (r"\bjekyll\b", "Jekyll"), (r"\btrunk\s+serve", "Trunk"),
)]
DATABASES = {"postgres": "Postgres", "redis-server": "Redis", "valkey-server": "Valkey", "mariadbd": "MariaDB", "mysqld": "MySQL",
             "mongod": "MongoDB", "caddy": "Caddy", "nginx": "nginx"}
RUNTIMES = {"node": "Node", "bun": "Bun", "deno": "Deno", "python": "Python", "ruby": "Ruby", "php": "PHP", "java": "Java",
            "perl": "Perl", "beam.smp": "Erlang", "dotnet": ".NET"}
TERMINALS = {"kitty": "Kitty", "ghostty": "Ghostty", "wezterm": "WezTerm", "wezterm-gui": "WezTerm", "alacritty": "Alacritty",
             "foot": "Foot", "konsole": "Konsole", "gnome-terminal-server": "Terminal", "xterm": "XTerm", "ptyxis-agent": "Terminal"}
SHELLS = {"zsh", "bash", "fish", "sh", "dash", "nu", "ksh", "tcsh"}
MULTIPLEXERS = {"tmux", "tmux: server", "screen", "zellij", "kittymux"}
SUPERVISORS = [(re.compile(p, re.I), n) for p, n in (
    (r"^pm2\b", "PM2"), (r"^supervisord\b", "Supervisor"), (r"^forever\b", "forever"), (r"^(runsv|runsvdir)$", "runit"),
    (r"^s6-", "s6"), (r"^monit$", "Monit"), (r"^circusd$", "Circus"), (r"^immortal(dir)?$", "immortal"))]
RESTARTERS = [(re.compile(p, re.I), n) for p, n in (
    (r"\bnodemon\b", "nodemon"), (r"\bturbo\b", "Turborepo"), (r"\bovermind\b", "Overmind"), (r"\bforeman\b", "Foreman"),
    (r"\bwatchexec\b", "watchexec"), (r"\bconcurrently\b", "concurrently"), (r"\bprocess-compose\b", "Process Compose"))]


def bare(name):
    """A program by its plain name: a login shell's dash, a version and a script's ending are not part of it."""
    base = re.sub(r"\.(js|mjs|cjs)$", "", os.path.basename(name).lstrip("-")).lower()
    return re.sub(r"[\d.]+$", "", base) if base.startswith("python") else base


def known(word):
    w = word.lower()
    return NAMES.get(w) or NAMES.get(re.sub(r"-bin$", "", w)) or ""


def pretty(app):
    parts = [x for x in app.split(".") if x]
    word = parts[-1] if len(parts) >= 3 else app
    found = known(app) or known(word)
    if found:
        return found
    if word.lower().startswith("kuwai"):
        return "kuwai"
    word = re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", word)
    return word[:1].upper() + word[1:]


def label_of(app, main):
    """A known program by its name, else the unit's application, else its main process."""
    return known(main) or (pretty(app) if app else pretty(main) if main else "")


def unit_app(name):
    """(launcher, application id) of an app-*.scope or app-*.service, as systemd's naming has it. A run-* unit says nothing."""
    if name.startswith("run-"):
        return "", ""
    base = re.sub(r"\.(scope|service)$", "", name)
    if not name.startswith("app-"):
        return "", base.split("-")[0]
    base = base[4:]
    base = re.sub(r"@[^@]*$", "", base) if name.endswith(".service") else re.sub(r"-\d+$", "", base)
    parts = [words_of(p) for p in base.split("-")]
    return ("", parts[0]) if len(parts) == 1 else (parts[0], "-".join(parts[1:]))


def unit_id(unit):
    if UNIT.fullmatch(unit):
        return unit_app(unit)
    base = re.sub(r"@[^@]*$", "", re.sub(r"\.(scope|service)$", "", unit))
    base = re.sub(r"^dbus-:[\d.]+-", "", base)
    if unit.endswith(".scope"):
        base = base.split("-")[0]
    return "", words_of(base)


def service_label(unit, main=""):
    """A service as a person would say it: "hypr-sunset.service" is "Hypr sunset"."""
    app = unit_id(unit)[1]
    found = known(app) or known(re.sub(r"-(daemon|server)$", "", app))
    if found:
        return found
    if app.lower().startswith("kuwai"):
        rest = re.sub(r"^kuwai[- ]?", "", app, flags=re.I).replace("-", " ")
        return "kuwai" + (" " + rest if rest and rest != "shell" else "")
    word = app.split(".")[-1] if app.count(".") >= 2 else app
    word = re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", word).replace("-", " ").replace("_", " ").strip()
    return word[:1].upper() + word[1:] if word else pretty(main)


def server_of(cmds):
    """The framework or server a chain of command lines runs, the listener's own first."""
    for cmd in cmds:
        base = bare(cmd.split()[0]) if cmd.split() else ""
        if base in DATABASES:
            return DATABASES[base]
        for pattern, name in SERVERS:
            if pattern.search(cmd):
                return name
    return ""


def program(p):
    """What a process is called when nothing better is known: a runtime's script, never "node" alone."""
    base = bare(p.name)
    if base in RUNTIMES:
        for a in p.argv[1:]:
            if a.startswith("-") or not a.strip():
                continue
            stem = re.sub(r"\.(m?js|cjs|m?ts|py|rb|php)$", "", os.path.basename(a))
            return stem if stem and stem not in ("index", "main", "server", "cli") else RUNTIMES[base]
        return RUNTIMES[base]
    return re.sub(r"\s*\(v[\d.]*\)?$", "", p.name) or p.name


def agent_of(p):
    a = p.argv
    script = os.path.basename(a[1]) if len(a) > 1 and bare(a[0]) in RUNTIMES else ""
    for word in (p.name, os.path.basename(a[0]) if a else "", script):
        found = process_agent(word) if word else None
        if found:
            return found["name"]
    return ""


def supervisor_of(p):
    for word in (p.name, os.path.basename(p.argv[0]) if p.argv else "", p.cmd):
        for pattern, name in SUPERVISORS:
            if word and pattern.search(word):
                return name
    return ""


def restarter_of(p):
    for pattern, name in RESTARTERS:
        if pattern.search(p.cmd[:300]):
            return name
    return ""


class Places:
    """The project a folder belongs to: the repository's own name, and which working copy or folder in it."""

    def __init__(self, home=None):
        self.home = os.path.realpath(home or os.path.expanduser("~"))
        self.kept = {}

    def of(self, folder):
        if folder not in self.kept:
            if len(self.kept) > 512:
                self.kept.clear()
            self.kept[folder] = self.find(folder)
        return self.kept[folder]

    def find(self, folder):
        none = {"project": "", "copy": "", "inside": ""}
        if not folder or folder == self.home or not folder.startswith(self.home + os.sep):
            return none
        at = folder
        while at != self.home and at.startswith(self.home + os.sep):
            git = os.path.join(at, ".git")
            if os.path.isdir(git):
                return {"project": os.path.basename(at), "copy": "", "inside": self.inside(at, folder)}
            if os.path.isfile(git):
                return dict(self.worktree(at, git), inside=self.inside(at, folder))
            at = os.path.dirname(at)
        return dict(none, project=os.path.basename(folder))

    @staticmethod
    def inside(top, folder):
        rel = os.path.relpath(folder, top)
        return "" if rel == "." else os.path.basename(rel)

    @staticmethod
    def worktree(top, git):
        try:
            with open(git) as f:
                target = f.read(4096).partition("gitdir:")[2].strip()
        except OSError:
            target = ""
        target = os.path.normpath(os.path.join(top, target)) if target else ""
        name = os.path.basename(top)
        found = re.search(r"/([^/]+)/\.git/(?:worktrees|modules)/", target + "/")
        if not found:
            return {"project": name, "copy": ""}
        branch = ""
        try:
            with open(os.path.join(target, "HEAD")) as f:
                branch = f.read(512).strip().partition("ref: refs/heads/")[2]
        except OSError:
            pass
        return {"project": found.group(1), "copy": branch.split("/")[-1] if branch else name}
