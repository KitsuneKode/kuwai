import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/running.mjs" as R

Item {
    id: head
    required property Item panel
    required property Item field
    readonly property bool listed: panel.face === "list"
    readonly property bool asked: Running.filter.trim() !== ""
    readonly property string countText: asked ? Running.count + " of " + Running.total
        : panel.ports ? R.count(Running.total, "program listening", "programs listening") : Running.total + " running"
    readonly property real leftRoom: (cols.visible ? cols.x : width) - (count.visible ? count.implicitWidth + Theme.s3 : 0) - Theme.s2
    height: Theme.sp(24)

    Skeleton {
        visible: !head.listed
        x: Theme.rowInset
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.sp(72); height: Theme.sp(10)
    }
    Label {
        id: count
        visible: head.listed && (head.asked || !head.field.visible)
        x: head.field.visible ? head.field.width + Theme.s2 : Theme.rowInset
        anchors.verticalCenter: parent.verticalCenter
        text: head.countText
        size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary; tabular: true
    }
    Row {
        id: cols
        visible: head.listed && (!head.field.visible || head.width - implicitWidth > Theme.sp(260))
        anchors { right: parent.right; rightMargin: Theme.rowInset }
        height: parent.height
        spacing: Theme.s2
        Repeater {
            model: head.panel.ports
                ? [{ by: "name", text: "Name", w: head.panel.cpuW }, { by: "port", text: "Port", w: head.panel.portW }]
                : [{ by: "name", text: "Name", w: head.panel.cpuW }, { by: "cpu", text: "CPU", w: head.panel.cpuW }, { by: "mem", text: "Memory", w: head.panel.memW }]
            Ui.SortHeader {
                required property var modelData
                width: Math.max(modelData.w, implicitWidth)
                height: cols.height
                text: modelData.text
                name: modelData.by === "cpu" ? "processor use" : modelData.text.toLowerCase()
                active: Running.sort.by === modelData.by || (head.panel.ports && Running.sort.by === "" && modelData.by === "port")
                ascending: Running.sort.by === "" || Running.sort.dir === "asc"
                said: R.sortWords(Running.sort)
                onPicked: Running.pickSort(modelData.by)
                HoverHandler { id: over }
                Tip {
                    text: modelData.by === "cpu" ? "Share of the whole computer" : modelData.by === "mem" ? "In memory and swapped out" : ""
                    shown: over.hovered && text !== ""
                    below: true
                }
            }
        }
        Item { width: head.panel.caretW; height: 1 }
    }
}
