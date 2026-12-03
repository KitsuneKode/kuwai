import QtQuick
import qs.config

Column {
    id: rows
    property int count: 3
    property real rowH: Theme.sp(Theme.rowMin)
    property real mark: Theme.rowMark
    property real markRadius: Theme.r1
    property real inset: Theme.rowInset
    property var lines: [Theme.sp(150), Theme.sp(110)]
    property real trail: 0
    property bool plates: false
    property real plateRadius: Theme.r3
    property real sheen: 0
    spacing: plates ? Theme.s2 : 0

    NumberAnimation on sheen {
        running: rows.visible && !Theme.reduceMotion
        from: 0; to: 1
        duration: Theme.shimmerMs
        loops: Animation.Infinite
    }

    Repeater {
        model: rows.count
        Rectangle {
            required property int index
            width: rows.width
            height: rows.rowH
            radius: rows.plateRadius
            color: rows.plates ? Theme.card : "transparent"
            border.width: rows.plates ? 1 : 0
            border.color: Theme.cardEdge
            opacity: Math.max(0.3, 1 - index * 0.12)
            Skeleton {
                visible: rows.mark > 0
                x: rows.inset
                anchors.verticalCenter: parent.verticalCenter
                width: rows.mark; height: width; radius: rows.markRadius
                phase: rows.sheen
            }
            Column {
                x: rows.inset + (rows.mark > 0 ? rows.mark + Theme.rowGap : 0)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Repeater {
                    model: rows.lines
                    Skeleton {
                        required property var modelData
                        required property int index
                        width: Math.min(modelData, rows.width - rows.inset * 2 - rows.mark - Theme.rowGap - rows.trail)
                        height: Theme.sp(index === 0 ? 12 : 10)
                        phase: rows.sheen
                    }
                }
            }
            Skeleton {
                visible: rows.trail > 0
                anchors { right: parent.right; rightMargin: rows.inset; verticalCenter: parent.verticalCenter }
                width: rows.trail; height: Theme.sp(12)
                phase: rows.sheen
            }
        }
    }
}
