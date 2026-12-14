import QtQuick
import qs.config
import qs.services
import qs.modules.lock

Item {
    id: face

    property string still: ""
    property bool zoom: false
    property bool showing: true
    property real longLevel: 0
    property bool longDark: false
    property bool locked: false

    Loader {
        id: stillLoader
        anchors.fill: parent
        active: face.still !== "" && !face.longDark
        sourceComponent: Image {
            anchors.fill: parent
            source: face.still
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize: Qt.size(Math.min(face.width, 2560), Math.min(face.height, 1440))
            scale: face.zoom ? 1.06 : 1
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
        source: face.longDark ? "" : face.still
        ink: clock.ink
        base: 0.15
        want: 4.5
        area: Qt.rect(face.width * clock.margin, face.height * clock.margin, face.width * (1 - 2 * clock.margin), face.height * (1 - 2 * clock.margin))
    }
    Rectangle { anchors.fill: parent; color: "black"; opacity: face.still !== "" && !face.longDark ? ground.shade : 0; visible: opacity > 0.005 }
    Rectangle { anchors.fill: parent; color: "black"; opacity: face.longLevel; visible: opacity > 0.001 }

    SaverClock {
        id: clock
        areaW: face.width; areaH: face.height
        showing: face.showing
        dark: face.longDark
        level: face.longLevel
        locked: face.locked
    }
}
