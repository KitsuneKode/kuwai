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
    readonly property bool shows: Battery.shows(place)
    readonly property bool numbered: Battery.number(place)
    readonly property color tone: Battery.info.tone === "ink" ? ink : Battery.tone
    readonly property Item glyphItem: glyphBox

    visible: shows
    spacing: Theme.s1
    Accessible.role: Accessible.StaticText
    Accessible.name: Battery.detail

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
