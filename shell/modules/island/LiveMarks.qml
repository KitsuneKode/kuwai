import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/liveThings.mjs" as LiveLogic

Item {
    id: marks
    property real pos: 0
    property int most: 7
    readonly property real cell: Theme.sp(24)
    readonly property int first: LiveLogic.windowStart(Live.count, Live.index, most)
    width: Math.min(Live.count, most) * cell
    height: cell
    Item {
        Repeater {
            model: Live.keys
            Item {
                id: m
                required property string modelData
                required property int index
                readonly property var t: Live.known[modelData] || null
                readonly property var end: Live.ticked[modelData] || null
                readonly property bool needs: !!t && !end && LiveLogic.tierOf(t) === LiveLogic.NEEDS && !(on && Live.row.ended)
                readonly property bool on: Live.row.at === modelData
                visible: index >= marks.first && index < marks.first + marks.most
                x: (index - marks.first) * marks.cell
                width: marks.cell; height: marks.cell
                opacity: end && Live.fading ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.r1
                    color: Theme.wash(3)
                    opacity: Theme.reduceMotion ? (m.on ? 1 : 0) : Math.max(0, 1 - Math.abs(LiveLogic.offset(m.index, marks.pos, Live.count, Live.ring)))
                    Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.colorMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                }
                Icon {
                    anchors.centerIn: parent
                    name: m.end ? m.end.icon : m.t ? m.t.icon : ""
                    style: m.end ? "fill" : "regular"
                    size: Theme.sp(Theme.tBody)
                    color: m.end ? (m.end.tone === "bad" ? Theme.redText : Theme.green) : m.needs ? Theme.orange : m.on ? Theme.textPrimary : Theme.textTertiary
                }
                Rectangle {
                    visible: m.needs
                    anchors { right: parent.right; top: parent.top; margins: 2 }
                    width: Theme.sp(6); height: width; radius: width / 2
                    color: Theme.orange
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: Live.go(m.modelData) }
                Accessible.role: Accessible.Button
                Accessible.selected: m.on
                Accessible.name: (m.t ? m.t.title : "") + (m.end ? ", " + m.end.word : m.needs ? ", needs you" : "")
                Accessible.onPressAction: Live.go(m.modelData)
            }
        }
    }
}
