import QtQuick
import qs.config
import qs.components
import qs.services

Row {
    id: power
    property string place: "full"
    property color ink: Theme.textPrimary
    property real bodyH: Theme.sp(Theme.batteryH)
    property real shownPct: -1
    property bool plugShown: true
    property bool overPicture: false
    readonly property bool shows: Battery.shows(place)
    readonly property bool numbered: Battery.number(place)
    readonly property color tone: Battery.info.tone === "ink" ? ink : Battery.tone
    readonly property Item glyphItem: drawn
    readonly property int plugSize: Math.round(bodyH * Theme.batteryPlug)
    readonly property int plugW: Math.ceil(plugSize * Battery.plugWidth)
    readonly property int gap: Theme.sp(Theme.s1)

    visible: shows
    spacing: 0
    Accessible.role: Accessible.StaticText
    Accessible.name: Battery.detail

    Item {
        id: plugBox
        property real k: Battery.plugged && power.plugShown ? 1 : 0
        Behavior on k { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        visible: k > 0.001
        anchors.verticalCenter: parent.verticalCenter
        width: Math.round((power.plugW + power.gap) * k)
        height: drawn.height
        Icon {
            x: Math.round((power.plugW - width) / 2)
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -Math.round(power.plugSize * Battery.plugSag)
            name: "plug"
            turn: Battery.plugTurn
            ink: Battery.plugInk
            size: power.plugSize
            color: power.tone
            opacity: plugBox.k
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
    }
    BatteryIcon {
        id: drawn
        anchors.verticalCenter: parent.verticalCenter
        bodyH: power.bodyH
        pct: power.shownPct >= 0 ? power.shownPct : Battery.pct
        ink: power.ink
        tone: power.tone
        track: power.overPicture ? Qt.alpha(Theme.glassBlack, Theme.batteryTrackOverPicture) : Qt.alpha(power.ink, Theme.batteryTrack)
        numbered: power.numbered
        charging: Battery.charging
        glides: power.shownPct < 0
    }
}
