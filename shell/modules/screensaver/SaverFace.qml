import QtQuick
import qs.config
import qs.services
import qs.modules.lock
import "../lock/clockPalette.mjs" as ClockPalette

Item {
    id: face

    property string still: ""
    property string fallback: ""
    property bool zoom: false
    property bool showing: true
    property real longLevel: 0
    property bool longDark: false
    property bool locked: false

    property bool stillFailed: false
    onStillChanged: stillFailed = false
    readonly property string shown: stillFailed && fallback !== "" && fallback !== still ? fallback : still
    readonly property var inkPick: ClockPalette.clockInk({ mode: Settings.lockClockColor, accent: Theme.accent, mood: ground.mood, bright: ground.bright, dim: 0, base: ground.base, most: ground.most })

    Loader {
        id: stillLoader
        anchors.fill: parent
        active: face.still !== "" && !face.longDark
        sourceComponent: Image {
            anchors.fill: parent
            source: face.shown
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize: Qt.size(Math.min(face.width, 2560), Math.min(face.height, 1440))
            scale: face.zoom ? 1.06 : 1
            onStatusChanged: if (status === Image.Error && !face.stillFailed) face.stillFailed = true
            NumberAnimation on scale {
                running: face.showing && face.visible && !face.longDark && !Saver.screensOff && face.zoom && face.still !== "" && !Theme.reduceMotion
                from: 1.06; to: 1.12; duration: Theme.saverZoomMs
                easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine
            }
        }
    }
    Rectangle {
        visible: !face.longDark
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.15) }
            GradientStop { position: 0.6; color: Qt.rgba(0, 0, 0, 0.25) }
            GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.55) }
        }
    }
    ClockGround {
        id: ground
        anchors.fill: parent
        opacity: 0
        active: face.showing && !face.longDark && face.still !== ""
        source: face.longDark ? "" : face.shown
        ink: clock.ink
        base: 0.15
        want: Theme.contrast ? Theme.lockSmallWant * 1.1 : Theme.lockSmallWant
        most: Theme.contrast ? 0.72 : 0.62
        area: Qt.rect(face.width * clock.margin, face.height * clock.margin, face.width * (1 - 2 * clock.margin), face.height * (1 - 2 * clock.margin))
    }
    Rectangle { anchors.fill: parent; color: "black"; opacity: face.still !== "" && !face.longDark ? ground.shade : 0; visible: opacity > 0.005 }
    Rectangle { anchors.fill: parent; color: "black"; opacity: face.longLevel; visible: opacity > 0.001 }

    SaverClock {
        id: clock
        areaW: face.width; areaH: face.height
        ink: face.still !== "" ? Qt.rgba(face.inkPick.r, face.inkPick.g, face.inkPick.b, 1) : Theme.lockTint(Theme.accent)
        showing: face.showing
        dark: face.longDark
        level: face.longLevel
        locked: face.locked
    }
}
