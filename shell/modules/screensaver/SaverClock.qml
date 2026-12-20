import QtQuick
import qs.config
import qs.components
import qs.services

ClockFace {
    id: face

    property real areaW: 1920
    property real areaH: 1080
    property bool showing: true
    property bool dark: false
    property real level: 0
    property bool locked: false

    readonly property real dim: 1 - level
    readonly property real margin: 0.06
    readonly property real lineWidth: Math.min(areaW * (1 - 2 * margin), Theme.sp(areaW * 0.4))
    readonly property color soft: Qt.alpha(ink, Theme.contrast ? 1 : 0.88)
    property bool drifting: false
    property real driftX: 0.5
    property real driftY: 0.5
    readonly property real roomX: Math.max(0, areaW * (1 - 2 * margin) - width)
    readonly property real roomY: Math.max(0, areaH * (1 - 2 * margin) - height)

    running: showing
    longDate: true
    unit: Theme.saverClockScale
    screenH: areaH
    opacity: 1 - level * (1 - Theme.saverLongDim)
    x: drifting ? Math.round(areaW * margin + driftX * roomX) : Math.round((areaW - width) / 2)
    y: drifting ? Math.round(areaH * margin + driftY * roomY) : Math.max(areaH * margin, Math.round(areaH * 0.42 - height / 2))
    readonly property bool animateDrift: showing && drifting && !dark && !Theme.reduceMotion
    Behavior on x { enabled: face.animateDrift; NumberAnimation { duration: Theme.saverMoveMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine } }
    Behavior on y { enabled: face.animateDrift; NumberAnimation { duration: Theme.saverMoveMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine } }
    onShowingChanged: if (!showing) drifting = false

    Timer {
        interval: face.dark ? 45000 * 4 : 45000 + Math.random() * 30000; repeat: true
        running: face.showing && !Theme.reduceMotion && face.visible && !Saver.screensOff
        onTriggered: {
            if (!face.drifting) {
                face.driftX = face.roomX > 0 ? (face.x - face.areaW * face.margin) / face.roomX : 0.5;
                face.driftY = face.roomY > 0 ? (face.y - face.areaH * face.margin) / face.roomY : 0.5;
                face.drifting = true;
            }
            face.driftX = Math.random();
            face.driftY = Math.random();
            interval = face.dark ? 45000 * 4 : 45000 + Math.random() * 30000;
        }
    }

    Rectangle {
        visible: Notifs.awayNews && !face.dark
        anchors.horizontalCenter: parent.horizontalCenter
        width: Theme.sp(Theme.s2); height: width; radius: width / 2
        color: face.soft
        opacity: face.dim
        Accessible.role: Accessible.StaticText
        Accessible.name: "New notifications"
    }
    ClockChip {
        visible: Weather.ok && !face.dark
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: face.dim
        glyph: SystemStats.weatherGlyph
        text: !face.dark && Weather.ok ? Weather.temp + "°" + (Weather.desc ? " · " + Weather.desc : "") : ""
        size: face.lineSize; color: face.soft
    }
    SaverEvent {
        id: nextEvent
        active: face.showing && !face.dark
        visible: !!nextEvent.event && !face.dark
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: face.dim
        now: face.now.getTime()
        locked: face.locked
        size: face.lineSize; color: face.soft; maxWidth: face.lineWidth
    }
    ClockChip {
        visible: Media.playing && !!Media.active && !face.dark && !Settings.screensaverPulse
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: face.dim
        glyph: "\u{f075a}"
        text: !face.dark && Media.playing && Media.active ? Media.title(Media.active) + (Media.active.trackArtist ? " · " + Media.active.trackArtist : "") : ""
        size: face.lineSize; color: face.soft; maxWidth: face.lineWidth
    }
    MediaPulse {
        visible: Settings.screensaverPulse && Media.playing && !!Media.active && !face.dark
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: face.dim
        active: visible && face.showing
        title: !face.dark && Media.playing && Media.active ? Media.title(Media.active) + (Media.active.trackArtist ? " · " + Media.active.trackArtist : "") : ""
        size: face.lineSize
        color: face.soft
        maxWidth: face.lineWidth
        leftPadding: 0; topPadding: 0
    }
}
