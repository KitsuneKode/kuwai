"""The launch film's day: one function per shot, each on its own test desktop at its own hour."""
import json
import shutil

from pane import BOLD, DIM, GREEN, OFF, RED
from props import sign_in
import stage
from stage import ROOT

SHOTS = {}
SCALE = {"macro": {"wide": 5, "tall": 4}, "wide": {"wide": 3, "tall": 3}}
READ, GONE = f"{DIM}●{OFF}", f"{GREEN}✓{OFF}"
KITTY = ("font_family Geist Mono\nwindow_padding_width 22\ncursor_blink_interval 0\nconfirm_os_window_close 0\n"
         "background_opacity 1.0\nenable_audio_bell no\n")
AGENTS = {"web": ("claude", "Faster sign-in"), "app": ("codex", "Search on phones"), "docs": ("gemini", "Billing guide")}


def shot(hour, close="wide", shapes=("wide", "tall"), views=("own",), look="light", day=0, slow=8):
    def keep(act):
        SHOTS[act.__name__.replace("_", "-")] = {"act": act, "hour": hour, "close": close, "shapes": shapes,
                                                    "views": views, "look": look, "day": day, "slow": slow}
        return act
    return keep


def say(s, command, patience=20):
    """Runs one command in the desktop with kuwai on its path and gives back what it said."""
    done, out = s.home / "said.done", s.home / "said.txt"
    done.unlink(missing_ok=True)
    s.jail("sh", "-c", f"cd /home/sbx; export PATH={ROOT}/bin:$PATH; ({command}) >said.txt 2>&1; touch said.done")
    s.until(command, done.exists, patience)
    return out.read_text()


def dress(s, look="light"):
    for part in ("light", "dark"):
        shutil.copy(stage.WALLS / f"01-still-pond-{part}.webp", s.home / f"pond-{part}.webp")
    s.jail("awww-daemon", "--format", "xrgb")
    s.wait(0.6)
    now = "dark" if look == "dark" else "light"
    say(s, f"kuwai look set-wallpaper /home/sbx/pond-{now}.webp; kuwai look set-day-night day /home/sbx/pond-light.webp;"
           f"kuwai look set-day-night night /home/sbx/pond-dark.webp; kuwai appearance {look}; kuwai set wallTransition sweep;"
           f"kuwai set wallDayNight {str(look == 'auto').lower()}; kuwai look app kitty on; kuwai notifs clear")
    conf = s.home / ".config/kitty/kitty.conf"
    conf.write_text(KITTY + conf.read_text())


def place(s, title, x, y, wide, tall):
    pick = f'window = "title:^({title})$"'
    s.lua(f'hl.dispatch(hl.dsp.window.float({{ {pick}, action = "enable" }})); '
          f"hl.dispatch(hl.dsp.window.resize({{ {pick}, x = {wide}, y = {tall} }})); "
          f"hl.dispatch(hl.dsp.window.move({{ {pick}, x = {x}, y = {y} }}))")


def focus(s, title):
    s.lua(f'hl.dispatch(hl.dsp.focus({{ window = "title:^({title})$" }}))')


def window(s, title, box, size, kind, words):
    page = s.home / f"{title.replace(' ', '-').lower()}.txt"
    page.write_text(words if isinstance(words, str) else json.dumps(words))
    s.jail("kitty", "--class", "film", "--title", title, "-o", f"font_size={size}", "python3", s.here / "pane.py", kind, f"/home/sbx/{page.name}",
           window=True)
    place(s, title, *box)


def note(s, words, box, size=15):
    window(s, "Release notes", box, size, "paper", f"{BOLD}Release notes{OFF}\n\n{words}")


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


ALLOW, DENY = (81, 154), (193, 154)


@shot("9:41:06", close="macro")
def hook(s):
    session(s, "web", [*SIGNIN, {"cue": "ask"}, {"ask": CLEAN, "allow": BUILD, "deny": []}], (80, s.h - 60, 420, 300))
    team(s, "web")
    s.glide(s.w * 0.12, s.h * 0.7, 60)
    say(s, "kuwai set hoverDelay 400")
    s.wait(3)
    s.roll()
    s.wait(0.6)
    cue(s, "ask")
    team(s, "web", web=f"Allow Bash: {CLEAN}?")
    s.mark("asked")
    s.wait(1.7)
    open_agents(s, 640)
    s.wait(0.75)
    s.glide(*s.spot(*ALLOW), 520)
    hold(s)
    team(s, "web")
    s.glide(*s.spot(ALLOW[0] - 34, ALLOW[1] + 36), 420)
    s.wait(0.8)


