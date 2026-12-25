import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(p):
    return (ROOT / p).read_text()


class LockNeverStuck(unittest.TestCase):
    def test_a_slow_shell_that_is_already_locking_gets_no_second_locker(self):
        ctl = read("bin/kuwai-ctl")
        body = ctl[ctl.index("    lock)\n"):ctl.index("    fade)")]
        self.assertRegex(body, r"if ipc lock lock 2>/dev/null; then\n\s+:\n\s+elif \[ -e \"\$flag\" \] && \[ -n \"\$\(qs list")
        self.assertLess(body.index("elif [ -e \"$flag\" ]"), body.index("fallback_lock_start"))

    def test_the_shell_stands_down_when_hyprlock_holds_the_lock(self):
        lock = read("shell/modules/lock/Lock.qml")
        self.assertRegex(lock, r"running: root\.locked && !root\.secure && !root\.leaving\n\s+onTriggered: otherLocker\.running = true")
        self.assertIn('command: [Paths.bin + "/kuwai-lock-recover", "--confirmed"]', lock)
        self.assertRegex(lock, r"if \(code !== 0 \|\| !root\.locked \|\| root\.secure\) return;")

    def test_a_restart_while_locked_does_not_flash_hyprlands_warning(self):
        system = read("hypr/kuwai/system.lua")
        m = re.search(r"lockdead_screen_delay = (\d+),", system)
        self.assertIsNotNone(m)
        self.assertGreaterEqual(int(m.group(1)), 3000)
        self.assertLessEqual(int(m.group(1)), 5000, "Hyprland 0.57 refuses more than 5000")
        self.assertIn("allow_session_lock_restore = true", system)


class LockListsNeverRebuildInADestructor(unittest.TestCase):
    def test_the_transport_model_is_fixed(self):
        media = read("shell/modules/lock/LockMedia.qml")
        self.assertIn('model: ["previous", "toggle", "next"]', read("shell/modules/lock/LockTransport.qml"))
        self.assertNotRegex(media, r"model: \[\s*\{")

    def test_the_cards_sync_a_turn_later(self):
        notifs = read("shell/modules/lock/LockNotifs.qml")
        self.assertIn("onShownGroupsChanged: Qt.callLater(stack.syncModel)", notifs)


class OneClockOnThreeScreens(unittest.TestCase):
    def test_the_login_and_the_saver_draw_the_locks_clock(self):
        stand = read("shell/modules/lock/LockStand.qml")
        self.assertIn("LockClock {", stand)
        self.assertIn("Faces.drawn(Settings.lockFace, Settings.lockFaceLook", stand)
        for path in ("shell/modules/lock/LockFace.qml", "shell/modules/lock/LockStand.qml"):
            for shared in ("Faces.clockPx(", "Faces.placeOf(", "Faces.dateScaleOf("):
                self.assertIn(shared, read(path))
        for path in ("shell/modules/lock/GreeterView.qml", "shell/modules/screensaver/SaverClock.qml"):
            self.assertIn("LockStand {", read(path))
            self.assertIn("stand.spot" if "Saver" in path else "spot.x", read(path))

    def test_the_password_block_is_one_component(self):
        for path in ("shell/modules/lock/GreeterView.qml", "shell/modules/lock/LockView.qml"):
            source = read(path)
            self.assertIn("LockEntry {", source)
            self.assertIn("Theme.lockEntryFoot", source)
            self.assertNotIn("PasswordPill {", source)

    def test_the_login_screen_gets_the_chosen_face(self):
        sync = read("greeter/sync")
        self.assertIn('"lockFace","lockFaceLook"', sync)

    def test_the_saver_has_scenes_at_both_sizes(self):
        scenes = read("tests/ui/scenes.json")
        for sid in ("saver/qhd", "saver/laptop", "saver/night", "saver/long-dark", "lock/caps", "lock/finger", "lock/locked-out", "island/caffeine", "island/budget-caffeine", "island/caffeine-stay"):
            self.assertIn(f'"id": "{sid}"', scenes)


class LockEntrance(unittest.TestCase):
    def test_the_entrance_waits_for_the_lock_to_show(self):
        view = read("shell/modules/lock/LockView.qml")
        self.assertIn("property real u: preview ? 0 : 1", view)
        self.assertRegex(view, r"function onSecureChanged\(\) \{ if \(view\.lock\.secure\) view\.enter\(\); \}")
        self.assertRegex(view, r"id: enterAnim\n\s+target: view; property: \"u\"; to: 0\n\s+duration: Theme\.reduceMotion \? Theme\.enterMs : Theme\.lockEnterMs")
        self.assertRegex(view, r"Timer \{ id: enterWait;[^}]*onTriggered: view\.enter\(\) \}")
        self.assertNotRegex(view, r"NumberAnimation on (reveal|u) \{", "no clock that starts when the view is made")
        self.assertRegex(view, r"source: !view\.preview \|\| view\.u > 0 \? view\.desktopSource : \"\"\n[^\n]*\n[^\n]*\n\s+asynchronous: true")
        self.assertIn("if (!preview && needSharp && !sharpSettled && enterWait.running) { enterQueued = true; return; }", view)
        self.assertIn("onSharpSettledChanged: if (sharpSettled && enterQueued) enter()", view)
        island = read("shell/modules/lock/LockIsland.qml")
        self.assertIn("onEnteredChanged: lockMoment()", island)
        self.assertIn('LockIsland { id: lockIsland; lock: view.lock; hush: view.notifs.mode === "off"; preview: view.preview; entered: view.entered; resting: view.resting; screenName: view.screenName }', view)
        self.assertLess(view.index("LockRest { id: rest;"), view.index("LockIsland { id: lockIsland;"), "the island draws above the rest")


class CaffeineIsQuiet(unittest.TestCase):
    def test_the_cup_is_news_for_a_moment_then_lives_in_the_hover(self):
        rest = read("shell/modules/island/IslandRest.qml")
        self.assertIn('if (activitiesHere && Caffeine.on && Caffeine.news && !splitHere && !Caffeine.holdsUnlocked) want.push("caffeine");', rest)
        self.assertLess(rest.index('if (privacyOn) want.push("privacy");'), rest.index('if (activitiesHere && Caffeine.holdsUnlocked && !splitHere) want.push("caffeine");'))
        split = read("shell/modules/island/IslandSplit.qml")
        self.assertIn("property bool caffeineHidden: !Caffeine.news", split)
        caf = read("shell/services/Caffeine.qml")
        self.assertIn("onOnChanged: { news = on && loaded;", caf)
        self.assertIn("interval: Theme.markNewsMs", caf)
        hover = read("shell/modules/island/IslandHover.qml")
        self.assertIn('"until " + Dates.time(new Date(Caffeine.until))', hover)


if __name__ == "__main__":
    unittest.main()
