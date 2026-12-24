import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/computers.mjs" as Logic
import "../../services/dropShelf.mjs" as DropShelfLogic

Item {
    id: shelf
    property string screenName: ""
    property string phase: ""
    property var dragPaths: []
    property var readPaths: []
    property string readText: ""
    property string note: ""
    property var prevClip: null
    readonly property var files: Island.shelfFiles
    readonly property bool open: phase !== ""
    readonly property bool dragReadable: !dragPaths.length || DropShelfLogic.readable(dragPaths).length > 0
    readonly property var keptReadable: DropShelfLogic.readable(files)
    readonly property string readFirst: readPaths.length ? readPaths[0] : ""
    readonly property bool clearing: clearPill.pending
    readonly property bool blocked: Saver.sessionAway || Notifs.sharing || Clipboard.recSince > 0
    readonly property bool talking: (phase === "phone" || phase === "computer") && !blocked
    readonly property alias bridge: bridge
    readonly property bool acceptsDrop: !blocked && !talking && phase !== "reading"
    property string stagedTarget: ""
    readonly property real tileW: (width - Theme.s3 * 2 - Theme.s2 * (tileCount - 1)) / tileCount
    readonly property bool toComputer: dragPaths.length > 0 && Computers.shown.length > 0
    readonly property int tileCount: 3 + (dragReadable && dragPaths.length ? 1 : 0) + (toComputer ? 1 : 0)
    visible: open && !blocked
    property real arrived: 1
    opacity: arrived
    transform: Translate { y: Theme.reduceMotion ? 0 : (shelf.arrived - 1) * Theme.s3 }
    onVisibleChanged: if (visible) arrive.restart()
    NumberAnimation { id: arrive; target: shelf; property: "arrived"; from: 0; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    width: Math.min(parent ? parent.width - Theme.s4 : Theme.panelXL,
                    phase === "targets" ? Math.min(Theme.panelXL, Theme.sp(152) * tileCount + Theme.s3 * 2 + Theme.s2 * (tileCount - 1))
                    : talking ? Math.min(Theme.panelXL, Theme.sp(460)) : Math.min(Theme.panelS, Theme.sp(400)))
    height: (phase === "targets" ? targetsRow.implicitHeight : talking && phone ? phone.implicitHeight : contentCol.implicitHeight) + Theme.s3 * 2
    onBlockedChanged: if (blocked && open) close()
    z: 950

    onPhaseChanged: {
        if (phase !== "") Island.shelfOpenOn = screenName;
        else if (Island.shelfOpenOn === screenName) Island.shelfOpenOn = "";
    }
    onFilesChanged: if (phase === "kept" && !files.length) phase = ""

    Timer { id: fold; interval: Theme.undoMs * 2; running: shelf.phase === "kept" && !hover.hovered && !shelf.clearing; onTriggered: shelf.phase = "" }
    Timer { id: leaveGrace; interval: Theme.hoverLeaveMs; onTriggered: shelf.settleDrag() }
    Timer { id: noteClear; interval: Theme.undoMs; running: shelf.phase === "note" && !hover.hovered; onTriggered: shelf.afterRead() }
    HoverHandler { id: hover }

    property string before: ""
    property bool hot: false
    readonly property bool overTarget: keepDrop.containsDrag || textDrop.containsDrag || ownDrop.containsDrag || farDrop.containsDrag || guestDrop.containsDrag
    function dragEnter(urls, text) {
        if (!acceptsDrop) return;
        leaveGrace.stop();
        hot = true;
        stagedTarget = "";
        if (phase === "reading") return;
        if (phase !== "targets") before = phase;
        dragPaths = DropShelfLogic.offer(urls, text)?.paths || [];
        phase = "targets";
    }
    function dragLeave() { hot = false; leaveGrace.restart(); }
    function settleDrag() {
        if (hot || overTarget || phase !== "targets") return;
        phase = before === "kept" && files.length ? "kept" : before === "read" || before === "note" ? before : "";
    }
    function dropped(urls, text, mode) {
        leaveGrace.stop();
        hot = false;
        if (!acceptsDrop) return false;
        const offer = DropShelfLogic.offer(urls, text);
        if (!offer) { note = "Drop up to 20 files or a shorter note"; phase = "note"; return false; }
        const paths = offer.paths;
        if (mode === "phone" || mode === "nearby" || !paths.length) {
            share(paths, offer.text, mode === "keep" ? "note" : mode);
            return true;
        }
        if (mode === "computer") { sendAway(paths); return true; }
        const readable = DropShelfLogic.readable(paths);
        if (mode === "read" && readable.length) startRead(readable);
        else keep(paths);
        return true;
    }
    function keep(paths) {
        Island.shelfKeep(paths);
        clearPill.rearm();
        phase = "kept";
    }
    function close() {
        if (phone) phone.reset();
        phase = "";
        dragPaths = [];
        stagedTarget = "";
        readText = "";
    }
    function reopen() { if (files.length && !blocked) phase = "kept"; }

    property var readQueue: []
    property var readParts: []
    property int readCode: 0
    property bool readExited: false
    property bool readStreamed: false
    function startRead(paths) {
        if (reader.running) return;
        readPaths = paths;
        readText = "";
        readParts = [];
        readCode = 0;
        readQueue = paths.slice();
        phase = "reading";
        readNext();
    }
    function readNext() {
        if (!readQueue.length) { finishRead(); return; }
        const p = readQueue[0];
        readQueue = readQueue.slice(1);
        readExited = false;
        readStreamed = false;
        reader.command = [Paths.bin + "/kuwai-ocr", p];
        reader.running = true;
    }
    function readDone() {
        if (!readExited || !readStreamed) return;
        const t = readOut.text.trim();
        if (t) readParts = readParts.concat([t]);
        readNext();
    }
    function finishRead() {
        const text = readParts.join("\n\n");
        if (!text) {
            note = readCode === 3 ? "Copying text isn’t set up on this computer yet"
                : readCode === 5 ? "Only images and PDFs have text to copy"
                : readCode === 4 ? "No text found"
                : "Couldn’t read the text";
            phase = "note";
            return;
        }
        readText = text;
        prevClip = Clipboard.raw.length ? Clipboard.raw[0] : null;
        Clipboard.copyText(text);
        showRead();
    }
    function showRead() {
        phase = "read";
        copiedPill.rearm();
        copiedPill.press();
    }
    function restoreClip() {
        if (readText) Clipboard.run(["undo-copy", prevClip ? Clipboard.ref(prevClip) : ""], readText);
        prevClip = null;
    }
    function afterRead() {
        readText = "";
        readParts = [];
        if (phase === "read" || phase === "note") phase = files.length && before === "kept" ? "kept" : "";
    }

    Process {
        id: reader
        stdout: StdioCollector {
            id: readOut
            onStreamFinished: { shelf.readStreamed = true; shelf.readDone(); }
        }
        onExited: code => {
            if (code !== 0 && (shelf.readCode === 0 || code === 3)) shelf.readCode = code;
            shelf.readExited = true;
            shelf.readDone();
        }
    }

    function copyFiles() {
        if (!files.length) return;
        Quickshell.execDetached(["wl-copy", "--type", "text/uri-list", "--", DropShelfLogic.uriList(files)]);
        Moments.show({ kind: "copied", glyph: "copy", label: files.length > 1 ? files.length + " files copied" : "File copied", value: DropShelfLogic.title(files), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function copyPath() {
        if (!files.length) return;
        Clipboard.copyText(DropShelfLogic.pathsText(files));
        Moments.show({ kind: "copied", glyph: "copy", label: files.length > 1 ? "Paths copied" : "Path copied", value: DropShelfLogic.title(files), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function annotate() {
        if (files.length !== 1) return;
        const p = files[0];
        phase = "";
        Clipboard.annotateShot(p);
    }
    function openFile() {
        if (files.length !== 1) return;
        const p = files[0];
        phase = "";
        Apps.open(p);
    }
    function revealFiles() {
        if (!files.length) return;
        const dirs = DropShelfLogic.revealDirs(files);
        phase = "";
        for (let i = 0; i < dirs.length; i++) Apps.open(dirs[i]);
    }
    function share(paths, text, mode) {
        if (blocked || talking) return;
        phase = "phone";
        phone.show(paths, text);
        if (mode) phone.start(mode);
    }
    function sendAway(paths) {
        if (blocked || talking || !paths.length || !Computers.shown.length) return;
        phase = "computer";
        phone.show(paths);
    }
    Item {
        id: bridge
        visible: shelf.phase === "targets"
        width: shelf.width
        y: -Theme.s2
        height: shelf.height + Theme.s2
        DropArea {
            anchors.fill: parent
            keys: ["text/uri-list", "text/plain*"]
            onEntered: drag => shelf.dragEnter(drag.urls, drag.hasText ? drag.text : "")
            onExited: shelf.dragLeave()
            onDropped: drop => { if (shelf.dropped(drop.urls, drop.hasText ? drop.text : "", "keep")) drop.accept(Qt.CopyAction); }
        }
    }
    Ui.MenuSurface { anchors.fill: parent; radius: Theme.r3 }

    readonly property var phone: phoneLoader.item
    Loader {
        id: phoneLoader
        active: shelf.phase === "phone" || shelf.phase === "computer"
        visible: shelf.talking
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s3; rightMargin: Theme.s3 }
        sourceComponent: shelf.phase === "computer" ? computerCard : phoneCard
        Component {
            id: phoneCard
            PhoneShare {
                onClosed: shelf.close()
                onKept: paths => { shelf.close(); shelf.keep(paths); }
            }
        }
        Component { id: computerCard; ComputerSend { onClosed: shelf.close() } }
    }
    function kindIcon(p) {
        const k = DropShelfLogic.kindOf(p);
        return k === "image" ? "image" : k === "pdf" ? "file-pdf" : k === "folder" ? "folder" : "file";
    }

    Connections {
        target: Island
        function onShelfShow(name) { if (!shelf.talking && (!name || name === shelf.screenName)) shelf.reopen(); }
        function onPanelChanged() { if (Island.panel && shelf.talking) shelf.close(); }
        function onPhoneShow(name, mode) {
            if (name ? name !== shelf.screenName : Hyprland.focusedMonitor && Hyprland.focusedMonitor.name !== shelf.screenName) return;
            shelf.share(shelf.files, "", mode);
        }
        function onShelfStageChanged() {
            const st = Island.shelfStage;
            if (!st || shelf.blocked || shelf.talking) return;
            const here = st.screen ? st.screen === shelf.screenName
                : !Hyprland.focusedMonitor || Hyprland.focusedMonitor.name === shelf.screenName || !shelf.screenName;
            if (!here) return;
            const paths = Array.isArray(st.paths) ? st.paths.map(String) : [];
            if (st.mode === "keep") { if (paths.length) shelf.keep(DropShelfLogic.parseDrop(paths, "")); }
            else if (st.mode === "targets") { shelf.stagedTarget = st.target || ""; shelf.dragPaths = paths; shelf.phase = "targets"; }
            else if (st.mode === "phone") { shelf.share(paths, "", ""); phone.detail = st.detail; }
            else if (st.mode === "computer") { shelf.phase = "computer"; phone.paths = paths; phone.name = st.target || ""; phone.detail = st.detail; }
            else if (st.mode === "reading") { shelf.readPaths = paths; shelf.phase = "reading"; }
            else if (st.mode === "read") { shelf.readPaths = paths; shelf.readText = String(st.text || ""); shelf.showRead(); }
            else if (st.mode === "note") { shelf.note = String(st.note || ""); shelf.phase = "note"; }
            else if (st.mode === "kept") shelf.reopen();
        }
    }

    Row {
        id: targetsRow
        visible: shelf.phase === "targets"
        anchors.centerIn: parent
        spacing: Theme.s2
        DropShelfTarget {
            id: keepTile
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

    Column {
        id: contentCol
        visible: shelf.phase !== "targets" && !shelf.talking
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s3; rightMargin: Theme.s3 }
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
                text: reader.running ? "Reading…" : "Copy text"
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

    Keys.forwardTo: talking ? [] : [presses]
    PressKeys { id: presses; arrows: true }
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Z && (e.modifiers & Qt.ControlModifier)) {
            e.accepted = copiedPill.undo() || clearPill.undo();
        } else if (e.key === Qt.Key_Escape && shelf.open) {
            shelf.close();
            e.accepted = true;
        } else if (shelf.talking && phoneLoader.item) {
            e.accepted = phoneLoader.item.keys.handle(e);
        }
    }
}
