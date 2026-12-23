"""The clips. Each scene is a function that dresses a stage, rolls the camera and acts; see docs/design/SITE-2.md to add one."""
import time

SCENES = {}


def scene(name, about, poster, scale, wipe=None, held=None):
    def add(act):
        SCENES[name] = {"act": act, "about": about, "poster": poster, "scale": scale, "wipe": wipe, "held": held}
        return act
    return add


NOTES = "\033[1mRelease notes\033[0m\n\nSigning in takes one step now.\n"


CLAUDE = {"key": "a1", "agent": "claude", "title": "Refactor the sign-in flow", "cwd": "~/Projects/web", "state": "working"}


@scene("ask", "An agent asks for permission and is answered from the island. The note you were writing keeps the keyboard.", poster=4.4,
       scale={"wide": 2, "tall": 2})
def ask(s):
    tall = s.h > s.w
    writing = (s.w * 0.3, s.h * 0.3) if tall else (s.w * 0.2, s.h * 0.5)
    s.wallpaper("milky.jpg")
    if tall:
        s.key("SUPER+CTRL+ALT+L")
    s.window("paper", NOTES, title="notes", size=12)
    s.window("agent", title="claude", size=11)
    s.feed(CLAUDE)
    s.key("SUPER+Up" if tall else "SUPER+Left")
    s.glide(*writing, 60)
    time.sleep(5)
    s.roll()
    s.say("Claude needs a yes. You’re writing.")
    time.sleep(0.3)
    (s.run / "ask").touch()
    s.feed(dict(CLAUDE, state="waiting", question="Allow Bash: rm -rf dist && bun run build?"))
    s.glide(*s.capsule("agents"), 650)
    time.sleep(0.2)
    s.click()
    time.sleep(0.9)
    s.say("Read it. Hold to allow.")
    s.glide(*s.spot(81, 154), 480)
    time.sleep(0.4)
    s.hold(1.0)
    s.feed(CLAUDE)
    s.until("the agent to hear yes", (s.run / "answered").exists, 5)
    s.say("It ran. You never left your note.")
    time.sleep(0.5)
    s.glide(s.w / 2 - 120, 150, 260)
    s.key("Escape")
    s.glide(*writing, 420)
    s.text("Old links still work.", each=0.04)
    time.sleep(1.4)


@scene("one-shape", "The island is one shape: the clock grows into the launcher, controls and the player, then folds away.", poster=3.4,
       scale={"wide": 1.5, "tall": 1.5})
def one_shape(s):
    s.only_apps("kitty", "firefox", "org.kde.dolphin")
    s.wallpaper("aurora.jpg")
    s.cover("milky.jpg")
    s.sample_screen(72)
    s.glide(s.w * 0.5, s.h * 0.92, 60)
    for panel in ("launcher", "controls", "media"):
        s.ipc("island", "open", panel)
        time.sleep(1.2)
    s.ipc("island", "close")
    time.sleep(3)
    s.roll()
    s.say("This is a clock.")
    time.sleep(0.7)
    s.key("SUPER+A")
    s.say("It’s also the launcher.")
    time.sleep(0.7)
    s.text("=1440*1.25", each=0.03)
    time.sleep(1.4)
    s.key("SUPER+CTRL+Space")
    s.say("And your controls.")
    s.jail("python3", s.here / "player.py", "Milky Way", "Sample artist", "/home/sbx/cover.jpg", "214")
    time.sleep(2.2)
    s.ipc("island", "open", "media")
    s.say("And your music.")
    time.sleep(2.2)
    s.ipc("island", "close")
    s.say("One shape. It folds away.")
    time.sleep(1.8)


def turned(s, light):
    look = s.home / ".local/state/kuwai/look/appearance"
    s.until("the look to turn", lambda: look.exists() == light, 4)


