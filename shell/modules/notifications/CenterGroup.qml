// One app's notifications in the center.
//
//   [icon] T3 Code  3                         Show less  ✕
//   ┌───────────────────────────────────────────────┐
//   │ newest notification                            │
//   └───────────────────────────────────────────────┘
//     └─────────────────────────────────────────┘      ← collapsed: the rest
//        └───────────────────────────────────┘           peek out underneath
//
// Collapsed, a group is a stack like the toasts': the newest on top, up to
// two plates peeking out below it (8px apart, 5% narrower each). Clicking
// the stack fans it out; "Show less" folds it back. ✕ clears the app.
import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services

Item {
    id: group

    required property var modelData                 // { key, app, icon, items }
    required property int index
    property var center                             // the NotificationsView
    property bool expanded: false
    property bool canFold: true                     // not while searching/filtering
    signal toggled()

    readonly property var items: modelData.items
    readonly property int count: items.length
    readonly property bool stacked: !expanded && count > 1
    readonly property int peeks: stacked ? Math.min(2, count - 1) : 0

    width: ListView.view ? ListView.view.width : 0
    readonly property real fullH: header.height + 8 + (expanded ? (listLoader.item ? listLoader.item.height : 0) : first.height + peeks * 8)
    readonly property bool still: Theme.reduceMotion || (!!group.center && group.center.instant)
    Spring { id: heightSpring; tier: Theme.springModerate; epsilon: 0.25; target: group.fullH; Component.onCompleted: settle() }
    onFullHChanged: if (still) Qt.callLater(heightSpring.settle)
    onStillChanged: Qt.callLater(heightSpring.settle)
    height: still ? fullH : heightSpring.value

    // Header
    Item {
        id: header
        width: parent.width
        height: Theme.sp(26)

        HoverHandler { id: headerHover }

        Row {
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            ClippingRectangle {
                width: Theme.sp(18); height: width; radius: Math.round(width * 0.28)
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.platter
                Image {
                    id: appIcon
                    anchors.fill: parent
                    source: NotifAdapters.resolveIcon(group.modelData)
                    sourceSize: Qt.size(36, 36)
                    asynchronous: true
                    smooth: true
                    mipmap: true
                }
                // No icon: the app's first letter, not a blank tile.
                Label {
                    visible: appIcon.status !== Image.Ready
                    anchors.centerIn: parent
                    text: (Array.from(String(group.modelData.app || "").trim())[0] || "?").toUpperCase()
                    size: Theme.tFootnote; weight: Theme.wSemibold
                    color: Theme.textSecondary
                }
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                // Long app names end in "…" and leave the count its room.
                width: Math.min(implicitWidth, group.width - 150)
                elide: Text.ElideRight
                text: group.modelData.app
                size: Theme.tBody
                weight: Theme.wSemibold
                color: Theme.textSecondary
            }
            Rectangle {
                visible: group.count > 1
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.sp(16); radius: height / 2
                width: countLabel.implicitWidth + 10
                color: Theme.pill
                border.width: 1
                border.color: Theme.edge(0)
                Label {
                    id: countLabel
                    rounded: true
                    anchors.centerIn: parent
                    text: group.count
                    size: Theme.tCaption
                    weight: Theme.wSemibold
                    tabular: true
                    color: Theme.textSecondary
                }
            }
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Rectangle {
                visible: group.canFold && group.count > 1
                height: Theme.sp(22); radius: height / 2
                width: lessLabel.implicitWidth + 18
                color: lessArea.containsMouse ? Theme.pillHover : Theme.pill
                border.width: 1
                border.color: lessArea.containsMouse ? Theme.edge(2) : Theme.edge(1)
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                Label {
                    id: lessLabel
                    anchors.centerIn: parent
                    text: group.expanded ? "Show less" : group.count - 1 + " more"
                    size: Theme.tFootnote
                    weight: Theme.wSemibold
                }
                MouseArea {
                    id: lessArea
                    anchors.fill: parent
                    anchors.margins: -2
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: group.toggled()
                }
                Accessible.role: Accessible.Button
                Accessible.name: (group.expanded ? "Show less from " : "Show all from ") + group.modelData.app
                Accessible.onPressAction: group.toggled()
            }
            Rectangle {
                opacity: headerHover.hovered || group.expanded ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                width: Theme.sp(22); height: width; radius: height / 2
                color: clearArea.containsMouse ? Theme.pillHover : Theme.pill
                border.width: 1
                border.color: clearArea.containsMouse ? Theme.edge(2) : Theme.edge(1)
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                Icon {
                    anchors.centerIn: parent
                    color: Theme.textPrimary
                    name: "x"
                    size: Theme.sp(11)
                }
                MouseArea {
                    id: clearArea
                    anchors.fill: parent
                    anchors.margins: -Theme.s1
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Notifs.removeApp(group.modelData.app, "center")
                }
                Accessible.role: Accessible.Button
                Accessible.name: "Clear all from " + group.modelData.app
                Accessible.onPressAction: Notifs.removeApp(group.modelData.app, "center")
            }
        }
    }

    // Collapsed: newest on top, the rest peeking out beneath it.
    Item {
        id: stackView
        visible: !group.expanded
        // Folded: one button that opens the stack (its top row reads itself).
        Accessible.role: group.stacked ? Accessible.Button : Accessible.Grouping
        Accessible.name: group.stacked ? group.modelData.app + ", " + group.count + " notifications" : group.modelData.app
        Accessible.expandable: group.stacked
        Accessible.expanded: group.expanded
        Accessible.onPressAction: if (group.stacked) stackView.unfold()
        anchors.top: header.bottom
        anchors.topMargin: 8
        width: parent.width
        height: first.height + group.peeks * 8

        Repeater {
            model: group.peeks
            // Only the sliver below the layer in front is drawn: the plates
            // are translucent, so overlapping ones would smear through.
            Item {
                required property int index
                readonly property int depth: index + 1
                width: stackView.width * (1 - 0.05 * depth)
                x: (stackView.width - width) / 2
                y: first.height + 8 * (depth - 1)
                height: 8
                clip: true
                Rectangle {
                    width: parent.width
                    height: 36
                    y: parent.height - height
                    radius: Theme.r3
                    color: Theme.wash(1)
                    opacity: parent.depth === 1 ? 0.8 : 0.5
                    border.width: 1
                    border.color: Theme.edge(1)
                }
            }
        }

        function unfold() {
            if (!group.center) return;
            group.center.setExpanded(group.modelData.key, true);
            group.center.selected = group.items[0];
            group.center.keyboard = false;
        }
        CenterRow {
            id: first
            item: group.items[0]
            center: group.center
            folded: group.stacked
            onUnfold: stackView.unfold()
        }
        MouseArea {
            visible: group.stacked
            x: 0; y: first.height + group.peeks * 8 - height
            width: parent.width; height: Math.max(24, group.peeks * 8)
            cursorShape: Qt.PointingHandCursor
            onClicked: stackView.unfold()
            Accessible.ignored: true
        }
    }

    // Expanded: every notification, newest first (rows load only when open).
    Loader {
        id: listLoader
        active: group.expanded
        anchors.top: header.bottom
        anchors.topMargin: 8
        width: parent.width
        sourceComponent: Component {
            Column {
                width: group.width
                spacing: 8
                Repeater {
                    model: ScriptModel { values: group.items }
                    CenterRow {
                        required property var modelData
                        item: modelData
                        center: group.center
                    }
                }
            }
        }
    }
}
