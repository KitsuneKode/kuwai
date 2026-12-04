import QtQuick
import qs.config
import qs.components
import qs.services

Row {
    id: power
    property string place: "full"
    property color ink: Theme.textPrimary
    property int glyphSize: Theme.sp(Theme.glyphM)
    property int textSize: Theme.tFootnote
    property real shownPct: -1
    property bool tintNumber: true
    property bool plugShown: true
    readonly property bool shows: Battery.shows(place)
    readonly property bool numbered: Battery.number(place)
    readonly property color tone: Battery.info.tone === "ink" ? ink : Battery.tone
    readonly property Item glyphItem: glyphBox
    readonly property int plugSize: Math.round(glyphSize * Battery.plugScale)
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
        height: power.glyphSize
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
    Item {
        id: glyphBox
        anchors.verticalCenter: parent.verticalCenter
        width: power.glyphSize; height: power.glyphSize
        property string want: Battery.glyph
        property bool flip: false
        property string nameA: Battery.glyph
        property string nameB: ""
        onWantChanged: {
            if (flip) nameA = want; else nameB = want;
            flip = !flip;
        }
        Icon {
            anchors.centerIn: parent
            name: glyphBox.nameA
            size: power.glyphSize
            color: power.tone
            opacity: glyphBox.flip ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
        Icon {
            anchors.centerIn: parent
            name: glyphBox.nameB
            size: power.glyphSize
            color: power.tone
            opacity: glyphBox.flip ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
    }
    Item { visible: power.numbered; width: power.gap; height: 1 }
    Label {
        visible: power.numbered
        anchors.verticalCenter: parent.verticalCenter
        text: Math.round(power.shownPct >= 0 ? power.shownPct : Battery.pct) + "%"
        size: power.textSize
        weight: Theme.wSemibold
        rounded: true
        tabular: true
        color: power.tintNumber ? power.tone : power.ink
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    }
}
