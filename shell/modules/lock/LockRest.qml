import QtQuick
import Quickshell
import qs.config
import qs.services
import "../../services/idleLadder.mjs" as Ladder
import "../../services/screenWalls.mjs" as Walls

Item {
    id: rest

    property bool resting: false
    property bool instant: false
    property string wallpaper: ""
    readonly property bool dimming: !instant && resting && Idle.lockDimming
    readonly property string clipDir: Quickshell.env("HOME") + "/.local/share/kuwai-data/screensavers"
    readonly property string still: Ladder.lockStill(Settings.screensaverStyle, (Settings.screensaverClip || "") + ".mp4", clipDir, wallpaper)

    property real level: resting ? 1 : 0
    Behavior on level {
        enabled: !rest.instant && !Saver.screensOff
        NumberAnimation { duration: rest.resting ? Theme.saverLongFadeMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    property real longLevel: dimming ? 1 : 0
    Behavior on longLevel {
        enabled: !rest.instant && !Saver.screensOff
        NumberAnimation { duration: rest.dimming ? Theme.saverLongFadeMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
    }
    readonly property bool covering: level >= 0.999
    visible: level > 0.001 && !Saver.screensOff
    opacity: level

    Rectangle { anchors.fill: parent; color: "black" }
    Loader {
        id: face
        anchors.fill: parent
        active: rest.visible
        source: Qt.resolvedUrl("../screensaver/SaverFace.qml")
    }
    Binding { target: face.item; property: "still"; value: rest.still; when: face.item !== null }
    Binding { target: face.item; property: "fallback"; value: Walls.fileUrl(rest.wallpaper); when: face.item !== null }
    Binding { target: face.item; property: "showing"; value: rest.resting && !Saver.screensOff; when: face.item !== null }
    Binding { target: face.item; property: "zoom"; value: false; when: face.item !== null }
    Binding { target: face.item; property: "locked"; value: true; when: face.item !== null }
    Binding { target: face.item; property: "longLevel"; value: rest.longLevel; when: face.item !== null }
    Binding { target: face.item; property: "longDark"; value: rest.longLevel >= 0.999; when: face.item !== null }

    Accessible.role: Accessible.Pane
    Accessible.name: "Screen saver"
}