@scene("dark-to-light", "One switch turns the panels and the open app from dark to light.", poster=2.9, scale={"wide": 1.5, "tall": 1.2})
def dark_to_light(s):
    s.wallpaper("aurora.jpg")
    s.jail("gsettings", "set", "org.gnome.desktop.interface", "color-scheme", "prefer-dark")
    (s.home / "notes.txt").write_text("Signing in takes one step now.\nOld links still work.\n")
    s.jail("env", "ADW_DISABLE_PORTAL=1", "zenity", "--text-info", "--filename=/home/sbx/notes.txt", "--title=Release notes",
           "--width=640", "--height=480", window=True)
    s.ipc("island", "settings", "appearance")
    s.glide(s.w / 2 + 120, 230, 60)
    time.sleep(4)
    s.roll()
    s.say("One switch.")
    s.glide(*s.spot(168, 115), 380)
    s.click()
    turned(s, True)
    time.sleep(1.6)
    s.say("Your apps turn with it.")
    s.key("Escape")
    time.sleep(2.0)
    s.ipc("island", "settings", "appearance")
    s.say("And back.")
    time.sleep(1.0)
    s.glide(*s.spot(222, 115), 380)
    s.click()
    turned(s, False)
    time.sleep(1.1)
    s.key("Escape")
    time.sleep(1.4)


CHAT = "\033[1mAlex\033[0m\n\nDinner at eight?\n\n\033[38;5;245mYou\033[0m\nYes! Don’t tell Sam,\nit’s a surprise.\n"
PLAN = "\033[1mQ1 plan\033[0m\n\n1  Ship the new sign-in\n2  Move billing over\n3  Hire for support\n"


@scene("sharing", "The same moment, twice: your own screen, and the one people see while you share it.", poster=5.6,
       scale={"wide": 1.5, "tall": 1.5}, wipe=[(0.9, 1), (1.5, 0), (4.0, 0), (4.6, 0.5), (8.2, 0.5), (8.8, 1)])
def sharing(s):
    tall = s.h > s.w
    s.wallpaper("milky.jpg")
    s.window("still", PLAN, title="plan", size=17)
    s.window("still", CHAT, app="Signal", title="Signal", size=17)
    s.jail("notify-send", "-a", "Messages", "Sam", "Are you two hiding something?")
    s.glide(s.w * 0.25, s.h * (0.25 if tall else 0.9), 60)
    s.jail("sh", "-c", "kitty --class hyprland-share-picker sh -c 'sleep 1.2' >/dev/null 2>&1 &")
    time.sleep(6)
    s.jail("hyprctl", "dispatch", "kuwai.share_stream(true)")
    time.sleep(3.4)
    s.roll()
    s.say("Your screen, while you share it.")
    s.hold_until(1.1)
    s.say("Their view of it.")
    s.hold_until(2.4)
    s.ipc("center", "open", "notifications", "")
    s.hold_until(4.3)
    s.say("Left is you. Right is everyone else.")
    s.hold_until(8.4)
    s.say("You still see it all.")
    s.hold_until(10.6)


@scene("lock", "The lock screen by keyboard alone: power, back to the password, and in.", poster=5.0, scale={"wide": 1.5, "tall": 1.5})
def lock(s):
    s.wallpaper("milky.jpg")
    s.window("paper", NOTES, title="notes")
    s.any_password()
    s.glide(s.w - 2, s.h - 2, 60)
    time.sleep(4)
    now = lambda: s.report("lock", "keys")
    s.roll()
    s.say("Lock it.")
    time.sleep(0.4)
    s.ipc("lock", "lock")
    s.until("the lock", lambda: s.ipc("lock", "state") == "locked")
    time.sleep(1.6)
    s.say("Sleep, restart, shut down: all on the keyboard.")
    s.key("shift+Tab")
    s.key("Return")
    s.until("the power menu", lambda: now().get("menu"))
    for _ in range(3):
        time.sleep(0.45)
        s.key("Down")
    time.sleep(0.6)
    s.say("Just start typing to get back in.")
    s.text("sample", each=0.05)
    time.sleep(0.3)
    s.key("Return")
    s.until("the desktop", lambda: s.ipc("lock", "state") == "unlocked")
    time.sleep(2.6)
