"""The film's day: one function per shot, each on its own test desktop at its own hour. A shot starts and ends at rest, so it also works as a clip."""
import json
import os
import shutil
from pathlib import Path

from PIL import Image

from pane import BOLD, DIM, GREEN, OFF, RED
from props import sign_in
import stage
from stage import ROOT

SHOTS = {}
SCALE = {"fox": {"wide": 6, "tall": 6}, "macro": {"wide": 5, "tall": 4}, "wide": {"wide": 3, "tall": 3}}
THEMES = Path(os.environ.get("KUWAI_FILM_THEMES", "/home/kitsunekode/Depot2/kuwai-film/pictures"))
OWN = ROOT / "shell/assets/wallpapers"
PACKS = {"deep-field": "01-cosmic-cliffs", "earthlight": "11-sunrise-aurora-europe"}
READ = f"{DIM}●{OFF}"
KITTY = ("font_family Geist Mono\nwindow_padding_width 22\ncursor_blink_interval 0\nconfirm_os_window_close 0\n"
         "background_opacity 1.0\nenable_audio_bell no\n")
AGENTS = {"web": ("claude", "Faster sign-in"), "app": ("codex", "Search on phones"), "docs": ("gemini", "Billing guide")}


def shot(hour, close="wide", shapes=("wide", "tall"), views=("own",), look="water-eaves-light", day=0):
    def keep(act):
        SHOTS[act.__name__.replace("_", "-")] = {"act": act, "hour": hour, "close": close, "shapes": shapes,
                                                    "views": views, "look": look, "day": day}
        return act
    return keep


def say(s, command, patience=20):
    """Runs one command in the desktop with kuwai on its path and gives back what it said."""
    done, out = s.home / "said.done", s.home / "said.txt"
    done.unlink(missing_ok=True)
    s.jail("sh", "-c", f"cd /home/sbx; export PATH={ROOT}/bin:$PATH; ({command}) >said.txt 2>&1; touch said.done")
    s.until(command, done.exists, patience)
    return out.read_text()


def place(s, title, x, y, wide, tall):
    pick = f'window = "title:^({title})$"'
    s.lua(f'hl.dispatch(hl.dsp.window.float({{ {pick}, action = "enable" }})); '
          f"hl.dispatch(hl.dsp.window.resize({{ {pick}, x = {wide}, y = {tall} }})); "
          f"hl.dispatch(hl.dsp.window.move({{ {pick}, x = {x}, y = {y} }}))")


def window(s, title, box, size, kind, words):
    page = s.home / f"{title.replace(' ', '-').lower()}.txt"
    page.write_text(words if isinstance(words, str) else json.dumps(words))
    s.jail("kitty", "--class", "film", "--title", title, "-o", f"font_size={size}", "python3", s.here / "pane.py", kind, f"/home/sbx/{page.name}",
           window=True)
    place(s, title, *box)


def session(s, name, rows, box, size=15):
    agent, title = AGENTS[name]
    window(s, title, box, size, "session", {"key": name, "agent": agent, "rows": [f"{BOLD}{title}{OFF}\n", *rows]})


def team(s, *names, **asks):
    """What the island knows about these agents, or all three. A name with words is waiting for you with that question."""
    s.feed(*({"key": key, "agent": agent, "title": title, "state": "waiting" if asks.get(key) else "working",
              "question": asks.get(key) or ""} for key, (agent, title) in AGENTS.items() if key in (names or AGENTS)))


def cue(s, name):
    (s.run / name).touch()


CLEAN = "rm -rf dist && bun run build"
BUILD = [x for row in (f"{DIM}$ {CLEAN}{OFF}", f"{DIM}  bundling 214 modules{OFF}", f"{DIM}  dist/index.js   184 kB{OFF}") for x in (row, 0.5)]
SIGNIN = [f"{READ} Read session.ts", f"{READ} Edit session.ts  {GREEN}+18{OFF} {RED}-41{OFF}", f"{READ} Edit login.tsx    {GREEN}+6{OFF} {RED}-9{OFF}\n"]


