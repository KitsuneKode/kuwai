pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "ringing.mjs" as Ringing

Singleton {
    id: root

    readonly property var cues: ({
        connect: "/usr/share/sounds/freedesktop/stereo/device-added.oga",
        disconnect: "/usr/share/sounds/freedesktop/stereo/device-removed.oga",
        charge: "/usr/share/sounds/freedesktop/stereo/power-plug.oga",
        screenshot: "/usr/share/sounds/freedesktop/stereo/camera-shutter.oga",
        voiceStart: "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga",
        voiceDone: "/usr/share/sounds/freedesktop/stereo/complete.oga",
        alert: "/usr/share/sounds/freedesktop/stereo/dialog-warning.oga",
        timer: "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"
    })

    property var lastPlayed: ({})
    function play(cue, force) {
        if (!force && (Saver.away || Notifs.muted || GameSession.playing)) return false;
        const path = cues[cue] || "";
        if (!path) return false;
        const now = Date.now();
        if (!force && lastPlayed[cue] && now - lastPlayed[cue] < 150) return false;
        lastPlayed = Object.assign({}, lastPlayed, { [cue]: now });
        Quickshell.execDetached([
            "sh", "-c",
            '[ -r "$1" ] || exit 0; command -v pw-play >/dev/null && exec pw-play "$1"; command -v paplay >/dev/null && exec paplay "$1"',
            "sound", path
        ]);
        return true;
    }

    readonly property string soundDir: Quickshell.env("KUWAI_RING_SOUNDS") || Ringing.SOUNDS
    property string ringing: ""
    property var ringPlan: null
    property int ringLeft: 0
    property int rings: 0

    function ring(kind) {
        if (!Ringing.known(kind) || !Ringing.yields(ringing, kind)) return false;
        ringGap.stop();
        ringer.running = false;
        ringPlan = Ringing.plan(kind, Notifs.muted, soundDir);
        ringLeft = ringPlan.times;
        ringing = kind;
        Qt.callLater(ringOnce);
        return true;
    }
    function hush(kind) {
        if (kind && ringing !== kind) return;
        ringing = "";
        ringLeft = 0;
        ringGap.stop();
        ringer.running = false;
    }
    function ringOnce() {
        if (!ringing || !ringPlan) return;
        rings++;
        ringer.command = Ringing.argv(ringPlan);
        ringer.running = true;
    }
    Process {
        id: ringer
        onExited: {
            if (!root.ringing) return;
            const n = Ringing.after(root.ringLeft);
            root.ringLeft = n.left;
            if (n.again) ringGap.start();
            else root.ringing = "";
        }
    }
    Timer {
        id: ringGap
        interval: root.ringPlan ? Math.max(1, root.ringPlan.gapMs) : 1
        onTriggered: root.ringOnce()
    }
}
