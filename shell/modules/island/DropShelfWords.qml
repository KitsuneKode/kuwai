import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/dropShelf.mjs" as DropShelfLogic

Column {
    required property var shelf
    readonly property alias copiedPill: copiedPill
    readonly property alias clearPill: clearPill
    spacing: Theme.s2

    Row {
        visible: shelf.phase === "reading" || shelf.phase === "read"
        width: parent.width
        spacing: Theme.s3
        ClippingRectangle {
            id: thumb
            width: Math.min(Theme.sp(shelf.phase === "reading" ? 160 : 64), Math.round(shelf.width * 0.4))
            height: Math.round(width * 0.66)
            radius: Theme.r2
            color: Theme.wash(2)
            readonly property bool picture: DropShelfLogic.kindOf(shelf.readFirst) === "image"
            Image {
                anchors.fill: parent
                visible: thumb.picture
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(Theme.sp(160) * 2, Theme.sp(160) * 2)
                source: thumb.picture ? DropShelfLogic.uriList([shelf.readFirst]).trim() : ""
            }
            Icon {
                visible: !thumb.picture
                anchors.centerIn: parent
                name: "file-pdf"
                size: Theme.sp(Theme.glyphXL)
                color: Theme.textSecondary
            }
            Rectangle {
                id: sweep
                visible: shelf.phase === "reading" && !Theme.reduceMotion
                width: thumb.width * 0.45
                height: thumb.height
                property real pos: 0
                x: -width + pos * (thumb.width + width)
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 0.5; color: Theme.wash(5) }
                    GradientStop { position: 1; color: "transparent" }
                }
                NumberAnimation on pos {
                    running: sweep.visible && shelf.visible
                    from: 0; to: 1
                    duration: Theme.shimmerMs
                    loops: Animation.Infinite
                    easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine
                }
            }
            ImageEdge { radius: Theme.r2 }
        }
        Column {
            width: parent.width - thumb.width - Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s1
            Shimmer {
                visible: shelf.phase === "reading"
                text: "Reading…"
                size: Theme.tSub
                weight: Theme.wSemibold
                color: Theme.textSecondary
                active: shelf.phase === "reading"
            }
            Label {
                visible: shelf.phase === "read"
                width: parent.width
                text: DropShelfLogic.preview(shelf.readText, 3)
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                size: Theme.tSub
                color: Theme.textPrimary
            }
            Label {
                visible: shelf.phase === "reading"
                width: parent.width
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 2
                elide: Text.ElideMiddle
                text: DropShelfLogic.title(shelf.readPaths)
                size: Theme.tFootnote
                color: Theme.textTertiary
            }
        }
    }

    Row {
        visible: shelf.phase === "read"
        spacing: Theme.s2
        Ui.CommitPill {
            id: copiedPill
            kind: "undo"
            pendingText: "Text copied · Undo"
            text: "Text copied"
            enabled: shelf.phase === "read"
            onUndone: { shelf.restoreClip(); shelf.afterRead(); }
            onCommitted: { shelf.prevClip = null; shelf.afterRead(); }
        }
        Ui.Button {
            height: Theme.sp(28); size: Theme.tFootnote
            kind: "quiet"
            text: "Done"
            onClicked: { shelf.prevClip = null; shelf.afterRead(); }
        }
    }

    Item {
        visible: shelf.phase === "note"
        width: parent.width
        height: Theme.sp(28)
        Row {
            anchors { left: parent.left; right: noteDone.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
            spacing: Theme.s2
            Icon { anchors.verticalCenter: parent.verticalCenter; name: "warning-circle"; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Theme.sp(Theme.glyphS) - Theme.s2
                elide: Text.ElideRight
                text: shelf.note
                size: Theme.tSub; color: Theme.textPrimary
            }
        }
        Ui.Button {
            id: noteDone
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            height: Theme.sp(24); size: Theme.tFootnote
            kind: "quiet"
            text: "Dismiss"
            onClicked: shelf.afterRead()
        }
    }

    Item {
        visible: shelf.phase === "kept"
        width: parent.width
        height: Theme.sp(24)
        Item {
            id: allHandle
            anchors { left: parent.left; right: keptDone.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
            height: parent.height
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction
            Drag.mimeData: ({ "text/uri-list": DropShelfLogic.uriList(shelf.files) })
            Drag.active: allDrag.active
            DragHandler { id: allDrag; target: null; enabled: shelf.files.length > 0 && !shelf.clearing }
            HoverHandler { cursorShape: Qt.OpenHandCursor }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                spacing: Theme.s2
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "tray"; size: Theme.sp(Theme.glyphS); color: Theme.accent }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - Theme.sp(Theme.glyphS) - Theme.s2
                    elide: Text.ElideMiddle
                    text: shelf.clearing ? "Shelf cleared" : DropShelfLogic.title(shelf.files)
                    size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textPrimary
                }
            }
            Accessible.role: Accessible.Grouping
            Accessible.name: "Kept files: " + DropShelfLogic.title(shelf.files) + ". Drag to drop them all."
        }
        Ui.Button {
            id: keptDone
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            height: Theme.sp(24); size: Theme.tFootnote
            kind: "quiet"
            text: "Done"
            onClicked: shelf.close()
        }
    }

    Item {
        visible: shelf.phase === "kept" && !shelf.clearing
        width: parent.width
        height: Math.min(chips.implicitHeight, Theme.sp(96))
        Flickable {
            id: chipList
            anchors.fill: parent
            contentWidth: width
            contentHeight: chips.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Flow {
                id: chips
                property KeyGroup keyGroup: KeyGroup {}
                width: chipList.width
                spacing: Theme.s1
                Repeater {
                    model: shelf.phase === "kept" ? shelf.files : []
                    DropShelfChip {
                        required property string modelData
                        path: modelData
                        icon: shelf.kindIcon(modelData)
                        maxWidth: chips.width
                    }
                }
            }
        }
        ScrollFade { flickable: chipList }
        ScrollHint { flickable: chipList; inside: true }
    }

    Flow {
        visible: shelf.phase === "kept"
        width: parent.width
        spacing: Theme.s2
        Ui.Button {
            visible: !shelf.clearing
            height: Theme.sp(28); size: Theme.tFootnote
            kind: "primary"
            text: "Copy"
            onClicked: shelf.copyFiles()
        }
        Ui.Button {
            visible: !shelf.clearing && shelf.keptReadable.length > 0
            height: Theme.sp(28); size: Theme.tFootnote
            kind: "secondary"
            text: shelf.busy ? "Reading…" : "Copy text"
            onClicked: { shelf.before = "kept"; shelf.startRead(shelf.keptReadable); }
        }
        Ui.Button {
            visible: !shelf.clearing && shelf.files.length === 1 && DropShelfLogic.kindOf(shelf.files[0]) === "image"
            height: Theme.sp(28); size: Theme.tFootnote
            kind: "secondary"
            text: "Annotate"
            onClicked: shelf.annotate()
        }
        Ui.Button {
            visible: !shelf.clearing && shelf.files.length > 0
            height: Theme.sp(28); size: Theme.tFootnote
            kind: "secondary"
            text: shelf.files.length > 1 ? "Copy paths" : "Copy path"
            onClicked: shelf.copyPath()
        }
        Ui.Button {
            visible: !shelf.clearing && shelf.files.length > 0
            height: Theme.sp(28); size: Theme.tFootnote
            kind: "secondary"
            text: "Send to phone"
            onClicked: shelf.share(shelf.files, "", "")
        }
        Ui.Button {
            visible: !shelf.clearing && shelf.files.length > 0 && Computers.shown.length > 0
            height: Theme.sp(28); size: Theme.tFootnote
            kind: "secondary"
            text: Computers.shown.length === 1 ? "Send to " + Computers.shown[0].name : "Send to computer"
            onClicked: shelf.sendAway(shelf.files)
        }
        Ui.Button {
            visible: !shelf.clearing && shelf.files.length > 0
            height: Theme.sp(28); size: Theme.tFootnote
            kind: "secondary"
            text: "Reveal"
            onClicked: shelf.revealFiles()
        }
        Ui.Button {
            visible: !shelf.clearing && shelf.files.length === 1
            height: Theme.sp(28); size: Theme.tFootnote
            kind: "quiet"
            text: "Open"
            onClicked: shelf.openFile()
        }
        Ui.CommitPill {
            id: clearPill
            kind: "undo"
            text: "Clear all"
            pendingText: "Cleared · Undo"
            enabled: shelf.phase === "kept"
            onCommitted: { Island.shelfClear(); clearPill.rearm(); shelf.phase = ""; }
        }
    }
}