def open_agents(s, ms=520):
    s.glide(*s.capsule("agents"), ms)
    s.wait(0.03)
    s.click()
    s.mark("open")


def hold(s, seconds=0.95):
    s.order(do="press")
    s.mark("hold")
    s.wait(seconds)
    s.order(do="release")
    s.mark("done")


CODE = """import { ponds } from "./water"

// One step, and you are in.
export async function signIn(email: string) {
  const link = await ponds.link(email)
  if (!link.fresh) throw new Error("Try again")
  return { ok: true, sent: 1, to: email }
}

export const homes = ["lake", "shore", "reeds"]
"""
VIM = ("vim.o.termguicolors=true vim.o.number=true vim.o.laststatus=0 vim.o.cmdheight=0 vim.o.ruler=false vim.o.showmode=false vim.o.swapfile=false vim.o.wrap=false "
       "vim.opt.fillchars={eob=' '} vim.opt.shortmess:append('I')\n")


MIDDLE = {"moon-reeds-dark": 0.26}


def dress(s, look="water-eaves-light", fox="lively"):
    """The desktop before the camera starts: one of kuwai's own pictures, or one of its themes."""
    s.sample_news()
    if look not in PACKS:
        middle = MIDDLE.get(look, 0.5) if tall(s) else 0.5
        with Image.open(OWN / f"{look}.webp") as picture:
            wide = picture.height * s.w / s.h
            left = min(max(0, picture.width * middle - wide / 2), picture.width - wide)
            picture.crop((round(left), 0, round(left + wide), picture.height)).save(s.home / "own.webp", quality=96)
    for theme, name in PACKS.items():
        folder = s.home / ".local/state/kuwai/wallpapers" / theme
        folder.mkdir(parents=True, exist_ok=True)
        shutil.copy(THEMES / f"{theme}-{name}.jpg", folder / f"{name}.jpg")
    vim = s.home / ".config/nvim"
    vim.mkdir(parents=True, exist_ok=True)
    (vim / "init.lua").write_text(VIM)
    (s.home / "session.ts").write_text(CODE)
    s.jail("awww-daemon", "--format", "xrgb")
    s.wait(0.6)
    first = f"kuwai look theme {look}" if look in PACKS else "kuwai look set-wallpaper /home/sbx/own.webp; kuwai appearance dark"
    say(s, f"{first}; kuwai look app kitty on; kuwai look app neovim on; kuwai set notchFox {fox}; kuwai notifs clear", 90)
    conf = s.home / ".config/kitty/kitty.conf"
    conf.write_text(KITTY + conf.read_text())


def tall(s):
    return s.h > s.w


def editor(s, box, size=15, app="editor"):
    s.jail("kitty", "--class", app, "--title", app, "-o", f"font_size={size}", "nvim", "/home/sbx/session.ts", window=True)
    place(s, app, *box)


def page(s, app, kind, words, box, size=15):
    """A window with an app name of its own, so kuwai can put it back later."""
    text = s.home / f"{app}.txt"
    text.write_text(words)
    s.jail("kitty", "--class", app, "--title", app, "-o", f"font_size={size}", "python3", s.here / "pane.py", kind, f"/home/sbx/{text.name}", window=True)
    place(s, app, *box)


def away(s):
    """The pointer waits at the edge of the picture."""
    s.glide(s.w * 0.72, s.h - 2, 60)


def edge(s):
    """Where the open panel ends on the right."""
    x, _, wide, _ = s.island()["frameBox"]
    return (s.w - min(s.w, 1120)) / 2 + x + wide


def tap(s, x, y, ms, mark, rest=0.10):
    s.glide(x, y, ms)
    s.wait(rest)
    s.mark(mark)
    s.click()


def big(s):
    say(s, "kuwai set textScale 2")
    s.wait(1)


ALLOW = 81, 154


