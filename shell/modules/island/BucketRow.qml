import QtQuick
import Quickshell.Widgets
import qs.components
import qs.components.ui as Ui
import qs.config
import "../../services/links.mjs" as Links

Item {
    id: row
    required property var modelData
    required property int index
    required property var owner
    readonly property bool selected: ListView.isCurrentItem
    readonly property bool link: /^https?:\/\//i.test(modelData.url) && Links.safeLink(modelData.url)
    width: ListView.view.width
    height: Theme.sp(Theme.rowMin + Theme.s4) + Theme.s2
    function openActions() { actions.popup(); }
    function openPlaces() { places.popup(); }
    Accessible.role: Accessible.ListItem
    Accessible.name: modelData.title + " " + sub.text + (modelData.done ? " · Done" : "")
    Accessible.selected: selected
    Accessible.onPressAction: owner.activate(index)
    Ui.Card {
        anchors.fill: parent
        padding: 0
        color: row.selected ? Theme.tint(Theme.accent, Theme.tintChip) : hover.hovered ? Theme.wash(2) : Theme.wash(0)
        edgeTone: row.selected ? Theme.edge(2) : Theme.edge(0)
    }
    ClippingRectangle {
        id: thumb
        anchors { left: parent.left; leftMargin: Theme.s3; verticalCenter: parent.verticalCenter }
        width: Theme.sp(Theme.rowMin)
        height: width
        radius: Theme.r1
        color: Theme.wash(2)
        Image {
            id: photo
            anchors.fill: parent
            source: row.modelData.image || ""
            sourceSize: Qt.size(thumb.width * 2, thumb.height * 2)
            asynchronous: true
            cache: false
            fillMode: Image.PreserveAspectCrop
        }
        Icon {
            visible: photo.status !== Image.Ready
            anchors.centerIn: parent
            name: row.modelData.done ? "check" : row.link ? "link" : "note"
            size: Theme.sp(Theme.glyphL)
            color: row.modelData.done ? Theme.green : Theme.textSecondary
        }
        ImageEdge { radius: thumb.radius }
    }
    Column {
        anchors { left: thumb.right; leftMargin: Theme.s3; right: more.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
        spacing: Theme.s1
        Label {
            id: title
            width: parent.width
            size: Theme.tCallout
            weight: Theme.wSemibold
            text: row.modelData.title
            elide: Text.ElideRight
            font.strikeout: row.modelData.done
        }
        Label {
            id: sub
            width: parent.width
            size: Theme.tSub
            color: Theme.textSecondary
            text: [row.modelData.site, row.owner.fetching === row.modelData.id || row.owner.activePreviews[row.modelData.id] ? "Fetching…" : row.modelData.status === "failed" ? "Preview unavailable" : "", row.modelData.note].filter(Boolean).join(" · ")
            elide: Text.ElideRight
        }
        Tip { shown: hover.hovered && (title.truncated || sub.truncated); text: title.text + "\n" + sub.text; below: true }
    }
    Item {
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: more.left }
        Accessible.ignored: true
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction
        Drag.mimeData: ({ "text/uri-list": row.modelData.url + "\r\n", "text/plain": row.modelData.url })
        Drag.active: drag.active
        DragHandler { id: drag; target: null; enabled: row.link }
        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: row.owner.activate(row.index) }
    }
    Item {
        id: spot
        anchors { right: more.right; top: more.bottom }
        Ui.ContextMenu {
            id: places
            target: spot
            bounds: row.owner
            title: "Move to"
            items: row.owner.places(row.modelData)
        }
    }
    Ui.Button {
        id: more
        anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
        kind: "quiet"
        icon: "dots-three"
        label: "Item actions"
        agentHidden: true
        onClicked: row.openActions()
        Ui.ContextMenu {
            id: actions
            target: more
            bounds: row.owner
            items: row.owner.actions(row.modelData)
        }
    }
}