@shot("9:41:24")
def build(s):
    tall = s.h > s.w
    paper, desk = ((50, 730, 620, 350), (50, 290, 620, 410)) if tall else ((70, 300, 520, 330), (650, 220, 560, 410))
    session(s, "web", [*SIGNIN, {"cue": "ask"}, {"ask": CLEAN, "allow": [*BUILD, f"{GONE} Build passed"], "deny": []}], desk, 15)
    note(s, "Signing in takes one step now.\n", paper, 17)
    team(s, "web")
    focus(s, "Release notes")
    s.wait(1)
    cue(s, "ask")
    team(s, "web", web=f"Allow Bash: {CLEAN}?")
    s.wait(1)
    open_agents(s, 200)
    s.wait(1)
    s.glide(*s.spot(*ALLOW), 260)
    s.wait(0.5)
    s.roll()
    s.wait(0.1)
    hold(s)
    team(s, "web")
    s.wait(0.5)
    s.key("Escape")
    s.mark("shut")
    s.wait(0.25)
    s.glide(paper[0] + paper[2] * 0.8, paper[1] + paper[3] * 0.72, 460)
    s.mark("typing")
    s.text("Old links still work.", each=0.07)
    s.mark("typed")
    s.wait(1.6)


QUESTION = [f"{BOLD}Which page first?{OFF}", "  1  Orders", "  2  People"]


@shot("10:52:20")
def three(s):
    tall = s.h > s.w
    at = {"app": (40, 330, 640, 290), "web": (40, 640, 640, 290), "docs": (40, 950, 640, 290)} if tall else {
        "app": (36, 262, 388, 340), "web": (446, 262, 388, 340), "docs": (856, 262, 388, 340)}
    session(s, "web", [f"{READ} Read login.tsx", 0.6, f"{READ} Edit login.tsx    {GREEN}+12{OFF} {RED}-30{OFF}", {"cue": "go"}, 0.5,
                       f"{READ} Run the sign-in tests", 0.9, f"{GONE} 48 tests passed"], at["web"])
    session(s, "docs", [f"{READ} Read billing.md", 0.6, f"{READ} Edit billing.md   {GREEN}+22{OFF} {RED}-8{OFF}", {"cue": "go"}, 1.2,
                        f"{READ} Edit refunds.md   {GREEN}+9{OFF} {RED}-2{OFF}", {"cue": "next"}, f"\n{BOLD}Keep the old prices?{OFF}\n  1  Yes\n  2  No\a"], at["docs"])
    page = s.home / "app.json"
    page.write_text(json.dumps({"rows": [f"{BOLD}Search on phones{OFF}\n", f"{READ} Read search.tsx", f"{READ} Edit results.tsx  {GREEN}+31{OFF} {RED}-12{OFF}",
                                         {"cue": "wait"}, "\n" + "\n".join(QUESTION) + "\a", {"key": [f"\n{READ} Start with People", 0.4,
                                                                                                  f"{READ} Edit people.tsx   {GREEN}+18{OFF} {RED}-4{OFF}"]}]}))
    s.jail("kitty", "--class", "film", "--title", "Search on phones", "-o", "font_size=15", "python3", s.here / "pane.py", "session", "/home/sbx/app.json",
           window=True)
    place(s, "Search on phones", *at["app"])
    focus(s, "Faster sign-in")
    team(s)
    s.glide(s.w * 0.5, s.h * 0.97, 60)
    s.wait(3)
    s.roll()
    s.wait(0.3)
    cue(s, "go")
    s.wait(0.9)
    cue(s, "wait")
    team(s, app="Which page first?")
    s.mark("asked")
    s.wait(1.5)
    s.key("SUPER+Escape")
    s.mark("jump")
    s.wait(1.1)
    s.key("2")
    s.mark("answer")
    team(s)
    s.wait(0.9)
    cue(s, "next")
    team(s, docs="Keep the old prices?")
    s.mark("next")
    s.wait(0.9)
    s.key("SUPER+Escape")
    s.mark("again")
    s.wait(1.5)