@shot("9:41:06", close="macro")
def hello(s):
    session(s, "web", [*SIGNIN, {"cue": "ask"}, {"ask": CLEAN, "allow": BUILD, "deny": []}], (80, s.h + 40, 420, 300))
    team(s, "web")
    s.glide(s.w * 0.74, s.h * 0.74, 60)
    say(s, "kuwai set hoverDelay 400")
    s.wait(2)
    cue(s, "ask")
    team(s, "web", web=f"Allow Bash: {CLEAN}?")
    s.wait(1)
    s.ipc("test", "fox", "off")
    s.wait(3)
    s.roll()
    s.wait(0.4)
    s.mark("go")
    s.glide(s.w / 2 - 26, 23, 640)
    s.mark("notch")
    s.wait(0.42)
    s.glide(*s.capsule("agents"), 260)
    s.wait(0.05)
    s.click()
    s.mark("open")
    s.wait(0.7)
    s.glide(*s.spot(*ALLOW), 440)
    s.wait(0.06)
    hold(s)
    team(s, "web")
    s.wait(0.65)
    s.mark("leave")
    s.glide(s.w * 0.62, s.h * 0.5, 380)
    s.key("Escape")
    s.mark("shut")
    s.glide(s.w * 0.74, s.h * 0.74, 380)
    s.wait(0.1)
    s.feed()
    s.ipc("test", "fox", "done")
    s.mark("finished")
    s.wait(1.25)
    s.ipc("test", "fox", "off")
    s.mark("home")
    s.wait(3)


@shot("9:41:12", close="macro")
def ask(s):
    session(s, "web", [*SIGNIN, {"cue": "ask"}, {"ask": CLEAN, "allow": BUILD, "deny": []}], (80, s.h + 40, 420, 300))
    team(s, "web")
    s.glide(s.w * 0.30, s.h * 0.62, 60)
    say(s, "kuwai set hoverDelay 400")
    s.wait(3)
    s.roll()
    s.wait(0.6)
    cue(s, "ask")
    team(s, "web", web=f"Allow Bash: {CLEAN}?")
    s.mark("asked")
    s.wait(1.5)
    open_agents(s, 560)
    s.wait(0.7)
    s.glide(*s.spot(*ALLOW), 480)
    s.wait(0.08)
    hold(s)
    team(s, "web")
    s.glide(*s.spot(ALLOW[0] - 34, ALLOW[1] + 60), 420)
    s.wait(0.7)
    s.key("Escape")
    s.mark("shut")
    s.wait(0.55)
    s.feed()
    s.ipc("test", "fox", "done")
    s.mark("finished")
    s.wait(1.6)
    s.ipc("test", "fox", "off")
    s.wait(1.2)


def desk(s):
    """The work of the day: the code, what the tests say, a note."""
    if tall(s):
        editor(s, (40, 130, 640, 330), 14)
        page(s, "tests", "chart", "", (40, 490, 310, 230), 10)
        page(s, "notes", "still", LIST, (370, 490, 310, 230), 13)
    else:
        editor(s, (60, 120, 640, 460), 14)
        page(s, "tests", "chart", "", (730, 120, 490, 250), 16)
        page(s, "notes", "still", LIST, (730, 400, 490, 180), 16)


LIST = f"{GREEN}✓{OFF} One step to sign in\n{GREEN}✓{OFF} Search on phones\n\033[33m◆{OFF} Write the guide\n"


@shot("10:20:10")
def theme(s):
    desk(s)
    away(s)
    s.wait(3)
    s.key("SUPER+SHIFT+T")
    s.wait(3)
    s.roll()
    s.wait(0.3)
    left = edge(s) - s.island()["frameBox"][2]
    tap(s, left + (65 if tall(s) else 90), 100 if tall(s) else 120, 620, "pick")
    s.wait(0.25)
    tap(s, edge(s) - 176, 352, 480, "apply")
    s.wait(0.1)
    s.glide(s.w * 0.86, s.h - 2, 700)
    s.wait(4.6)


