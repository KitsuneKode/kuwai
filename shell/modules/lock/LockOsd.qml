// The volume / brightness HUD on the lock screen and the login screen: the
// session's own HUD (modules/osd) is a layer the session lock covers, so
// the keys worked there but showed nothing. A pill near the bottom: the
// glyph, a bar and the value; only when something changes (not on lock),
// gone 1.4 s after the last change.
//
// Volume: PipeWire's default output, when there is one (the login screen's
// greeter user has no sound server: brightness only there). Brightness:
// the laptop panel's backlight in /sys, read every 0.3 s while shown on
// screen (sysfs doesn't notify).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.services
import "../../services/lockOsd.mjs" as LockOsdState

Item {
    id: hud
    property bool active: true
    property var lock: null
    property string screenName: ""
    width: Theme.sp(300); height: Theme.sp(46)

    // ── What changed last ────────────────────────────────────────────────
    property string kind: ""                 // "volume" | "brightness"
    property real value: 0
    property bool muted: false
    property string errorText: ""
    property bool shown: false
    function show(k, v, m, err) { kind = k; value = v; muted = !!m; errorText = err || ""; shown = true; hideLater.restart(); }
    Timer { id: hideLater; interval: 1400; onTriggered: hud.shown = false }
    // Nothing on arrival: values settling aren't news.
    property bool armed: false
    Timer { interval: 600; running: hud.active && !Saver.screensOff; onTriggered: hud.armed = true }
    onActiveChanged: if (!active) { armed = false; shown = false; }

    // Volume (reactive).
    readonly property var sink: PwState.defaultSink
    PwObjectTracker { objects: hud.active && hud.sink ? [hud.sink] : [] }
    readonly property real vol: sink && sink.audio ? sink.audio.volume : -1
    readonly property bool mute: !!sink && !!sink.audio && sink.audio.muted
    onVolChanged: if (armed && vol >= 0 && LockOsdState.matchesVolumeScreen(hud.screenName, Screens.focusedName, Quickshell.screens.length)) show("volume", vol, mute)
    onMuteChanged: if (armed && vol >= 0 && LockOsdState.matchesVolumeScreen(hud.screenName, Screens.focusedName, Quickshell.screens.length)) show("volume", vol, mute)

    property string backlight: ""
    property real maxB: 0
    property real curB: -1
    readonly property bool pollBacklight: LockOsdState.shouldPollBacklight(hud.active, hud.brightnessFeed, Saver.screensOff, hud.screenName, hud.backlight !== "")
    Process {
        running: hud.active && !hud.brightnessFeed && hud.backlight === "" && (hud.screenName === "" || LockOsdState.isInternalScreen(hud.screenName))
        command: ["sh", "-c", "for d in /sys/class/backlight/*; do [ -r \"$d/brightness\" ] && { echo \"$d\"; cat \"$d/max_brightness\"; exit 0; }; done"]
        stdout: StdioCollector { onStreamFinished: { const l = text.trim().split("\n"); if (l.length >= 2) { hud.backlight = l[0]; hud.maxB = Number(l[1]) || 0; } } }
    }
    FileView {
        id: bl
        path: hud.backlight ? hud.backlight + "/brightness" : ""
        printErrors: false
        onLoaded: {
            const v = Number(text().trim());
            if (hud.maxB > 0 && v !== hud.curB) {
                const first = hud.curB < 0;
                hud.curB = v;
                const ratio = v / hud.maxB;
                const duplicate = hud.shown && hud.kind === "brightness" && Math.abs(hud.value - ratio) < 0.015;
                if (!first && hud.armed && !duplicate) hud.show("brightness", ratio, false);
            }
        }
    }
    Timer { interval: 300; repeat: true; running: hud.pollBacklight; onTriggered: bl.reload() }

    property bool brightnessFeed: false
    Connections {
        target: hud.lock
        ignoreUnknownSignals: true
        function onBrightnessUpdate(output, value, error) {
            if (hud.active && hud.brightnessFeed && hud.armed && LockOsdState.matchesScreen(output, hud.screenName))
                hud.show("brightness", value, false, error);
        }
    }
    property string ddcFile: ""
    FileView {
        path: hud.ddcFile
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const parsed = LockOsdState.parseDdcLine(text());
            if (parsed && hud.armed && LockOsdState.matchesScreen(parsed.output, hud.screenName))
                hud.show("brightness", parsed.value / 100, false);
        }
    }

    // ── The pill ─────────────────────────────────────────────────────────
    opacity: shown ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: hud.shown ? Theme.hudInMs : Theme.hudOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    transform: Translate { y: hud.shown || Theme.reduceMotion ? 0 : 6; Behavior on y { NumberAnimation { duration: Theme.hudInMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } } }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Theme.glassTintElevated
        border.width: 1; border.color: Theme.edge(1)
    }
    Icon {
        id: glyph
        x: 18; anchors.verticalCenter: parent.verticalCenter
        size: Theme.sp(18)
        color: hud.errorText !== "" ? Theme.orange : hud.muted ? Theme.textTertiary : Theme.textPrimary
        name: hud.errorText !== "" ? "warning"
            : hud.kind === "brightness" ? (hud.value < 0.34 ? "sun-horizon" : hud.value < 0.67 ? "sun-dim" : "sun")
            : hud.muted || hud.value <= 0.001 ? "speaker-x" : hud.value < 0.34 ? "speaker-none" : hud.value < 0.67 ? "speaker-low" : "speaker-high"
    }
    Label {
        visible: hud.errorText !== ""
        anchors { left: glyph.right; leftMargin: Theme.s3; right: parent.right; rightMargin: Theme.s4; verticalCenter: parent.verticalCenter }
        elide: Text.ElideRight
        text: hud.errorText
        size: Theme.tSub; weight: Theme.wMedium
        color: Theme.textSecondary
    }
    Rectangle {
        id: track
        visible: hud.errorText === ""
        anchors { left: glyph.right; leftMargin: 14; right: pct.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
        height: 6; radius: 3
        color: Theme.wash(3)
        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, hud.value)); height: parent.height; radius: 3
            color: hud.muted ? Theme.textTertiary : Theme.textPrimary
            Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        }
    }
    TextMetrics { id: pctMetrics; font: pct.font; text: pct.text }
    Label {
        id: pct
        visible: hud.errorText === ""
        anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
        width: Math.max(Theme.sp(44), Math.ceil(pctMetrics.advanceWidth))
        horizontalAlignment: Text.AlignRight
        text: hud.muted ? "Muted" : Math.round(hud.value * 100) + "%"
        size: Theme.tSub; weight: Theme.wSemibold; tabular: true
        color: Theme.textSecondary
    }
}
