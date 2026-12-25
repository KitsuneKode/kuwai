import QtQuick
import qs.config
import qs.components

Item {
    id: bud
    required property int side
    required property int count
    property bool armed: false
    property real edgeX: 0
    property real ph: 28
    property real maxW: 9999
    signal restore()
    signal clicked()

    readonly property bool open: hov.hovered || tug.held
    readonly property bool hovered: hov.hovered || tug.held
    readonly property Item inputTarget: budHit
    readonly property alias tug: tug
    readonly property real restW: Theme.s4
    readonly property real openW: row.implicitWidth + Theme.s3
    readonly property string tipText: bud.count === 1 ? "Show hidden capsule" : "Show " + bud.count + " hidden"

    Spring { id: wv; tier: Theme.springFast; epsilon: 0.3; target: bud.open ? bud.openW : bud.restW; Component.onCompleted: settle() }
    Spring { id: show; tier: Theme.springFast; epsilon: 0.01; target: bud.armed && bud.count > 0 ? 1 : 0; Component.onCompleted: settle() }
    Pull {
        id: tug
        along: "x"
        outX: bud.side
        line: Theme.swipeShort
        onWent: bud.restore()
    }

    readonly property real off: tug.at - (Theme.reduceMotion ? 0 : (1 - show.value) * width)
    width: wv.value
    height: Math.round(ph * 0.56)
    x: Math.max(Theme.s1, Math.min(maxW - width - Theme.s1, side > 0 ? edgeX - Theme.s1 + off : edgeX + Theme.s1 - width - off))
    opacity: Math.min(1, show.value)
    visible: opacity > 0.01

    Item {
        id: budHit
        anchors { fill: parent; margins: -Theme.s2 }
    }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Theme.glassIsland
        border.width: 1
        border.color: bud.open ? Theme.edge(2) : Theme.edge(1)
        Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s1
        opacity: Math.max(0, Math.min(1, (bud.width - bud.restW) / Math.max(1, bud.openW - bud.restW)))
        layoutDirection: bud.side > 0 ? Qt.LeftToRight : Qt.RightToLeft
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            name: bud.side > 0 ? "caret-right" : "caret-left"
            size: Theme.sp(Theme.tCaption)
            color: Theme.textSecondary
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: String(bud.count)
            size: Theme.tCaption
            weight: Theme.wSemibold
            tabular: true
            color: Theme.textSecondary
        }
    }

    HoverHandler { id: hov; margin: Theme.s2; cursorShape: Qt.PointingHandCursor }
    TapHandler { margin: Theme.s2; onTapped: bud.clicked() }
    PullHandler { pull: tug; margin: Theme.s2 }

    Accessible.role: Accessible.Button
    Accessible.name: bud.tipText
    Accessible.onPressAction: bud.clicked()
}