@shot("10:20:40", look="deep-field")
def second(s):
    desk(s)
    away(s)
    s.wait(3)
    s.roll()
    s.wait(0.3)
    s.jail("sh", "-c", f"PATH={ROOT}/bin:$PATH kuwai look theme earthlight >/dev/null 2>&1 &")
    s.mark("apply")
    s.wait(5.5)


@shot("12:02:10", look="deep-field")
def back(s):
    desk(s)
    away(s)
    s.wait(2)
    say(s, "kuwai session save")
    s.wait(1)
    s.roll()
    s.wait(1)
    s.lua('for _, w in ipairs(hl.get_windows()) do hl.dispatch(hl.dsp.window.close({ window = "address:" .. w.address })) end')
    s.mark("gone")
    s.wait(0.7)
    s.jail("sh", "-c", f"PATH={ROOT}/bin:$PATH kuwai session offer &")
    s.mark("offer")
    s.wait(1.3)
    s.glide(s.w - 283, 118, 420)
    s.mark("near")
    s.wait(0.4)
    tap(s, s.w - 283, 149, 160, "back")
    s.wait(3.5)


@shot("17:45:10", look="paper-fold-light")
def undo(s):
    away(s)
    s.wait(2)
    s.key("SUPER+CTRL+SHIFT+U")
    s.wait(4)
    s.roll()
    s.wait(0.5)
    tap(s, s.w / 2, 172, 560, "open")
    s.wait(1.5)
    s.mark("read")
    tap(s, edge(s) - 72, 301, 520, "press")
    s.wait(4.5)


@shot("17:45:10", look="paper-fold-light")
def tidy(s):
    s.jail("kitty", "--class", "editor", "--title", "editor", "-o", f"font_size={12 if tall(s) else 16}", "nvim", "/home/sbx/session.ts", window=True)
    sign_in(s.home / "Sign in.png")
    s.jail("env", "GDK_BACKEND=wayland", "python3", s.here / "picture.py", "/home/sbx/Sign in.png", "340" if tall(s) else "316", "#ded8ca", window=True)
    away(s)
    s.wait(1)
    for _ in range(3):
        s.key("SUPER+ALT+L")
        s.wait(1)
    mess = ((-130, 190, 560, 420), (250, 430, 520, 720)) if tall(s) else ((-150, 60, 760, 440), (510, 210, 560, 660))
    for title, (x, y, wide, high) in zip(("editor", "Sign in"), mess):
        s.lua(f'hl.dispatch(hl.dsp.window.resize({{ window = "title:^({title})$", x = {wide}, y = {high} }})); '
              f'hl.dispatch(hl.dsp.window.move({{ window = "title:^({title})$", x = {x}, y = {y} }}))')
    s.wait(4)
    s.roll()
    s.wait(1.3)
    s.key("SUPER+ALT+L")
    s.mark("key")
    s.wait(3)


@shot("15:12:10", look="paper-fold-light")
def slow(s):
    shim = Path(f"{s.run}.d/shims/cat")
    shim.write_text('#!/bin/sh\ncase "$1" in /proc/uptime) echo "15120.00 0.00";; *) exec /usr/bin/cat "$@";; esac\n')
    shim.chmod(0o755)
    away(s)
    s.wait(2)
    s.roll()
    s.wait(0.4)
    s.key("SUPER+A")
    s.mark("ask")
    s.until("the launcher", lambda: s.island()["frameBox"][2] > 500)
    s.wait(0.45)
    s.mark("typing")
    s.text("slow", each=0.13)
    s.mark("typed")
    s.wait(0.6)
    s.key("Return")
    s.mark("look")
    s.wait(4.6)


