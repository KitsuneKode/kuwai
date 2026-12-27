import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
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
    readonly property bool clearing: !!words && words.clearPill.pending
    readonly property bool busy: reader.running
    readonly property bool blocked: Saver.sessionAway || Notifs.sharing || Clipboard.recSince > 0
    readonly property bool talking: (phase === "phone" || phase === "computer") && !blocked
    readonly property alias bridge: bridge
    readonly property bool acceptsDrop: !blocked && !talking && phase !== "reading"
    property string stagedTarget: ""
    readonly property real tileW: (width - Theme.s3 * 2 - Theme.s2 * (tileCount - 1)) / tileCount
    readonly property bool toComputer: dragPaths.length > 0 && Computers.shown.length > 0
    readonly property int tileCount: 4 + (dragReadable && dragPaths.length ? 1 : 0) + (toComputer ? 1 : 0)
    visible: open && !blocked
    property real arrived: 1
    opacity: arrived
    transform: Translate { y: Theme.reduceMotion ? 0 : (shelf.arrived - 1) * Theme.s3 }
    onVisibleChanged: if (visible) arrive.restart()
    NumberAnimation { id: arrive; target: shelf; property: "arrived"; from: 0; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    width: Math.min(parent ? parent.width - Theme.s4 : Theme.panelXL,
                    phase === "targets" ? Math.min(Theme.panelXL, Theme.sp(152) * tileCount + Theme.s3 * 2 + Theme.s2 * (tileCount - 1))
                    : talking ? Math.min(Theme.panelXL, Theme.sp(460)) : Math.min(Theme.panelS, Theme.sp(400)))
    height: (phase === "targets" ? targetsLoader.implicitHeight : talking && phone ? phone.implicitHeight : wordsLoader.implicitHeight) + Theme.s3 * 2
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
    readonly property bool overTarget: !!targets && targets.over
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
        if (!offer) { note = "Drop up to 200 files or a shorter note"; phase = "note"; return false; }
        const paths = offer.paths;
        if (mode === "bucket") {
            Buckets.save({ op: "save", paths, text: offer.text });
            close();
            return true;
        }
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
        if (words) words.clearPill.rearm();
        phase = "kept";
    }
    function close() {
        if (phase === "computer" && phone) phone.reset();
        if (phase === "phone" && (PhoneTransfer.stage === "finding" || (!PhoneTransfer.running && !PhoneTransfer.terminal))) PhoneTransfer.cancel();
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
        words.copiedPill.rearm();
        words.copiedPill.press();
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
        PhoneTransfer.open(paths, text, mode);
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
                onKept: paths => { shelf.close(); shelf.reopen(); }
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
        function onPhoneFile(name, path) {
            if (name && name === shelf.screenName && path) shelf.share([path], "", "");
        }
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
            else if (st.mode === "phone") {
                shelf.phase = "phone";
                phone.job = { paths, mode: st.action || "" };
                phone.detail = st.detail;
                phone.managing = st.managing || null;
                phone.expanded = !!st.expanded;
                if (st.menu) Qt.callLater(phone.openMore);
                if (st.bucketMenu) Qt.callLater(phone.openBuckets);
            }
            else if (st.mode === "computer") { shelf.phase = "computer"; phone.paths = paths; phone.name = st.target || ""; phone.detail = st.detail; }
            else if (st.mode === "reading") { shelf.readPaths = paths; shelf.phase = "reading"; }
            else if (st.mode === "read") { shelf.readPaths = paths; shelf.readText = String(st.text || ""); shelf.showRead(); }
            else if (st.mode === "note") { shelf.note = String(st.note || ""); shelf.phase = "note"; }
            else if (st.mode === "kept") shelf.reopen();
        }
    }

    readonly property var targets: targetsLoader.item
    OnceLoader {
        id: targetsLoader
        wanted: shelf.phase === "targets"
        anchors.centerIn: parent
        sourceComponent: Component { DropShelfTargets { shelf: targetsLoader.parent } }
    }

    readonly property var words: wordsLoader.item
    OnceLoader {
        id: wordsLoader
        wanted: shelf.open && shelf.phase !== "targets" && !shelf.talking
        active: wanted || met || shelf.phase === "targets" || shelf.files.length > 0
        asynchronous: !wanted
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s3; rightMargin: Theme.s3 }
        sourceComponent: Component { DropShelfWords { shelf: wordsLoader.parent } }
    }

    Keys.forwardTo: talking ? [] : [presses]
    PressKeys { id: presses; arrows: true }
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Z && (e.modifiers & Qt.ControlModifier)) {
            e.accepted = !!words && (words.copiedPill.undo() || words.clearPill.undo());
        } else if (e.key === Qt.Key_Escape && shelf.open) {
            shelf.close();
            e.accepted = true;
        } else if (shelf.talking && phoneLoader.item) {
            e.accepted = phoneLoader.item.keys.handle(e);
        }
    }
}
