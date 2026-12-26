"""The three explainers: what happens in each shot, and the edit. The scripts are in docs/design/EXPLAINERS.md, and every key and command comes from the manual."""
import json
import shutil
import subprocess

from PIL import Image

import reel
from day import OWN, READ, SHOTS, away, desk, page, place, say, tall
from pane import BOLD, DIM, GREEN, OFF, RED
from reel import CALM, LATE, LOW, OPEN, WARM
from stage import ROOT

PREVIEW = "git clone https://github.com/KitsuneKode/kuwai.git ~/Projects/kuwai && ~/Projects/kuwai/bin/kuwai-setup --preview --deps"
INSTALL = "~/Projects/kuwai/bin/kuwai-setup --deps"
REMOVE = "~/.local/share/kuwai/install.sh --uninstall"
CONNECT = "kuwai agents connect claude --answer"
FORCE, BUILD = "git push --force origin main", "rm -rf dist && bun run build"
RELEASE = "v0.4.0"
QUIET = "bind '\"\\e[57387u\":\"\"'\n"


def shot(hour, close="wide", shapes=("wide",), look="water-eaves-light", apps=(), slow=None):
    def keep(act):
        SHOTS["x-" + act.__name__.replace("_", "-")] = {"act": act, "hour": hour, "close": close, "shapes": shapes, "views": ("own",), "look": look, "day": 0,
                                                       "apps": apps, "fox": "off", "slow": slow}
        return act
    return keep


NOTE = f"{BOLD}Today{OFF}\n\n{GREEN}✓{OFF} Install kuwai\n{DIM}○{OFF} Look around\n{DIM}○{OFF} Choose a look\n"


SHORT = f"{BOLD}Today{OFF}\n\n{GREEN}✓{OFF} Install kuwai\n"


def tiled(s, app, kind, words, size):
    text = s.home / f"{app}.txt"
    text.write_text(words)
    s.jail("kitty", "--class", app, "--title", app, "-o", f"font_size={size}", "python3", s.here / "pane.py", kind, f"/home/sbx/{text.name}", window=True)


