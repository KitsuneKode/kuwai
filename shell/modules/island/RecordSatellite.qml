import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as UI
import qs.services

Item {
    id: sat

    required property var bar
    property bool shown: false
    property string seat: "beside"
    property real edge: 0
    property real topY: 0
    property real h: 34
    property real under: 0
    property bool moving: true

    FontMetrics { id: metrics; font.family: Theme.fontText; font.pixelSize: Theme.tBody * Theme.textScale }
    readonly property real ph: Math.max(h - 6, metrics.height + Theme.s2)
    readonly property real gap: Theme.s2
    readonly property real minimumTarget: Theme.s5 + Theme.s4
    readonly property real naturalW: Math.max(ph, row.implicitWidth + Theme.sp(Theme.s3) + Theme.s1)
    readonly property real w: Math.max(1, wv.value)
    readonly property real progress: Math.max(0, Math.min(1, sv.value))
    readonly property real room: seat === "beside" ? (w + gap) * progress : 0
    readonly property real off: -w * 0.6 + (w * 0.6 + gap) * progress
    readonly property bool out: (Theme.reduceMotion ? fade : sv.value) > 0.02
    readonly property alias inputTarget: hitTarget
    readonly property bool hovered: satHover.hovered || pauseButton.hovered || stopButton.hovered

    readonly property bool paused: Clipboard.recPaused
    readonly property bool locked: paused && Clipboard.recLockPaused
    readonly property bool saving: Clipboard.recStopping
    readonly property string clock: Clipboard.recClock(Clipboard.recElapsed)
    readonly property bool several: Clipboard.screenNames.length > 1
    readonly property bool follow: Clipboard.recMode === "follow"
    readonly property bool here: !!sat.bar && sat.bar.recHere
    readonly property bool keys: Clipboard.recKeystrokes
    readonly property string where: Clipboard.recMode === "region" ? "Region"
        : Clipboard.recMode === "window" ? "Window"
        : sat.follow && sat.here ? "Screen"
        : Clipboard.recKnown ? Clipboard.recordedOn.join(" + ") : ""
    readonly property string whereLong: Clipboard.recMode === "region" ? "a region of " + (Clipboard.recKnown ? Clipboard.recordedOn.join(" and ") : "the screen")
        : Clipboard.recMode === "window" ? "a window"
        : sat.follow && sat.here ? "this screen"
        : Clipboard.recKnown ? Clipboard.recordedOn.join(" and ") : "the screen"

    Spring { id: wv; tier: sat.naturalW > wv.value ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.25; target: sat.naturalW; Component.onCompleted: settle() }
    Spring { id: sv; tier: sat.shown ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.002; target: sat.shown ? 1 : 0; Component.onCompleted: settle() }
    onShownChanged: if (shown && !out && wv && typeof wv.settle === "function") wv.settle()
    property real fade: shown ? 1 : 0
    Behavior on fade { enabled: Theme.reduceMotion; NumberAnimation { duration: sat.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    property bool switched: false
    Connections {
        target: Clipboard
        function onRecSwitchedAtChanged() {
            if (Clipboard.recSwitchedAt <= 0) return;
            sat.switched = true;
            switchedOff.interval = Theme.markNewsMs;
            switchedOff.restart();
            if (sat.out && !Theme.reduceMotion) switchPulse.restart();
        }
    }
    Timer { id: switchedOff; interval: Theme.markNewsMs; onTriggered: sat.switched = false }
    Component.onCompleted: {
        const left = Theme.markNewsMs - (Date.now() - Clipboard.recSwitchedAt);
        if (Clipboard.recSwitchedAt > 0 && left > 0) { switched = true; switchedOff.interval = left; switchedOff.restart(); }
    }

    x: seat === "beside" ? edge + off : Math.round((parent.width - w) / 2)
    y: seat === "below" ? under + gap * progress - ph * 0.6 * (1 - progress) : topY + Math.round((h - ph) / 2)
    width: w
    height: ph
    visible: out && Clipboard.recSince > 0 && !(Clipboard.reaperRecording && (here || follow))
    enabled: shown && progress >= 0.995
    opacity: Theme.reduceMotion ? fade : Math.min(1, sv.value * 2)
    scale: Theme.reduceMotion ? 1 : 0.86 + 0.14 * sv.value
    transformOrigin: seat === "beside" ? Item.Left : Item.Top

    Accessible.role: Accessible.Grouping
    Accessible.name: (sat.saving ? "Saving the recording, " : sat.locked ? "Recording paused while locked at " : sat.paused ? "Recording paused at " : "Recording ") + sat.clock + (sat.where !== "" ? ", " + sat.whereLong : "")
        + (sat.follow ? ", following the active screen" : "")
        + (sat.keys ? ", showing keystrokes" : "")

    Item {
        id: hitTarget
        width: sat.width
        height: Math.max(sat.minimumTarget, sat.height)
        y: Math.max(-sat.y, (sat.height - height) / 2)
    }
    HoverHandler { id: satHover; parent: hitTarget; enabled: sat.visible }

    Rectangle {
        anchors.fill: parent
        radius: sat.ph / 2
        color: Theme.satelliteFill
        border.width: 1
        border.color: Theme.edge(Theme.contrast ? 3 : 0)
    }
    Item {
        anchors.fill: parent
        clip: true
        Row {
            id: row
            readonly property real arrive: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, (sv.value - (sat.shown ? 0.45 : 0.6)) / 0.35))
            readonly property real grown: Math.max(0, Math.min(1.05, (sv.value - 0.45) / 0.55))
            x: Math.round((sat.w - implicitWidth) / 2)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.sp(Theme.s2)
            opacity: arrive
            scale: Theme.reduceMotion ? 1 : 0.7 + 0.3 * grown

            RecordMark {
                anchors.verticalCenter: parent.verticalCenter
                pulsing: sat.shown && sat.moving
                paused: sat.paused
                saving: sat.saving
            }
            Label {
                id: time
                anchors.verticalCenter: parent.verticalCenter
                text: sat.clock
                size: Theme.tBody; weight: Theme.wSemibold; rounded: true; tabular: true
                color: sat.paused || sat.saving ? Theme.textSecondary : Theme.textPrimary
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
            Label {
                visible: sat.paused || sat.saving
                anchors.verticalCenter: parent.verticalCenter
                text: sat.saving ? "Saving…" : Clipboard.recPausedLabel
                size: Theme.tFootnote; weight: Theme.wMedium
                color: sat.locked && !sat.saving ? Theme.orange : Theme.textSecondary
            }
            Item {
                id: keysMark
                objectName: "recordKeys"
                visible: sat.keys
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: keysIcon.implicitWidth
                implicitHeight: keysIcon.implicitHeight
                width: implicitWidth; height: implicitHeight
                Icon {
                    id: keysIcon
                    anchors.centerIn: parent
                    name: "keyboard"
                    size: Theme.sp(Theme.tFootnote)
                    color: Theme.textSecondary
                }
                HoverHandler { id: keysHover }
                Tip {
                    text: "Showing keystrokes"
                    shown: keysHover.hovered
                    below: true
                }
            }
            Rectangle {
                id: chip
                objectName: "recordWhere"
                visible: sat.several && sat.where !== ""
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: chipRow.implicitWidth + Theme.sp(Theme.s3)
                implicitHeight: Math.max(chipRow.implicitHeight + Theme.s1, sat.ph - Theme.s2)
                width: implicitWidth; height: implicitHeight
                radius: height / 2
                color: sat.switched ? Theme.tint(Theme.accent, Theme.tintChip) : Theme.wash(2)
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                SequentialAnimation on scale {
                    id: switchPulse
                    running: false
                    NumberAnimation { to: 1.06; duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                    NumberAnimation { to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                }
                Row {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: Theme.sp(Theme.s1)
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: sat.follow ? "arrows-left-right" : "monitor"
                        size: Theme.sp(Theme.tFootnote)
                        color: sat.switched ? Theme.textPrimary : Theme.textSecondary
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: sat.where
                        width: Math.min(implicitWidth, Theme.sp(Theme.tagMaxW / 2))
                        elide: Text.ElideRight
                        size: Theme.tFootnote; weight: Theme.wMedium
                        color: sat.switched ? Theme.textPrimary : Theme.textSecondary
                    }
                }
                HoverHandler { id: chipHover }
                Tip {
                    text: (sat.follow ? "Following the active screen · now " : "Recording ") + sat.whereLong
                    shown: chipHover.hovered
                    below: true
                }
            }
            UI.Button {
                id: pauseButton
                objectName: "recordPause"
                visible: Clipboard.recCanPause
                anchors.verticalCenter: parent.verticalCenter
                kind: "quiet"
                icon: sat.paused ? "play" : "pause"
                iconStyle: "fill"
                label: sat.paused ? "Resume recording" : "Pause recording"
                tone: Theme.textPrimary
                width: sat.ph - Theme.s1; height: width
                enabled: sat.enabled && !sat.saving
                onClicked: Clipboard.togglePause()
                Accessible.onPressAction: Clipboard.togglePause()
            }
            UI.Button {
                id: stopButton
                objectName: "recordStop"
                anchors.verticalCenter: parent.verticalCenter
                kind: "quiet"
                icon: "stop"
                iconStyle: "fill"
                label: "Stop recording"
                tone: Theme.red
                width: sat.ph - Theme.s1; height: width
                enabled: sat.enabled && !sat.saving
                onClicked: Clipboard.stopRecording()
                Accessible.onPressAction: Clipboard.stopRecording()
            }
        }
    }
}
