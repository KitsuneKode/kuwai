// Grouped content inside a panel: children stack in a column, 14 px in.
//
//   Card { Label { text: "Memory" } Meter { … } }
//   Card { spacing: 4; padding: 12; … }
import QtQuick
import qs.config

Rectangle {
    id: card
    default property alias body: col.data
    property int padding: 14
    property bool flush: false
    property bool lift: false
    property color ambient: "transparent"
    property color edgeTone: Theme.cardEdge
    property alias spacing: col.spacing

    width: parent ? parent.width : 0
    implicitHeight: flush ? col.implicitHeight : col.implicitHeight + padding * 2 - 4
    height: implicitHeight
    radius: Theme.r3
    color: lift ? "transparent" : Theme.card
    border.width: 1
    border.color: edgeTone

    Rectangle {
        visible: card.lift
        anchors { fill: parent; margins: 1 }
        radius: Math.max(0, card.radius - 1)
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.wash(1) }
            GradientStop { position: 1; color: Theme.wash(0) }
        }
    }

    Rectangle {
        visible: card.ambient.a > 0
        x: 1; y: 1
        width: Math.max(0, parent.width - 2)
        height: Math.min(Math.max(0, parent.height - 2), Theme.sp(64))
        radius: Math.max(0, card.radius - 1)
        gradient: Gradient {
            GradientStop { position: 0; color: card.ambient }
            GradientStop { position: 1; color: Qt.alpha(card.ambient, 0) }
        }
    }

    // A 1px drop, darker than the panel, so the card reads as sitting on it.
    Rectangle {
        x: card.radius
        y: card.height
        width: card.width - card.radius * 2
        height: 1 / Theme.pixelRatio(this)
        color: Theme.cardDrop
    }

    Rectangle {
        x: card.radius; y: 1
        width: card.width - card.radius * 2
        height: 1 / Theme.pixelRatio(this)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, Theme.contrast ? 0.16 : 0.07) }
            GradientStop { position: 1; color: "transparent" }
        }
    }

    Column {
        id: col
        x: card.flush ? 0 : card.padding; y: card.flush ? 0 : card.padding - 2
        width: card.width - (card.flush ? 0 : card.padding * 2)
        spacing: card.flush ? 0 : 10
    }
}
