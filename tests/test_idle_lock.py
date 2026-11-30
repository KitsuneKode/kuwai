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
        self.assertRegex(lock, r'command: \["pidof", "-q", "hyprlock"\]')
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
        self.assertIn('model: ["previous", "toggle", "next"]', media)
        self.assertNotRegex(media, r"model: \[\s*\{")

    def test_the_cards_sync_a_turn_later(self):
        notifs = read("shell/modules/lock/LockNotifs.qml")
        self.assertIn("onShownGroupsChanged: Qt.callLater(stack.syncModel)", notifs)


class SaverClockIsMeasuredByItsInk(unittest.TestCase):
    def test_the_digit_cells_come_from_the_drawn_font(self):
        face = read("shell/components/ClockFace.qml")
        self.assertIn('text: "0123456789"', face)
        self.assertRegex(face, r"lift: inkPad - Math\.floor\(hours\.baselineOffset \+ ink\.y\)")
        self.assertEqual(face.count("readonly property rect inkBox"), 3)
        stage = read("tests/ui/rehearse.qml")
        self.assertIn("item.parent.inkBox !== undefined", stage)

    def test_the_saver_has_scenes_at_both_sizes(self):
        scenes = read("tests/ui/scenes.json")
        for sid in ("saver/qhd", "saver/laptop", "saver/night", "saver/long-dark", "lock/caps", "lock/finger", "lock/locked-out", "island/caffeine", "island/budget-caffeine"):
            self.assertIn(f'"id": "{sid}"', scenes)


if __name__ == "__main__":
    unittest.main()
