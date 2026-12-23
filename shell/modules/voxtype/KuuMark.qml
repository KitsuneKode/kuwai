import QtQuick
import qs.config
import qs.components

Item {
    id: root
    property string mode: "window"
    property bool tight: false
    readonly property bool targetMode: mode === "target"
    readonly property bool wordless: targetMode
    property real rounding: targetMode ? Theme.r2 : Theme.r3
    implicitWidth: targetMode ? Theme.tagMaxW : Theme.panelS
    implicitHeight: targetMode ? Theme.rowMin : Theme.cardWNarrow

    readonly property color tone: Theme.contrast ? Theme.textPrimary : Theme.dictation.writing
    readonly property color backing: Theme.contrast ? Theme.cutout : Theme.glassIsland
    readonly property int haloW: targetMode && !Theme.contrast && !tight ? Theme.focusRingGap : 0
    readonly property int keylineW: 1
    readonly property int strokeW: Theme.contrast ? Theme.focusRingW + 1 : Theme.focusRingW
    readonly property int sheathW: strokeW + keylineW * 2
    readonly property real outerRadius: Math.max(0, Math.min(rounding, Math.min(width, height) / 2))

    Rectangle {
        visible: root.targetMode && root.haloW > 0
        anchors.fill: parent
        color: "transparent"
        radius: root.outerRadius
        border.width: root.haloW
        border.color: Qt.alpha(root.tone, Theme.tintChip)
    }
    Rectangle {
        visible: root.targetMode
        anchors.fill: parent
        anchors.margins: root.haloW
        color: "transparent"
        radius: Math.max(0, root.outerRadius - root.haloW)
        border.width: root.sheathW
        border.color: root.backing
    }
    Rectangle {
        visible: root.targetMode
        anchors.fill: parent
        anchors.margins: root.haloW + root.keylineW
        color: "transparent"
        radius: Math.max(0, root.outerRadius - root.haloW - root.keylineW)
        border.width: root.strokeW
        border.color: root.tone
    }
    Rectangle {
        visible: !root.targetMode
        anchors.fill: parent
        color: "transparent"
        radius: root.outerRadius
        border.width: Theme.focusRingW
        border.color: root.tone
    }
    GlassCard {
        id: badge
        visible: !root.targetMode
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.s2
        level: "island"
        width: row.implicitWidth + Theme.s3 * 2
        height: row.implicitHeight + Theme.s1 * 2
        radius: height / 2
        opacity: width + Theme.s4 <= root.width && height + Theme.s4 <= root.height ? 1 : 0
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.s2
            Sprout {
                width: Theme.sp(Theme.s5)
                height: width
                anchors.verticalCenter: parent.verticalCenter
                pose: "done"
                moving: false
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: "Found this window"
                size: Theme.tSub
                weight: Theme.wSemibold
            }
        }
    }
}