@shot("16:20:20", look="paper-fold-light")
def phone(s):
    s.home_network()
    sign_in(s.home / "Sign in.png")
    s.jail("env", "GDK_BACKEND=wayland", "python3", s.here / "picture.py", "/home/sbx/Sign in.png", "215", window=True)
    at = (90, 230) if tall(s) else (150, 170)
    place(s, "Sign in", *at, 215, 441)
    team(s)
    s.glide(at[0] + 150, at[1] + 330, 60)
    s.wait(3)
    s.roll()
    s.wait(0.5)
    s.order(do="press")
    s.mark("grab")
    s.wait(0.12)
    s.glide(at[0] + 200, at[1] + 270, 260)
    s.order(do="glide", **{"from": s.at}, to=(s.w / 2, 12), ms=760, w=s.w, h=s.h, bow=-30)
    s.at = (s.w / 2, 12)
    s.mark("notch")
    s.wait(0.75)
    s.glide(s.w / 2 - 78, 142, 560)
    s.mark("tile")
    s.wait(0.55)
    s.order(do="release")
    s.mark("drop")
    s.wait(1.3)
    s.glide(s.w / 2 - 169, 159, 420)
    s.wait(0.12)
    s.click()
    s.mark("trust")
    got = s.home / "phone/arrived.png"
    s.until("the picture on the phone", got.exists)
    s.wait(1.2)
    if got.read_bytes() != (s.home / "Sign in.png").read_bytes():
        raise stage.StageError("the phone got something else")
    shutil.copy(got, s.take.with_name("arrived.png"))


CHAT = f"{BOLD}Surprise party{OFF}\n\nCake at eight.\nLights off.\n\n{DIM}Don’t tell anyone.{OFF}\n"
PLAN = f"{BOLD}Plan for spring{OFF}\n\n1  Ship the new sign-in\n2  Search on phones\n3  A better billing guide\n"


@shot("17:10:12", views=("own", "theirs"), look="paper-fold-light")
def sharing(s):
    window(s, "Plan", (50, 110, 620, 300) if tall(s) else (56, 150, 630, 340), 22, "still", PLAN)
    page = s.home / "chat.txt"
    page.write_text(CHAT)
    s.jail("kitty", "--class", "Signal", "--title", "Signal", "-o", "font_size=22", "python3", s.here / "pane.py", "still", "/home/sbx/chat.txt", window=True)
    place(s, "Signal", *((50, 440, 620, 330) if tall(s) else (726, 150, 500, 340)))
    team(s)
    s.glide(s.w * 0.5, s.h * 0.97, 60)
    s.jail("sh", "-c", "kitty --class hyprland-share-picker sh -c 'sleep 1.2' >/dev/null 2>&1 &")
    s.wait(5)
    s.roll()
    s.hold_until(0.4)
    s.jail("hyprctl", "dispatch", "kuwai.share_stream(true)")
    s.mark("shared")
    s.hold_until(1.2)
    s.jail("notify-send", "-a", "Messages", "New message", "Is the cake ready?")
    s.hold_until(5.5)


@shot("23:11:50", look="moon-reeds-dark")
def night(s):
    s.any_password()
    desk(s)
    s.glide(s.w - 2, s.h - 2, 60)
    s.wait(3)
    s.roll()
    s.wait(0.5)
    s.ipc("lock", "lock")
    s.until("the lock", lambda: s.ipc("lock", "state") == "locked")
    s.mark("ring")
    s.wait(2.8)


@shot("9:41:06", close="fox", day=1)
def nine(s):
    big(s)
    s.glide(s.w - 2, s.h - 2, 60)
    s.wait(3)
    s.roll()
    s.wait(0.25)
    s.ipc("test", "fox", "finish")
    s.mark("finish")
    s.wait(2.6)
    s.ipc("test", "fox", "rest")
    s.mark("rest")
    s.wait(1.1)
    s.glide(s.w / 2 - 150, 112, 520)
    s.wait(1.15)
    s.mark("wind")
    for x, y, ms in ((s.w / 2 + 150, 84, 260), (s.w / 2 - 150, 92, 300)):
        s.glide(x, y, ms)
        s.wait(0.2)
    s.glide(s.w / 2 - 190, 134, 500)
    s.wait(2.8)
