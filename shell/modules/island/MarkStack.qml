import QtQuick
import qs.config
import qs.components

Item {
    id: stack

    property var marks: []
    property real fan: 0
    property real size: Theme.sp(20)
    readonly property int count: marks.length
    readonly property real tileRadius: Math.round(size * 0.3)
    readonly property real restStep: Math.round(size * 0.66)
    readonly property real fanStep: size + Theme.s1
    readonly property real step: restStep + (fanStep - restStep) * fan
    width: count > 0 ? Math.ceil(size + (count - 1) * step) : 0
    height: size

    Repeater {
        model: stack.marks
        Item {
            id: tile
            required property var modelData
            required property int index
            width: stack.size
            height: stack.size
            x: Math.round(index * stack.step)
            z: stack.count - index
            rotation: [-6, 5, -3][index % 3] * (1 - stack.fan)
            antialiasing: true
            Rectangle {
                anchors { fill: parent; topMargin: 1; leftMargin: 0.5; rightMargin: -0.5; bottomMargin: -1 }
                radius: stack.tileRadius
                color: Theme.shadow(0.32)
                antialiasing: true
            }
            Rectangle {
                anchors.fill: parent
                radius: stack.tileRadius
                color: Qt.tint(Theme.glassIsland, Theme.wash(3))
                antialiasing: true
                border.width: 2
                border.color: Theme.lively(tile.modelData.edge || Theme.glassIsland)
                Rectangle {
                    anchors { fill: parent; margins: 2 }
                    radius: Math.max(0, stack.tileRadius - 2)
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.wash(2)
                    antialiasing: true
                }
                Image {
                    id: mark
                    width: Math.round(parent.width * 0.7)
                    height: width
                    x: Math.round((parent.width - width) / 2)
                    y: Math.round((parent.height - height) / 2)
                    rotation: -tile.rotation
                    sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(width * 2))
                    source: Theme.mark(tile.modelData.source)
                    visible: status === Image.Ready
                    asynchronous: true
                    smooth: true; mipmap: true
                }
                Icon {
                    visible: !mark.visible
                    anchors.centerIn: parent
                    rotation: -tile.rotation
                    name: tile.modelData.icon || "robot"
                    size: Math.round(stack.size * 0.55)
                    color: Theme.textPrimary
                }
            }
        }
    }
}
