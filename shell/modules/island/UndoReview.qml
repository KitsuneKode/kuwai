import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/updateUndo.mjs" as Undo

Item {
    id: view
    signal closed()
    readonly property var r: Updates.undo.review
    readonly property Item goButton: goBtn
    readonly property real wantH: list.contentHeight + foot.height + Theme.s4 + Theme.s2
    function takeKeys() { (goBtn.visible && goBtn.enabled ? goBtn : backBtn).forceActiveFocus(Qt.TabFocusReason); }
    Component.onCompleted: if (!r && !Updates.undo.trouble) Updates.undo.load()

    Flickable {
        id: list
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: foot.top; bottomMargin: Theme.s2 }
        contentHeight: body.y + body.implicitHeight + Theme.s2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: body
            x: Theme.s4; y: Theme.s4
            width: view.width - Theme.s4 * 2
            spacing: Theme.s3
            Column {
                width: parent.width
                spacing: 2
                Label { width: parent.width; wrapMode: Text.Wrap; text: view.r ? "Undo the update of " + Undo.when(view.r.at * 1000, Date.now()).replace(/^[TY]/, c => c.toLowerCase()) : "Undo the last update"; size: Theme.tTitle3; weight: Theme.wSemibold }
                Label {
                    visible: !!view.r
                    width: parent.width; wrapMode: Text.Wrap
                    text: view.r ? Undo.packages(view.r.count) + (view.r.count === 1 ? " goes" : " go") + " back together. Arch doesn't support a mix of old and new packages." : ""
                    size: Theme.tSub; color: Theme.textSecondary
                }
            }
            Repeater {
                model: Updates.undo.loading ? 3 : 0
                Skeleton { width: body.width; height: Theme.sp(48); radius: Theme.r3 }
            }
            Notice {
                visible: !Updates.undo.loading && Updates.undo.trouble !== ""
                icon: "info"; tone: Theme.textSecondary
                title: "This update can't be undone"
                detail: Updates.undo.trouble
                detailLines: 5
            }
            Repeater {
                model: view.r ? view.r.notes : []
                Notice {
                    required property var modelData
                    icon: Undo.mark(modelData.id)
                    tone: modelData.tone === "warn" ? Theme.orange : Theme.textSecondary
                    title: modelData.title
                    detail: modelData.detail
                    detailLines: 5
                }
            }
            Card {
                visible: !!view.r
                Repeater {
                    model: view.r ? view.r.packages : []
                    Item {
                        id: pkgRow
                        required property var modelData
                        width: parent.width
                        height: Math.max(name.implicitHeight, versions.implicitHeight)
                        Accessible.role: Accessible.ListItem
                        Accessible.name: modelData.name + ", from " + modelData.from + " back to " + modelData.to
                        Label {
                            id: name
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width * 0.4 - Theme.s3; elide: Text.ElideRight
                            text: pkgRow.modelData.name; size: Theme.tSub; weight: Theme.wMedium
                        }
                        Label {
                            id: versions
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: parent.width * 0.6; wrapMode: Text.WrapAnywhere
                            horizontalAlignment: Text.AlignRight
                            text: pkgRow.modelData.from + " → " + pkgRow.modelData.to
                            size: Theme.tFootnote; tabular: true; color: Theme.textSecondary
                        }
                    }
                }
            }
        }
    }
    ScrollFade { flickable: list }
    ScrollHint { flickable: list; anchors { right: parent.right; top: list.top; bottom: list.bottom; rightMargin: Theme.s1 } }

    Item {
        id: foot
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.s4; rightMargin: Theme.s4; bottomMargin: Theme.s4 }
        height: Math.max(buttons.implicitHeight, blocked.visible ? blocked.implicitHeight : 0)
        Label {
            id: blocked
            visible: !!view.r && !!Updates.safety.undoIssue
            anchors { left: parent.left; right: buttons.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
            wrapMode: Text.Wrap
            text: Updates.safety.undoIssue
            size: Theme.tFootnote; color: Theme.textSecondary
        }
        Row {
            id: buttons
            anchors.right: parent.right
            spacing: Theme.s2
            Button { id: backBtn; text: view.r ? "Keep the update" : "Back"; onClicked: view.closed() }
            Button {
                id: goBtn
                visible: !!view.r
                primary: true
                enabled: Updates.undo.ready && !Updates.safety.undoIssue && !Updates.running
                text: Updates.safety.undoIssue ? "Undo paused" : Updates.helperStale ? "Set up first" : Undo.button(view.r)
                label: text + ". " + (Updates.safety.undoIssue || "Asks for your password first")
                onClicked: Updates.undoLast()
            }
        }
    }
}
