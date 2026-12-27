import QtQuick
import qs.config
import qs.services
import "../../services/computers.mjs" as Logic
import "../../services/dropShelf.mjs" as DropShelfLogic

Row {
    required property var shelf
    readonly property bool over: bucketDrop.containsDrag || keepDrop.containsDrag || textDrop.containsDrag || ownDrop.containsDrag || farDrop.containsDrag || guestDrop.containsDrag
    spacing: Theme.s2
    DropShelfTarget {
        width: shelf.tileW
        icon: "bookmark"
        title: "Buckets"
        sub: "Save"
        lit: bucketDrop.containsDrag || shelf.stagedTarget === "bucket"
        DropArea {
            id: bucketDrop
            anchors.fill: parent
            keys: ["text/uri-list", "text/plain*"]
            onEntered: drag => shelf.dragEnter(drag.urls, drag.hasText ? drag.text : "")
            onExited: shelf.dragLeave()
            onDropped: drop => { if (shelf.dropped(drop.urls, drop.hasText ? drop.text : "", "bucket")) drop.accept(Qt.CopyAction); }
        }
    }
    DropShelfTarget {
        width: shelf.tileW
        icon: "tray-arrow-down"
        title: "Keep here"
        sub: shelf.dragPaths.length ? DropShelfLogic.title(shelf.dragPaths) : "On the shelf"
        lit: keepDrop.containsDrag
        DropArea {
            id: keepDrop
            anchors.fill: parent
            keys: ["text/uri-list", "text/plain*"]
            onEntered: drag => shelf.dragEnter(drag.urls, drag.hasText ? drag.text : "")
            onExited: shelf.dragLeave()
            onDropped: drop => { if (shelf.dropped(drop.urls, drop.hasText ? drop.text : "", "keep")) drop.accept(Qt.CopyAction); }
        }
    }
    DropShelfTarget {
        width: shelf.tileW
        icon: "device-mobile"
        title: "My phone"
        sub: "Paired device"
        lit: ownDrop.containsDrag || shelf.stagedTarget === "phone"
        DropArea {
            id: ownDrop
            anchors.fill: parent
            keys: ["text/uri-list", "text/plain*"]
            onEntered: drag => shelf.dragEnter(drag.urls, drag.hasText ? drag.text : "")
            onExited: shelf.dragLeave()
            onDropped: drop => { if (shelf.dropped(drop.urls, drop.hasText ? drop.text : "", "phone")) drop.accept(Qt.CopyAction); }
        }
    }
    DropShelfTarget {
        readonly property var words: Logic.tile(Computers.shown)
        visible: shelf.toComputer
        width: shelf.tileW
        icon: "desktop-tower"
        title: visible ? words.title : ""
        sub: visible ? words.sub : ""
        lit: farDrop.containsDrag || shelf.stagedTarget === "computer"
        DropArea {
            id: farDrop
            anchors.fill: parent
            keys: ["text/uri-list"]
            onEntered: drag => shelf.dragEnter(drag.urls, drag.hasText ? drag.text : "")
            onExited: shelf.dragLeave()
            onDropped: drop => { if (shelf.dropped(drop.urls, drop.hasText ? drop.text : "", "computer")) drop.accept(Qt.CopyAction); }
        }
    }
    DropShelfTarget {
        width: shelf.tileW
        icon: "qr-code"
        title: "Someone nearby"
        sub: "One-time code"
        lit: guestDrop.containsDrag || shelf.stagedTarget === "nearby"
        DropArea {
            id: guestDrop
            anchors.fill: parent
            keys: ["text/uri-list", "text/plain*"]
            onEntered: drag => shelf.dragEnter(drag.urls, drag.hasText ? drag.text : "")
            onExited: shelf.dragLeave()
            onDropped: drop => { if (shelf.dropped(drop.urls, drop.hasText ? drop.text : "", "nearby")) drop.accept(Qt.CopyAction); }
        }
    }
    DropShelfTarget {
        visible: shelf.dragReadable && shelf.dragPaths.length > 0
        width: shelf.tileW
        icon: "text-aa"
        title: "Copy text"
        sub: "From images and PDFs"
        lit: textDrop.containsDrag
        DropArea {
            id: textDrop
            anchors.fill: parent
            keys: ["text/uri-list", "text/plain*"]
            onEntered: drag => shelf.dragEnter(drag.urls, drag.hasText ? drag.text : "")
            onExited: shelf.dragLeave()
            onDropped: drop => { if (shelf.dropped(drop.urls, drop.hasText ? drop.text : "", "read")) drop.accept(Qt.CopyAction); }
        }
    }
}