@shot("11:38:10", close="macro")
def deny(s):
    push = "git push --force origin main"
    session(s, "docs", [{"cue": "ask"}, {"ask": push, "allow": [], "deny": []}], (80, s.h - 40, 420, 300))
    team(s, "docs")
    s.glide(s.w * 0.62, s.h * 0.72, 60)
    s.wait(2)
    cue(s, "ask")
    team(s, "docs", docs=f"Allow Bash: {push}?")
    s.wait(1)
    open_agents(s, 200)
    s.wait(0.4)
    s.glide(s.w * 0.66, s.h * 0.62, 200)
    s.wait(1.2)
    s.roll()
    s.wait(0.5)
    s.glide(*s.spot(*DENY), 560)
    s.wait(0.1)
    s.mark("press")
    s.click()
    s.wait(0.1)
    team(s, "docs")
    s.wait(1.9)


@shot("14:20:15", slow=14)
def snap(s):
    tall = s.h > s.w
    note(s, "Signing in takes one step now.\nOld links still work.\n", (70, 220, 540, 330), 17)
    session(s, "app", [f"{READ} Edit people.tsx   {GREEN}+18{OFF} {RED}-4{OFF}", f"{READ} Edit results.tsx  {GREEN}+7{OFF} {RED}-3{OFF}",
                       f"{GONE} Search works on phones"], (330, 280, 560, 330), 17)
    team(s)
    s.glide(620, 420, 60)
    s.wait(3)
    s.roll()
    s.jail("sh", "-c", "wtype -M logo -s 3600 -m logo &")
    s.wait(0.35)
    s.order(do="press")
    s.wait(0.1)
    s.mark("throw")
    s.order(do="glide", **{"from": s.at}, to=(s.w - 3, 400), ms=640, w=s.w, h=s.h, curve="throw", bow=24)
    s.at = (s.w - 3, 400)
    s.mark("edge")
    s.wait(1.0)
    s.order(do="release")
    s.mark("land")
    s.wait(1.6)


@shot("13:07:20", slow=10)
def phone(s):
    tall = s.h > s.w
    s.home_network()
    sign_in(s.home / "Sign in.png")
    s.jail("env", "GDK_BACKEND=wayland", "python3", s.here / "picture.py", "/home/sbx/Sign in.png", "215", window=True)
    at = (90, 620) if tall else (120, 190)
    place(s, "Sign in", *at, 215, 441)
    if not tall:
        session(s, "app", [f"{READ} Edit people.tsx   {GREEN}+18{OFF} {RED}-4{OFF}", f"{READ} Edit results.tsx  {GREEN}+7{OFF} {RED}-3{OFF}"], (690, 300, 520, 330), 17)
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
    s.wait(0.6)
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


STUDIO = r"""
mkdir -p .ssh studio; chmod 700 .ssh
ssh-keygen -q -t ed25519 -N '' -f .ssh/id; ssh-keygen -q -t ed25519 -N '' -f studio/host
cp .ssh/id.pub .ssh/authorized_keys; chmod 600 .ssh/authorized_keys
printf '%s\n' 'HostKey /home/sbx/studio/host' 'UsePAM no' 'SetEnv LANG=C.UTF-8' 'PasswordAuthentication no' 'StrictModes no' 'PrintMotd no' 'PrintLastLog no' \
  'AuthorizedKeysFile /home/sbx/.ssh/authorized_keys' > studio/sshd
printf 'Host studio\n  HostName 127.0.0.1\n  Port 2222\n  User sbx\n  IdentityFile ~/.ssh/id\n' > .ssh/config
echo "[127.0.0.1]:2222 $(cut -d' ' -f1,2 studio/host.pub)" > .ssh/known_hosts
printf 'set -g status off\nset -g default-terminal xterm-256color\n' > .tmux.conf
"""