def music(s):
    """Something playing, as on most days: a picture of kuwai's own on the cover, and a made-up title."""
    with Image.open(OWN / "paper-fold-light.webp") as picture:
        side = picture.height
        picture.crop(((picture.width - side) // 2, 0, (picture.width + side) // 2, side)).resize((600, 600)).convert("RGB").save(s.home / "cover.jpg")
    s.jail("python3", s.here / "player.py", "Still Water", "Sample artist", "/home/sbx/cover.jpg", "214")


CALM_PC = """#!/bin/sh
case "$*" in *runtime_status*) ;; *) exec /usr/bin/setpriv "$@";; esac
exec /usr/bin/setpriv "$@" | awk '/^cpu/ { n[$1]++; print $1, n[$1] * 9, 0, n[$1] * 5, n[$1] * 86, 0, 0, 0, 0; fflush(); next }
/^temps/ { print "temps", 47000, 0, 100000; fflush(); next } { print; fflush() }'
"""


def calm(s):
    """The load and the warmth of a computer that isn't busy making a film."""
    shim = s.run.with_name(s.run.name + ".d") / "shims/setpriv"
    shim.write_text(CALM_PC)
    shim.chmod(0o755)


def prompt(s, folder, more=""):
    """A plain prompt in every terminal that opens."""
    (s.home / "plain.bash").write_text(f"{QUIET}PATH={ROOT}/bin:$PATH\nPS1='\\[\\e[1m\\]{folder}\\[\\e[0m\\] $ '\n")
    conf = s.home / ".config/kitty/kitty.conf"
    conf.write_text(f"font_size 16\nshell bash --rcfile /home/sbx/plain.bash\n{more}" + conf.read_text())


def code(s, size=15):
    s.jail("kitty", "--class", "editor", "--title", "editor", "-o", f"font_size={size}", "nvim", "/home/sbx/session.ts", window=True)


@shot("9:41:06", close="macro")
def notch(s):
    calm(s)
    music(s)
    s.glide(s.w * 0.7, s.h * 0.9, 60)
    s.wait(5)
    s.roll()
    s.wait(0.25)
    s.mark("go")
    s.glide(s.w / 2 + 48, 74, 900)
    s.wait(3)
    s.mark("notch")
    s.glide(s.w / 2 + 14, 12, 300)
    s.click()
    s.mark("open")
    s.wait(6)


@shot("9:42:06", apps=("kitty", "org.kde.dolphin"))
def find(s):
    prompt(s, "~")
    tiled(s, "notes", "still", NOTE, 16)
    away(s)
    s.wait(3)
    s.roll()
    s.wait(1)
    s.key("SUPER+A")
    s.mark("key")
    s.until("the launcher", lambda: s.island()["frameBox"][2] > 500)
    s.wait(1.1)
    s.mark("typing")
    s.text("terminal", each=0.12)
    s.mark("typed")
    s.wait(1.5)
    s.key("Return")
    s.mark("enter")
    s.wait(5)


@shot("9:43:06")
def choose(s):
    desk(s)
    away(s)
    s.wait(5)
    s.roll()
    s.wait(1)
    s.key("SUPER+SHIFT+T")
    s.mark("key")
    s.wait(2.3)
    s.key("Right")
    s.mark("next")
    s.wait(2.1)
    s.key("Return")
    s.mark("enter")
    s.wait(5.8)


@shot("9:44:06", look="deep-field")
def sheet(s):
    code(s)
    away(s)
    s.wait(4)
    s.roll()
    s.wait(1)
    s.key("SUPER+slash")
    s.mark("key")
    s.wait(2.6)
    s.mark("typing")
    s.text("screenshot", each=0.1)
    s.mark("typed")
    s.wait(5)


@shot("9:45:06", look="deep-field")
def order(s):
    code(s)
    tiled(s, "tests", "chart", "", 16)
    tiled(s, "notes", "still", NOTE, 16)
    away(s)
    s.wait(4)
    s.roll()
    s.wait(1.2)
    s.key("SUPER+CTRL+ALT+L")
    s.mark("key")
    s.wait(4.4)
    s.key("SUPER+CTRL+ALT+L")
    s.mark("again")
    s.wait(4)


@shot("9:46:06", look="deep-field")
def stuck(s):
    s.stand_in("*/kuwai-storage*", "exit 0")
    tools = s.home / ".local/bin"
    tools.mkdir(parents=True, exist_ok=True)
    shutil.copy(s.run.with_name(s.run.name + ".d") / "shims/python3", tools / "python3")
    (s.home / ".local/state/kuwai/seen-version").write_text((ROOT / "VERSION").read_text())
    code(s)
    tiled(s, "notes", "still", NOTE, 16)
    s.key("SUPER+CTRL+ALT+L")
    s.jail("pkill", "-KILL", "-x", "qs")
    s.key("SUPER+CTRL+ALT+BackSpace")
    s.wait(4)
    s.until("the first start", lambda: back(s), 60)
    s.glide(s.w * 0.62, s.h * 0.62, 60)
    hush(s)
    s.wait(12)
    s.jail("pkill", "-STOP", "-x", "qs")
    s.roll()
    s.wait(0.3)
    s.mark("go")
    s.glide(s.w / 2 + 30, 20, 700)
    s.wait(0.5)
    s.click()
    s.wait(0.5)
    s.click()
    s.wait(1)
    s.clock.pace(3)
    s.key("SUPER+CTRL+ALT+BackSpace")
    s.mark("key")
    s.until("the frozen one to go", lambda: not back(s), 20)
    s.mark("gone")
    s.until("the new one", lambda: back(s), 60)
    s.mark("back")
    hush(s)
    s.clock.pace(s.slow)
    s.mark("calm")
    s.wait(0.4)
    s.glide(s.w * 0.62, s.h * 0.62, 500)
    s.wait(6)


def hush(s):
    """No warnings about the computer this is filmed on, from a shell the stage didn't start itself."""
    s.until("the new shell's ear", lambda: "o" in say(s, f"WAYLAND_DISPLAY=wayland-1 qs ipc -p {ROOT}/shell call test quiet on >/dev/null 2>&1 && echo ok"), 20)


def back(s):
    """The notch is on the screen: Hyprland says so, whichever shell drew it."""
    return "kuwai-islandbar" in say(s, "hyprctl layers")


def mirror(s):
    """The release as GitHub serves it, copied beforehand: the test desktop has no network. Everything after the download is real."""
    folder = s.home / "mirror"
    git = ["git", "-C", folder]
    subprocess.run(["git", "init", "-q", "--bare", folder], check=True)
    subprocess.run([*git, "fetch", "-q", "--depth", "1", f"file://{ROOT}", f"refs/tags/{RELEASE}:refs/tags/{RELEASE}"], check=True)
    commit = subprocess.run([*git, "rev-parse", f"{RELEASE}^{{commit}}"], capture_output=True, text=True, check=True).stdout.strip()
    subprocess.run([*git, "update-ref", "refs/heads/main", commit], check=True)
    subprocess.run([*git, "symbolic-ref", "HEAD", "refs/heads/main"], check=True)


SWAP = """#!/bin/sh
n=$#
while [ "$n" -gt 0 ]; do
  a=$1; shift; n=$((n-1))
  [ "$a" != https://github.com/KitsuneKode/kuwai.git ] || a=file:///home/sbx/mirror
  set -- "$@" "$a"
done
exec /usr/bin/git "$@"
"""


def terminal(s, *before, box=(60, 60, 1160, 500), size=17):
    """A terminal on a computer that never had kuwai: a home of its own, an empty system folder, the packages already there."""
    mirror(s)
    tools = s.home / "tools"
    tools.mkdir()
    for name, script in (("git", SWAP), ("pacman", '#!/bin/sh\n[ "$1" = -Q ]\n'), ("hyprlock", "#!/bin/sh\n"), ("fc-list", "#!/bin/sh\necho Inter\nexec /usr/bin/fc-list \"$@\"\n")):
        (tools / name).write_text(script)
        (tools / name).chmod(0o755)
    (s.home / "you.bash").write_text(f"{QUIET}PS1='\\[\\e[1m\\]~\\[\\e[0m\\] $ '\ncd\n")
    env = ["env", "-i", "HOME=/home/you", "USER=you", "TERM=xterm-kitty", "LANG=C.UTF-8", "TMPDIR=/tmp", "PATH=/home/sbx/tools:/usr/bin", "KUWAI_SYSROOT=/tmp/system"]
    fonts = "mkdir -p /home/you/.config/fontconfig /home/you/.config/hypr /tmp/system; cp /home/sbx/.config/fontconfig/fonts.conf /home/you/.config/fontconfig/"
    s.jail("sh", "-c", fonts)
    s.wait(0.5)
    for command, answers in before:
        got = say(s, f"{' '.join(env)} sh -c {json.dumps(f'cd; {answers} | script -qec {json.dumps(command)} /dev/null')}", 120)
        if "Traceback" in got or "not found" in got:
            raise RuntimeError(got[-600:])
    s.jail("kitty", "--class", "terminal", "--title", "terminal", "-o", f"font_size={size}", *env, "python3", s.here / "through.py", "/tmp/system/", "/", "bash", "--rcfile", "/home/sbx/you.bash", window=True)
    place(s, "terminal", *box)


def paste(s, words):
    s.jail("wl-copy", "--", words)
    s.wait(0.3)
    s.key("CTRL+SHIFT+V")


@shot("20:10:06", look="paper-fold-light", slow=4)
def look_first(s):
    terminal(s)
    away(s)
    s.wait(3)
    s.roll()
    s.wait(0.3)
    s.mark("paste")
    paste(s, PREVIEW)
    s.wait(1.6)
    s.key("Return")
    s.mark("enter")
    s.wait(9)


@shot("20:14:06", look="paper-fold-light", slow=4)
def install(s):
    terminal(s, (PREVIEW, "true"))
    away(s)
    s.wait(3)
    s.roll()
    s.wait(0.3)
    s.mark("paste")
    paste(s, INSTALL)
    s.wait(0.9)
    s.key("Return")
    s.mark("enter")
    s.wait(3.5)
    s.text("y")
    s.mark("yes")
    s.wait(0.6)
    s.key("Return")
    s.mark("go")
    s.wait(4)
    s.text("n")
    s.key("Return")
    s.wait(0.5)
    s.text("n")
    s.key("Return")
    s.mark("last")
    s.wait(5)


@shot("20:31:06", look="paper-fold-light", slow=4)
def remove(s):
    terminal(s, (PREVIEW, "true"), (INSTALL, "printf 'y\\nn\\nn\\n'"))
    away(s)
    s.wait(3)
    s.roll()
    s.wait(0.3)
    s.mark("paste")
    paste(s, REMOVE)
    s.wait(1.3)
    s.key("Return")
    s.mark("enter")
    s.wait(6)


@shot("20:20:06", close="macro", look="paper-fold-light")
def landed(s):
    s.glide(s.w * 0.7, s.h * 0.9, 60)
    s.wait(3)
    s.roll()
    s.wait(0.2)
    s.mark("go")
    s.glide(s.w / 2 + 30, 20, 760)
    s.mark("notch")
    s.wait(5)


def agent_home(s):
    """Two agents this computer has: only their names, so kuwai lists them. Nothing of theirs runs."""
    folder = s.home / ".local/bin"
    folder.mkdir(parents=True, exist_ok=True)
    for name in ("claude", "codex"):
        (folder / name).write_text("#!/bin/sh\n")
        (folder / name).chmod(0o755)


@shot("14:05:06", shapes=("wide", "tall"), look="paper-fold-light")
def connect(s):
    agent_home(s)
    (s.home / "clip.bash").write_text(f"{QUIET}PATH={ROOT}/bin:$PATH\nPS1='\\[\\e[1m\\]web\\[\\e[0m\\] $ '\ncd\n")
    s.jail("kitty", "--class", "terminal", "--title", "terminal", "-o", f"font_size={16 if tall(s) else 20}", "bash", "--rcfile", "/home/sbx/clip.bash", window=True)
    place(s, "terminal", *((30, 200, 660, 520) if tall(s) else (140, 130, 1000, 460)))
    away(s)
    s.wait(3)
    s.roll()
    s.wait(0.3)
    s.mark("typing")
    s.text(CONNECT, each=0.045)
    s.mark("typed")
    s.wait(0.5)
    s.key("Return")
    s.mark("enter")
    s.wait(4)


def rows(s):
    work = [f"{READ} Read session.ts", f"{READ} Edit session.ts  {GREEN}+18{OFF} {RED}-41{OFF}\n"]
    return [f"{BOLD}Faster sign-in{OFF}\n", *work, {"cue": "one"}, {"ask": FORCE, "allow": [], "deny": []}, {"cue": "two"},
            {"ask": BUILD, "allow": [x for row in (f"$ {BUILD}", "  bundling 214 modules", "  dist/index.js   184 kB") for x in (f"{DIM}{row}{OFF}", 0.4)], "deny": []}]


@shot("14:06:06", close="macro", shapes=("wide", "tall"), look="paper-fold-light", slow=8)
def answer(s):
    agent_home(s)
    say(s, CONNECT)
    say(s, "kuwai set hoverDelay 400")
    script = s.home / "agent.json"
    script.write_text(json.dumps({"title": "Faster sign-in", "rows": rows(s)}))
    s.jail("kitty", "--class", "film", "--title", "claude", "-o", "font_size=12", "python3", s.here / "pane.py", "hooked", "/home/sbx/agent.json", window=True)
    place(s, "claude", *((40, 735, 460, 215) if tall(s) else (24, 150, 350, 250)))
    page(s, "notes", "still", SHORT, (40, 390, 460, 220) if tall(s) else (394, 150, 350, 250), 12)
    s.glide(s.w * 0.7, s.h * (0.38 if tall(s) else 0.9), 60)
    s.wait(4)
    s.roll()
    s.wait(0.3)
    (s.run / "one").touch()
    s.mark("asked")
    s.wait(1.8)
    s.glide(*s.capsule("agents"), 600)
    s.wait(0.05)
    s.click()
    s.mark("open")
    s.wait(1.6)
    s.mark("read")
    s.glide(*s.spot(171, 154), 460)
    s.wait(0.15)
    s.mark("deny")
    s.click()
    s.wait(2.8)
    (s.run / "two").touch()
    s.mark("again")
    s.wait(1.6)
    s.glide(*s.spot(81, 154), 460)
    s.wait(0.15)
    s.order(do="press")
    s.mark("hold")
    s.wait(0.95)
    s.order(do="release")
    s.mark("done")
    s.wait(3.5)


@shot("14:08:06", shapes=("wide", "tall"), look="paper-fold-light")
def off(s):
    agent_home(s)
    say(s, CONNECT)
    away(s)
    s.wait(2)
    s.ipc("island", "settings", "agents")
    s.wait(3)
    s.at = s.w * 0.6, 300
    for _ in range(4):
        s.ask(op="input", kind="scroll", x=s.at[0], y=s.at[1], dy=20)
        s.wait(0.3)
    s.wait(1.5)
    s.roll()
    s.wait(0.3)
    s.mark("go")
    s.glide(*((636, 410) if tall(s) else (978, 338)), 700)
    s.wait(0.35)
    s.mark("off")
    s.click()
    s.wait(0.6)
    s.glide(s.at[0] - 60, s.at[1] + 40, 500)
    s.wait(3)


TEXT = {"wide": 54, "tall": 76}


def step(take, start, end, camera, *said, shape="wide", **more):
    return dict(take="x-" + take, start=start, end=end, camera=camera, words=said, size=TEXT[shape], drift=more.pop("drift", 0.004), **more)


def pressed(names, mark, end, before=0.75):
    """The keys of one shortcut: they show, go down when the desktop gets them, and stay long enough to be read."""
    return names, f"{mark}-{before}", mark, end


FULL = [(0, 640, 0, 1280, 1.2)]
START = [
    step("notch", "go-0.1", "notch-0.05", [(0, 384, 120, 640, 1.2), ("go+0.2", 384, 60, 340, 1.4)], ("This is the notch.", "go+0.7", LATE),
         hears="A small bell", sounds=[("peek", "go+0.8", 0.8, 0.5)], chord=(CALM, 1000, [(1.6, "D5"), (3.0, "A4")])),
    step("notch", "notch-0.05", "open+5.3", [(0, 384, 60, 340, 1.2), ("open-0.1", 384, 210, 750, 1.0)], ("Click it to open it.", "notch", LATE),
         hears="A click", sounds=[("open", "open", 0.9, 0.45)], chord=(CALM, 1100, [(1.4, "F#4")])),
    step("find", "key-1.0", "enter+4.6", [(0, 640, 0, 1280, 1.2), ("key+0.2", 640, 0, 940, 1.2), ("enter+0.3", 640, 0, 1280, 1.0)], ("Find any app.", "key-0.6", LATE), keys=[pressed(("Super", "A"), "key", "typing-0.1"), pressed(("Enter",), "enter", "enter+1.2")],
         hears="Keys, then a window opens", sounds=[("press", "key", 0.7, 0.5), ("open", "key+0.1", 0.7, 0.5), ("press", "enter", 0.7, 0.5)], typed=8, chord=(WARM, 1000, [(1.2, "D5"), (4.2, "F#4")])),
    step("choose", "key-1.0", "enter+5.5", [(0, 640, 0, 1280, 1.2), ("key+0.2", 640, 0, 1080, 1.2), ("enter+0.3", 640, 0, 1280, 1.2)], ("Choose a look.", "key-0.6", LATE),
         keys=[pressed(("Super", "Shift", "T"), "key", "next-0.85"), pressed(("→",), "next", "enter-0.8", 0.55), pressed(("Enter",), "enter", "enter+1.2", 0.55)],
         hears="Keys, then a warm chord", sounds=[("press", "key", 0.7, 0.5), ("open", "key+0.1", 0.7, 0.5), ("press", "next", 0.6, 0.55), ("press", "enter", 0.7, 0.5), ("bloom", "enter+0.2", 1, 0.5)],
         chord=(OPEN, 1300, [(1.4, "D5"), (4.8, "F#5")])),
    step("sheet", "key-1.0", "typed+4.6", [(0, 640, 0, 1280, 1.2), ("key+0.2", 640, 0, 1060, 1.2)], ("Forgot a key? Look it up.", "key-0.6", LATE), keys=[pressed(("Super", "/"), "key", "typing-0.1")],
         hears="Keys", sounds=[("press", "key", 0.7, 0.5), ("open", "key+0.1", 0.7, 0.5)], typed=10, chord=(WARM, 1000, [(1.5, "A4"), (4.0, "D5")])),
    step("order", "key-1.2", "key+3.4", FULL, ("Put your windows in order.", "key-0.9", LATE), keys=[pressed(("Super", "Ctrl", "Alt", "L"), "key", "key+1.4", 0.9)],
         hears="Keys, then windows slide into place", sounds=[("press", "key", 0.7, 0.5), ("back", "key+0.12", 0.8, 0.5)], chord=(OPEN, 1000, [(1.5, "D4"), (2.9, "B4")])),
    step("order", "again-0.9", "again+3.2", FULL, ("Again, and they go back.", "again-0.6", LATE), keys=[pressed(("Super", "Ctrl", "Alt", "L"), "again", "again+1.4", 0.6)],
         hears="Keys, then windows slide back", sounds=[("press", "again", 0.7, 0.5), ("rewind", "again+0.12", 0.8, 0.5)], chord=(WARM, 900, [(1.6, "D5")])),
    step("stuck", "go-0.1", "gone+0.13", [(0, 640, 0, 1280, 1.2), ("go+0.2", 820, 0, 920, 1.4)], ("Notch stuck? Start it again.", "go+0.5", LATE), keys=[pressed(("Super", "Ctrl", "Alt", "Backspace"), "key", "gone+0.6", 0.9)],
         hears="A low tone", sounds=[("press", "key", 0.7, 0.5), ("lost", "gone", 0.9, 0.5)], chord=(LOW, 700, [(1.4, "G4")])),
    step("stuck", "calm+2.35", "calm+6.9", [(0, 820, 0, 920, 1.2), ("calm+2.55", 860, 0, 840, 1.6)], ("A few seconds later, it’s back.", "calm+2.45", LATE),
         hears="Three rising notes", sounds=[("back", "calm+2.5", 1, 0.5)], chord=(WARM, 1000, [(1.6, "D5")])),
]
TRY = [
    step("look-first", "paste-0.1", "enter+3.2", FULL, ("First, only look.", "paste+0.4", LATE), hears="A key, then text runs past", sounds=[("press", "enter", 0.7, 0.5)], chord=(LOW, 800, [(1.2, "G4"), (3.4, "B4")])),
    step("look-first", "enter+5.2", "enter+8.2", [(0, 640, 0, 1280, 1.2), ("enter+5.4", 500, 400, 860, 1.4)], ("Nothing has changed.", "enter+5.6", LATE), hears="One soft note", sounds=[("dot", "enter+5.7", 0.7, 0.5)], chord=(CALM, 900, [(1.6, "D5")])),
    step("install", "paste-0.1", "go+1.0", [(0, 640, 0, 1280, 1.2), ("enter+1.8", 500, 400, 860, 1.4)], ("It waits for your yes.", "enter+1.2", LATE), hears="Keys", sounds=[("press", "enter", 0.7, 0.5), ("press", "yes", 0.7, 0.5), ("press", "go", 0.7, 0.5)],
         chord=(WARM, 900, [(1.8, "D4"), (4.2, "F#4")])),
    step("install", "last+1.2", "last+4.6", [(0, 640, 0, 1280, 1.2), ("last+1.4", 500, 400, 860, 1.4)], ("Log out. Choose kuwai at login.", "last+1.5", LATE), hears="One soft note", sounds=[("dot", "last+1.6", 0.7, 0.5)], chord=(OPEN, 1000, [(1.4, "B4")])),
    step("landed", "go-0.1", "notch+2.6", [(0, 384, 180, 700, 1.2), ("go+0.4", 384, 90, 420, 1.6)], ("Your old desktop is still there.", "go+0.7", LATE),
         hears="A small bell", sounds=[("peek", "notch+0.1", 0.8, 0.5)], chord=(OPEN, 1200, [(1.5, "D5")])),
    step("remove", "paste-0.1", "enter+4.4", FULL, ("Changed your mind? One line.", "paste+0.3", LATE), hears="A key, then a winding back", sounds=[("press", "enter", 0.7, 0.5), ("rewind", "enter+0.3", 0.9, 0.5)],
         chord=(WARM, 900, [(1.3, "D4"), (4.0, "A4")])),
]
AGENTS = {
    "wide": [
        step("connect", "typing-0.2", "enter+3.95", FULL, ("One command connects it.", "typing+0.4", LATE), hears="Typing", typed=len(CONNECT), sounds=[("press", "enter", 0.7, 0.5)],
             chord=(WARM, 900, [(2.4, "D5"), (4.4, "F#4")])),
        step("answer", "asked-0.2", "read+0.1", [(0, 384, 150, 620, 1.2), ("asked+0.4", 384, 70, 300, 1.3), ("open-0.1", 384, 170, 640, 1.0)], ("Orange means it needs you.", "asked+0.4", "open+0.2"),
             hears="A small bell, then a click", sounds=[("dot", "asked+0.3", 0.8, 0.5), ("open", "open", 0.9, 0.45)], chord=(CALM, 1000, [(1.8, "D5")])),
        step("answer", "read-0.1", "again-0.2", [(0, 400, 158, 560, 1.2)], ("Not this one? Deny.", "read+0.05", LATE), hears="A click", sounds=[("no", "deny", 0.7, 0.55)], chord=(LOW, 900, [(1.7, "G4")])),
        step("answer", "again+0.4", "done+3.4", [(0, 400, 158, 560, 1.2)], ("Hold to allow.", "again+0.7", LATE), hears="A button is held", sounds=[("hold", "hold", 1, 0.55)], chord=(WARM, 950, [(2.8, "F#4")])),
        step("off", "go-0.1", "off+4.1", [(0, 746, 325, 800, 1.2)], ("Turn it off any time.", "go+0.3", LATE), hears="A click", sounds=[("press", "off", 0.7, 0.5)], chord=(OPEN, 1000, [(1.4, "D5")])),
    ],
    "tall": [
        step("connect", "typing-0.2", "enter+3.95", [(0, 360, 0, 720, 1.2)], ("One command", "typing+0.4", LATE), ("connects it.", "typing+0.5", LATE), shape="tall", hears="Typing", typed=len(CONNECT),
             sounds=[("press", "enter", 0.7, 0.5)], chord=(WARM, 900, [(2.4, "D5"), (4.4, "F#4")])),
        step("answer", "asked-0.2", "read+0.1", [(0, 270, 0, 540, 1.2), ("asked+0.4", 270, 0, 460, 1.3), ("open-0.1", 270, 0, 540, 1.0)], ("Orange means", "asked+0.4", LATE), ("it needs you.", "asked+0.5", LATE), shape="tall",
             hears="A small bell, then a click", sounds=[("dot", "asked+0.3", 0.8, 0.5), ("open", "open", 0.9, 0.45)], chord=(CALM, 1000, [(1.8, "D5")])),
        step("answer", "read-0.1", "again-0.2", [(0, 270, 0, 520, 1.2)], ("Not this one?", "read+0.05", LATE), ("Deny.", "read+0.15", LATE), shape="tall", hears="A click", sounds=[("no", "deny", 0.7, 0.55)],
             chord=(LOW, 900, [(1.7, "G4")])),
        step("answer", "again+0.4", "done+3.4", [(0, 270, 0, 520, 1.2)], ("Hold to allow.", "again+0.7", LATE), shape="tall", hears="A button is held", sounds=[("hold", "hold", 1, 0.55)], chord=(WARM, 950, [(2.8, "F#4")])),
        step("off", "go-0.1", "off+4.1", [(0, 400, 60, 600, 1.2)], ("Turn it off", "go+0.3", LATE), ("any time.", "go+0.4", LATE), shape="tall", hears="A click", sounds=[("press", "off", 0.7, 0.5)], chord=(OPEN, 1000, [(1.4, "D5")])),
    ],
}
REST = dict(reel.END, hears="A quiet chord", start="rest+0.2", end="wind+2.3", card="rest+0.45", drift=0, words=(), sounds=[("mark", "rest+0.6", 0.9, 0.45)], chord=(CALM, 1200, [(2.6, "A4")]))
LAST = {"wide": dict(REST, camera=[(0, 320, 180, 640, 1.2)]), "tall": dict(REST, camera=[(0, 180, 0, 360, 1.2)])}
SHOWN = {"start": {"wide": START}, "try": {"wide": TRY}, "agents": AGENTS}
GUIDES = {name: {shape: [*steps, LAST[shape]] for shape, steps in shapes.items()} for name, shapes in SHOWN.items()}


def entries(name, shape):
    return GUIDES[name][shape] if name in GUIDES else reel.entries(name, shape)