@shot("15:46:10")
def computers(s):
    tall = s.h > s.w
    say(s, STUDIO)
    s.jail("sh", "-c", f"exec python3 {s.here / 'studio.py'} /home/sbx/studio")
    s.until("the other computer", (s.home / "studio/pid").exists)
    say(s, f"LANG=C.UTF-8 tmux -u new-session -d -s kuwai -x 90 -y 30 'python3 {s.here / 'pane.py'} tests'")
    s.jail("sh", "-c", f"PATH={ROOT}/bin:$PATH exec kitty --class film --title studio -o font_size=17 kuwai-computers open studio", window=True)
    place(s, "studio", *((50, 330, 620, 480) if tall else (210, 230, 844, 390)))
    team(s, "web", "docs")
    s.glide(s.w * 0.5, s.h * 0.97, 60)
    s.wait(4)
    live = s.run / "kuwai/computers.json"
    linked = lambda: (json.loads(live.read_text())["computers"].get("studio") or {}).get("link")
    s.until("the connection", lambda: linked() == "on")
    s.roll()
    s.wait(1.0)
    studio = (s.home / "studio/pid").read_text()
    s.jail("kill", "-USR1", studio)
    s.mark("cut")
    s.wait(1.6)
    s.jail("kill", "-USR2", studio)
    s.mark("back")
    s.until("the way back", lambda: linked() == "on", 12)
    s.mark("home")
    s.wait(3.2)


CHAT = f"{BOLD}Alex{OFF}\n\nDinner at eight?\n\n{DIM}You{OFF}\nYes! Don’t tell Sam,\nit’s a surprise.\n"
PLAN = f"{BOLD}Plan for spring{OFF}\n\n1  Ship the new sign-in\n2  Search on phones\n3  A better billing guide\n"


@shot("16:30:12", views=("own", "theirs"))
def sharing(s):
    tall = s.h > s.w
    window(s, "Plan", (50, 200, 620, 400) if tall else (56, 96, 630, 496), 22, "still", PLAN)
    page = s.home / "chat.txt"
    page.write_text(CHAT)
    s.jail("kitty", "--class", "Signal", "--title", "Signal", "-o", "font_size=22", "python3", s.here / "pane.py", "still", "/home/sbx/chat.txt", window=True)
    place(s, "Signal", *((50, 660, 620, 460) if tall else (726, 96, 500, 496)))
    team(s)
    s.glide(s.w * 0.5, s.h * 0.97, 60)
    s.jail("sh", "-c", "kitty --class hyprland-share-picker sh -c 'sleep 1.2' >/dev/null 2>&1 &")
    s.wait(5)
    s.roll()
    s.hold_until(0.4)
    s.jail("hyprctl", "dispatch", "kuwai.share_stream(true)")
    s.mark("shared")
    s.hold_until(1.2)
    s.jail("notify-send", "-a", "Messages", "Sam", "Are you two hiding something?")
    s.hold_until(5.5)


@shot("19:58:20", look="auto", slow=16)
def dusk(s):
    tall = s.h > s.w
    note(s, "Signing in takes one step now.\nOld links still work.\nSearch works on phones.\n", (50, 740, 620, 340) if tall else (70, 290, 530, 330), 17)
    session(s, "docs", [f"{READ} Edit billing.md   {GREEN}+22{OFF} {RED}-8{OFF}", f"{READ} Edit refunds.md   {GREEN}+9{OFF} {RED}-2{OFF}\n",
                        f"{GONE} Billing guide is ready"], (50, 370, 620, 340) if tall else (680, 220, 530, 330), 17)
    team(s, "docs")
    s.glide(s.w * 0.5, s.h * 0.97, 60)
    s.wait(3)
    s.clock.turn_to("19:59:55")
    s.wait(1.6)
    s.roll()
    s.mark("start")
    s.marks["night"] = round(s.seen() + s.clock.until("20:00:00"), 3)
    s.wait(s.clock.until("20:00:00") + 5.0)


@shot("23:12:20", look="dark", slow=14)
def lock(s):
    s.any_password()
    s.glide(s.w - 2, s.h - 2, 60)
    s.wait(3)
    s.roll()
    s.wait(0.5)
    s.ipc("lock", "lock")
    s.until("the lock", lambda: s.ipc("lock", "state") == "locked")
    s.mark("ring")
    s.wait(2.6)


@shot("7:30:10", day=1, slow=14)
def morning(s):
    s.any_password()
    s.glide(s.w - 2, s.h - 2, 60)
    s.wait(3)
    s.ipc("lock", "lock")
    s.until("the lock", lambda: s.ipc("lock", "state") == "locked")
    s.wait(2.5)
    s.roll()
    s.wait(0.3)
    s.text("sample", each=0.09)
    s.wait(0.2)
    s.key("Return")
    s.mark("open")
    s.until("the desktop", lambda: s.ipc("lock", "state") == "unlocked")
    s.wait(3.5)
