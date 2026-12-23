import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/notes.mjs" as N
import "../island/panelSwipe.mjs" as PanelSwipe

Scope {
    id: root

    readonly property bool open: Notes.shown
    readonly property var hostScreen: Notes.screen || Screens.focused
    Spring { id: grow; tier: root.open ? Theme.surfaceKeyIn : Theme.surfaceKeyOut; epsilon: 0.001; target: root.open ? 1 : 0 }
    readonly property real g: Math.max(0, Math.min(1, grow.value))
    readonly property bool shownAtAll: root.open || grow.value > 0.003

    property string query: ""
    property bool makingFolder: false
    property bool confirming: false
    property bool deleting: false
    property bool failedRead: false
    readonly property var shownNotes: {
        const folders = Notes.folders.filter(f => f.toLowerCase().includes(query.trim().toLowerCase()))
            .map(f => ({ folder: true, title: f, path: Notes.folder + "/" + f }));
        if (Notes.folder !== Notes.dir) folders.unshift({ folder: true, title: "Up one level", path: Notes.folder.slice(0, Notes.folder.lastIndexOf("/")), up: true });
        const hits = new Set(Notes.query === query ? Notes.matches : []);
        return folders.concat(N.filterNotes(Notes.notes, query, hits).filter(n => query.trim() || !n.name.includes("/")));
    }
    onQueryChanged: {
        Notes.matches = [];
        Notes.snippets = ({});
        Notes.query = query;
        search.restart();
    }
    Timer { id: search; interval: Theme.durBase; onTriggered: if (root.open) Notes.refresh() }
    function browse(path) {
        confirming = false;
        makingFolder = false;
        if (filterField) filterField.clear();
        if (newField) newField.clear();
        Notes.browse(path);
        sel = 0;
    }
    function removeNote() {
        if (!docReady || deleting || dirty || Notes.writing[activePath]) return;
        confirming = false;
        deleting = true;
        const path = activePath;
        Notes.deleteNote(path, ok => {
            root.deleting = false;
            if (ok) {
                root.docReady = false;
                delete root.carets[path];
                root.load(Notes.file, true);
            }
        });
    }
    function restore() {
        Notes.problem = "";
        Notes.undoDelete(path => {
            root.browse(path.slice(0, path.lastIndexOf("/")));
            root.load(path, true);
        });
    }
    property int sel: 0
    property bool picking: false
    property string activePath: Notes.file
    readonly property var activeNote: Notes.notes.find(n => n.path === root.activePath) || null
    readonly property string activeTitle: root.activeNote ? root.activeNote.title : N.titleOf(root.activePath.split("/").pop(), new Date())
    property string docText: ""
    property string stamp: ""
    property var drafts: ({})
    readonly property var draft: drafts[activePath]
    readonly property string failedPath: draft && draft.error ? activePath : Object.keys(drafts).find(p => drafts[p].error) || ""
    readonly property bool conflict: !!draft && draft.error === "conflict"
    property bool openingEditor: false
    property bool docReady: false
    property int loadSeq: 0
    property bool unsaved: false
    readonly property bool dirty: root.docReady && (root.unsaved || !!root.draft)
    property int tasksAll: 0
    property int tasksDone: 0

    property Item editor: null
    property Highlighter highlighter: Highlighter {}
    property Item filterField: null
    property Item newField: null
    signal docReplaced(bool keep)
    signal restoreDeleteFocus()

    property var carets: ({})
    property bool resumeNext: false
    readonly property bool away: Saver.showing || Saver.locked || Saver.screensOff
    function cool() {
        if (open || shownAtAll) return;
        coolTimer.stop();
        highlighter.clear();
        editor = null;
        filterField = null;
        newField = null;
        if (!dirty && !Notes.writing[activePath]) {
            docText = "";
            stamp = "";
            docReady = false;
        }
    }
    onAwayChanged: if (away && coolTimer.running) cool()
    Timer { id: coolTimer; interval: Theme.panelForgetMs; onTriggered: root.cool() }
    onOpenChanged: {
        if (open) {
            coolTimer.stop();
            confirming = false;
            makingFolder = false;
            query = "";
            sel = 0;
            picking = false;
            resumeNext = true;
            load(Notes.owns(activePath) ? activePath : Notes.file, true);
        } else {
            if (editor && docReady) editor.seal(editor.cur);
            flush();
            openingEditor = false;
            if (editor && docReady) carets[activePath] = { row: editor.cur, pos: editor.caret() };
            coolTimer.restart();
        }
    }
    onShownNotesChanged: sel = Math.max(0, Math.min(sel, shownNotes.length - 1))

    function load(path, again) {
        if (deleting || !Notes.owns(path)) return;
        Notes.problem = "";
        failedRead = false;
        confirming = false;
        if (path === activePath && docReady && !again) return;
        flush();
        const keep = path === activePath && docReady;
        activePath = path;
        docReady = false;
        openingEditor = false;
        const seq = ++loadSeq;
        if (draft) {
            stamp = draft.stamp;
            adopt(draft.text, keep);
            return;
        }
        Notes.readNote(path, (text, ok, version) => {
            if (seq !== root.loadSeq) return;
            if (!ok) { root.failedRead = true; return; }
            root.stamp = version;
            root.adopt(text, keep);
        });
    }
    function adopt(text, keep) {
        ++loadSeq;
        unsaved = false;
        docText = text;
        docReady = true;
        docReplaced(!!keep);
        const at = resumeNext ? carets[activePath] : null;
        resumeNext = false;
        if (at && editor && open) Qt.callLater(() => { if (root.editor && root.open) root.editor.place(at.row, at.pos); });
    }
    function edited() {
        if (!docReady) return;
        confirming = false;
        openingEditor = false;
        unsaved = true;
        saveTimer.restart();
    }
    function setDraft(path, value) {
        const next = Object.assign({}, drafts);
        if (value) next[path] = value;
        else delete next[path];
        drafts = next;
    }
    function collect() {
        if (!unsaved || !editor) return;
        docText = editor.text();
        setDraft(activePath, { text: docText, stamp, error: conflict ? "conflict" : "" });
        unsaved = false;
    }
    Timer { id: saveTimer; interval: 350; onTriggered: root.flush() }
    function flush() {
        saveTimer.stop();
        const changed = unsaved;
        collect();
        if (!docReady || !draft || conflict || (!changed && Notes.writing[activePath])) return;
        saveDraft(false);
    }
    function saveDraft(force) {
        saveTimer.stop();
        collect();
        if (force) setDraft(activePath, { text: draft.text, stamp: draft.stamp, error: "" });
        const path = activePath, pending = draft;
        Notes.saveNote(path, pending.text, force ? "" : pending.stamp, (ok, version, changed) => {
            if (root.drafts[path] !== pending) return;
            const error = changed || force ? "conflict" : "failed";
            root.setDraft(path, ok ? null : { text: pending.text, stamp: pending.stamp, error });
            if (path !== root.activePath) return;
            if (ok) root.stamp = version;
            if (ok && root.openingEditor && !root.dirty && Notes.openInEditor(path)) Notes.hide();
            root.openingEditor = false;
        });
    }
    function reloadNote() {
        const path = activePath, seq = ++loadSeq;
        saveTimer.stop();
        collect();
        docReady = false;
        Notes.readNote(path, (text, ok, version) => {
            if (seq !== root.loadSeq) return;
            if (!ok) {
                root.docReady = true;
                root.failedRead = true;
                return;
            }
            root.setDraft(path, null);
            root.failedRead = false;
            root.stamp = version;
            root.adopt(text, false);
        });
    }
    Connections {
        target: Notes
        function onTouched(path) { if (path === root.activePath && !root.dirty && root.open) root.load(path, true); }
    }

    function handoff() {
        const path = activePath;
        if (!docReady || deleting || !Notes.owns(path)) return;
        if (conflict) return;
        if (dirty || Notes.writing[path]) {
            openingEditor = true;
            flush();
        } else if (Notes.openInEditor(path)) Notes.hide();
    }

    function checklist() {
        if (editor && docReady) editor.checklist();
    }
    function step(d) {
        const list = shownNotes.filter(n => !n.folder);
        if (!list.length) return;
        const at = list.findIndex(n => n.path === activePath);
        const i = Math.max(0, Math.min(list.length - 1, (at < 0 ? 0 : at) + d));
        sel = shownNotes.indexOf(list[i]);
        load(list[i].path);
    }
    function pickSel() {
        const n = shownNotes[sel];
        if (!n) return;
        if (n.folder) { browse(n.path); return; }
        load(n.path);
        focusEditor();
    }
    function focusEditor() {
        if (editor) editor.focusCaret();
    }
    function focusFilter() { if (filterField) filterField.take(); }
    function focusNew() { if (newField) newField.take(); }
    function create(name) {
        const t = String(name || "").trim();
        if (!t) return;
        Notes.problem = "";
        if (makingFolder) {
            Notes.createFolder(t, path => { root.browse(path); root.focusNew(); });
            return;
        }
        Notes.createNote(t, path => {
            if (!path) return;
            if (root.filterField) root.filterField.clear();
            root.load(path);
            if (root.newField) root.newField.clear();
            root.focusEditor();
        });
    }

    function key(e) {
        const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        const alt = (e.modifiers & Qt.AltModifier) !== 0;
        if (e.key === Qt.Key_Escape && !ctrl && !alt) { if (confirming) { confirming = false; restoreDeleteFocus(); } else Notes.hide(); return true; }
        if (alt && !ctrl && (e.key === Qt.Key_Up || e.key === Qt.Key_Down)) { step(e.key === Qt.Key_Up ? -1 : 1); return true; }
        if (!ctrl) return false;
        if (e.key === Qt.Key_E) handoff();
        else if (e.key === Qt.Key_L) checklist();
        else if (e.key === Qt.Key_N) focusNew();
        else if (e.key === Qt.Key_F || e.key === Qt.Key_K) focusFilter();
        else if (e.key === Qt.Key_S) flush();
        else return false;
        return true;
    }
    function filterKey(e) {
        if (e.key === Qt.Key_Escape) return false;
        if (key(e)) return true;
        if (e.key === Qt.Key_Down) { sel = Math.min(shownNotes.length - 1, sel + 1); picking = true; return true; }
        if (e.key === Qt.Key_Up) { sel = Math.max(0, sel - 1); picking = true; return true; }
        return false;
    }

    function iconOf(n) { return n.up ? "arrow-up" : n.folder ? "folder" : n.isInbox ? "tray" : n.isToday ? "sun" : "note"; }
    function subOf(n) {
        if (n.folder) return n.up ? Notes.folder.split("/").pop() : "Folder";
        if (query.trim() !== "" && Notes.query === query && Notes.snippets[n.name]) return Notes.snippets[n.name];
        if (n.name.includes("/")) return n.name.slice(0, n.name.lastIndexOf("/"));
        if (n.isToday) return Dates.shortDate(new Date());
        if (!n.exists) return "Empty";
        return N.ago(n.mtime, new Date());
    }

    Variants {
        model: Quickshell.screens
        LazyLoader {
            id: slot
            required property ShellScreen modelData
            active: root.shownAtAll && root.hostScreen === modelData
            PanelWindow {
                id: win
                readonly property ShellScreen modelData: slot.modelData
                screen: modelData

                readonly property real scrW: Theme.screenSize(modelData, "width", 1920)
                readonly property real scrH: Theme.screenSize(modelData, "height", 1080)
                readonly property real panelW: Math.min(Theme.sp(780), scrW - 80)
                readonly property real panelH: Math.min(Theme.sp(480), scrH - 120)
                readonly property bool inIsland: Settings.bar === "island"
                readonly property bool notch: inIsland && Settings.islandFor(modelData.name).notch
                readonly property real islandW: (Island.restShapes[modelData.name] ? Island.restShapes[modelData.name].w : 0) || Island.restWidths[modelData.name] || 220
                readonly property real pillH: inIsland ? 34 : 40

                anchors.top: true
                implicitWidth: panelW + 128
                implicitHeight: panelH + 96
                exclusionMode: inIsland ? ExclusionMode.Ignore : ExclusionMode.Normal
                color: "transparent"
                WlrLayershell.namespace: "kuwai-notes"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: root.open && !Island.authShowing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
                mask: Region {
                    item: frame
                    Region { item: win.dragging ? dragMask : null }
                }

                HyprlandFocusGrab {
                    windows: [win]
                    active: root.open && root.g > 0.5 && !Island.authShowing
                    onCleared: Notes.hide()
                }
                HoverHandler { id: winHover }

                property real pull: 0
                property bool dragging: false
                property bool committing: false
                Behavior on pull { enabled: !win.dragging && !win.committing; NumberAnimation { duration: Theme.settleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                function pulled(up) {
                    if (!root.open) return;
                    dragging = true;
                    pull = PanelSwipe.pullFor(up, Math.max(0, baseH - pillH));
                }
                function released(vy) {
                    dragging = false;
                    if (!root.open || !PanelSwipe.closes(pull, vy, Theme.swipeThreshold, Theme.swipeFlick)) { pull = 0; return; }
                    const span = Math.max(1, panelH - pillH);
                    const frac = Math.max(0, Math.min(1, (baseH - pull - pillH) / span));
                    committing = true;
                    grow.value = Math.pow(frac, 1 / 0.78);
                    grow.velocity = Math.min(0, vy * 1000 / span);
                    pull = 0;
                    committing = false;
                    Notes.hide();
                }

                function lerp(a, b, k) { return a + (b - a) * k; }
                readonly property real mh: Math.pow(root.g, 0.78)
                readonly property real baseH: Math.max(1, lerp(pillH, panelH, mh))
                readonly property real ear: notch ? 9 + 5 * Math.max(0, Math.min(1, (frame.height - pillH) / 24)) : 0
                readonly property real shapeRadius: lerp(notch ? 14 : pillH / 2, 30, root.g)
                readonly property real reveal: Math.max(0, Math.min(1, (root.g - 0.5) / 0.4))

                Item {
                    id: dragMask
                    visible: win.dragging
                    x: frame.x; y: frame.y
                    width: frame.width
                    height: Math.max(frame.height, win.baseH)
                }

                Elevation { target: frame; radius: Math.min(frame.height / 2, win.shapeRadius); strength: root.g }
                NotchShape {
                    visible: win.notch
                    x: frame.x - win.ear
                    y: frame.y
                    ear: win.ear
                    w: frame.width
                    h: frame.height
                    radius: win.shapeRadius
                    fill: Theme.notchFill
                    expand: root.g
                    capH: win.pillH
                    drawStroke: rim.strength < 0.25
                    strokeLevel: 1 - rim.strength / 0.25
                    opacity: frame.opacity
                }
                LiquidRim {
                    id: rim
                    x: frame.x - (win.notch ? win.ear : 0)
                    y: frame.y
                    width: frame.width + (win.notch ? win.ear * 2 : 0)
                    height: frame.height
                    ear: win.notch ? win.ear : 0
                    radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
                    full: win.notch ? 0 : 1
                    strength: root.g
                    light: winHover.hovered && !Theme.reduceMotion
                        ? Qt.point(winHover.point.position.x - x, winHover.point.position.y - y)
                        : Qt.point(width * 0.22, height + 90)
                    opacity: frame.opacity
                }
                Rectangle {
                    id: frame
                    width: Math.max(1, win.lerp(win.inIsland ? win.islandW : 44, win.panelW, root.g))
                    height: Math.max(1, win.baseH - win.pull)
                    x: Math.round((win.width - width) / 2)
                    y: win.notch ? 0 : 6
                    radius: win.shapeRadius
                    color: "transparent"
                    opacity: Math.min(1, root.g * 2.5)
                    clip: true
                    GlassCard {
                        visible: !win.notch
                        anchors.fill: parent
                        radius: frame.radius
                        tint: win.inIsland ? Theme.floatFill : Theme.glassTintElevated
                    }

                    FocusScope {
                        id: body
                        width: win.panelW
                        height: win.panelH
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Math.min(0, frame.height - win.panelH)
                        opacity: win.reveal
                        visible: opacity > 0.01
                        focus: true
                        Keys.onPressed: e => { if (root.key(e)) e.accepted = true; }

                        readonly property real pad: Theme.s4
                        readonly property real sideW: Math.min(Theme.sp(210), width * 0.36)
                        readonly property real footH: hints.implicitHeight + Theme.s4

                        Item {
                            id: side
                            x: body.pad
                            y: win.notch ? win.pillH : body.pad
                            width: body.sideW
                            height: body.height - y - body.footH - Theme.s2

                            NoteField {
                                id: filter
                                width: parent.width
                                placeholder: "Search notes and text…"
                                icon: "magnifying-glass"
                                handle: e => root.filterKey(e)
                                onTextChanged: { root.query = text; root.sel = 0; }
                                onAccepted: root.pickSel()
                                onEscaped: { if (text !== "") clear(); else Notes.hide(); }
                                Component.onCompleted: root.filterField = filter
                            }
                            ListView {
                                id: list
                                anchors { top: filter.bottom; topMargin: Theme.s2; bottom: newNote.top; bottomMargin: Theme.s2 }
                                width: parent.width
                                clip: true
                                spacing: 2
                                boundsBehavior: Flickable.StopAtBounds
                                model: root.shownNotes
                                currentIndex: root.sel
                                highlightFollowsCurrentItem: false
                                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                                delegate: Item {
                                    id: row
                                    required property var modelData
                                    required property int index
                                    readonly property bool active: modelData.path === root.activePath
                                    readonly property bool keyed: root.picking && filter.typing && index === root.sel
                                    readonly property bool divides: modelData.isToday === true && list.count > 2 && root.query === ""
                                    width: ListView.view.width
                                    height: Theme.sp(44) + (divides ? Theme.s2 + 1 : 0)
                                    Rectangle {
                                        id: plate
                                        width: parent.width
                                        height: Theme.sp(44)
                                        radius: Theme.r2
                                        color: row.active ? Theme.tint(Theme.accent, Theme.tintChip) : row.keyed || rowArea.containsMouse ? Theme.rowHover : "transparent"
                                        border.width: row.keyed ? 1 : 0
                                        border.color: Theme.edge(3)
                                        scale: rowArea.pressed ? Theme.pressScaleRow : 1
                                        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                                        Behavior on scale { NumberAnimation { duration: rowArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                                        Icon {
                                            id: rowIcon
                                            x: Theme.s2 + 2
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: root.iconOf(row.modelData)
                                            style: row.active ? "fill" : "auto"
                                            size: Theme.sp(Theme.glyphS)
                                            color: row.active ? Theme.accent : Theme.textSecondary
                                        }
                                        Column {
                                            anchors { left: rowIcon.right; leftMargin: Theme.s2 + 2; right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                            Label {
                                                width: parent.width
                                                elide: Text.ElideRight
                                                text: row.modelData.title
                                                size: Theme.tSub
                                                weight: Theme.wMedium
                                                color: Theme.textPrimary
                                            }
                                            Label {
                                                width: parent.width
                                                elide: Text.ElideRight
                                                text: root.subOf(row.modelData)
                                                size: Theme.tCaption
                                                color: Theme.textTertiary
                                            }
                                        }
                                        MouseArea {
                                            id: rowArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: { root.sel = row.index; root.pickSel(); }
                                        }
                                        Accessible.role: Accessible.ListItem
                                        Accessible.name: row.modelData.title
                                        Accessible.description: root.subOf(row.modelData)
                                        Accessible.selected: row.active
                                        Accessible.onPressAction: { root.sel = row.index; root.pickSel(); }
                                    }
                                    Rectangle {
                                        visible: row.divides
                                        y: plate.height + Theme.s1
                                        x: Theme.s2
                                        width: parent.width - Theme.s2 * 2
                                        height: 1
                                        color: Theme.edge(1)
                                    }
                                }
                            }
                            ScrollFade { flickable: list }
                            ScrollHint { flickable: list; anchors { right: list.right; top: list.top; bottom: list.bottom } }
                            Label {
                                visible: list.count === 0
                                anchors { top: filter.bottom; topMargin: Theme.s4; horizontalCenter: parent.horizontalCenter }
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.Wrap
                                text: "No notes match. Enter below makes one."
                                size: Theme.tFootnote
                                color: Theme.textTertiary
                            }
                            NoteField {
                                id: newNote
                                anchors.bottom: parent.bottom
                                width: parent.width - folderButton.width - Theme.s1
                                placeholder: root.makingFolder ? "Folder name" : "New note"
                                icon: "plus"
                                handle: e => e.key !== Qt.Key_Escape && root.key(e)
                                onAccepted: root.create(text)
                                onEscaped: { if (text !== "") clear(); else if (root.makingFolder) root.makingFolder = false; else root.focusEditor(); }
                                Component.onCompleted: root.newField = newNote
                            }
                            Ui.Button {
                                id: folderButton
                                anchors { right: parent.right; verticalCenter: newNote.verticalCenter }
                                kind: "quiet"
                                icon: root.makingFolder ? "x" : "folder-plus"
                                label: root.makingFolder ? "Cancel new folder" : "New folder"
                                onClicked: { root.makingFolder = !root.makingFolder; root.focusNew(); }
                            }
                        }

                        Rectangle {
                            id: split
                            x: side.x + side.width + Theme.s3
                            y: side.y
                            width: 1
                            height: side.height
                            color: Theme.edge(1)
                        }

                        Item {
                            id: work
                            x: split.x + 1 + Theme.s3
                            y: side.y
                            width: body.width - x - body.pad
                            height: side.height

                            Item {
                                id: head
                                width: parent.width
                                height: Theme.sp(34)
                                Row {
                                    id: tools
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: Theme.s1
                                    Ui.Button {
                                        id: cancelDelete
                                        visible: root.confirming
                                        kind: "quiet"
                                        text: "Cancel"
                                        label: "Keep note"
                                        onClicked: {
                                            const keyed = cancelDelete.activeFocus;
                                            root.confirming = false;
                                            if (keyed) Qt.callLater(() => deleteNote.forceActiveFocus(Qt.TabFocusReason));
                                        }
                                    }
                                    Ui.Button {
                                        visible: !root.confirming && !!Notes.deleted
                                        text: "Undo"
                                        label: "Undo delete"
                                        onClicked: root.restore()
                                    }
                                    Ui.Button {
                                        id: deleteNote
                                        Connections {
                                            target: root
                                            function onRestoreDeleteFocus() {
                                                if (deleteNote.visible && deleteNote.enabled) deleteNote.forceActiveFocus(Qt.TabFocusReason);
                                            }
                                        }
                                        visible: root.activePath !== Notes.file && root.docReady && (!root.activeNote || root.activeNote.exists)
                                        enabled: !root.dirty && !Notes.writing[root.activePath] && !root.deleting
                                        kind: root.confirming ? "danger" : "quiet"
                                        icon: "trash"
                                        text: root.confirming ? "Delete" : ""
                                        label: root.confirming ? "Confirm deletion" : "Delete note"
                                        agentConfirm: "Delete note"
                                        onClicked: {
                                            if (root.confirming) { root.removeNote(); return; }
                                            const keyed = deleteNote.activeFocus;
                                            root.confirming = true;
                                            if (keyed) Qt.callLater(() => cancelDelete.forceActiveFocus(Qt.TabFocusReason));
                                        }
                                    }
                                    Ui.Button {
                                        visible: !root.confirming
                                        enabled: root.docReady && !root.deleting && !root.conflict
                                        kind: "secondary"
                                        icon: "terminal-window"
                                        text: head.width > Theme.sp(440) && !Notes.deleted ? "Open in editor" : ""
                                        label: "Open in editor"
                                        size: Theme.tSub
                                        onClicked: root.handoff()
                                    }
                                    Ui.Button {
                                        kind: "quiet"
                                        icon: "x"
                                        label: "Close"
                                        onClicked: Notes.hide()
                                    }
                                }
                                Column {
                                    anchors { left: parent.left; right: tools.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                                    Label {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: root.activeTitle
                                        size: Theme.tHeadline
                                        weight: Theme.wSemibold
                                    }
                                    Label {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: Notes.problem || (root.failedRead ? "Couldn’t read note" : root.confirming ? "Delete this note?" : !root.docReady ? "Opening…" : root.draft && root.draft.error ? "Unsaved draft" : root.dirty || Notes.writing[root.activePath] ? "Saving…" : "Saved")
                                            + (root.docReady && root.tasksAll > 0 ? " · " + root.tasksDone + " of " + root.tasksAll + " done" : "")
                                        tabular: true
                                        size: Theme.tCaption
                                        color: (root.draft && root.draft.error) || root.failedRead || Notes.problem ? Theme.orange : Theme.textTertiary
                                    }
                                }
                            }

                            Item {
                                id: warning
                                anchors.top: head.bottom
                                width: parent.width
                                visible: root.failedPath !== ""
                                height: visible ? actions.y + actions.height : 0
                                readonly property bool here: root.failedPath === root.activePath
                                Label {
                                    id: warnTitle
                                    anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: Theme.s2 }
                                    text: !warning.here ? "Unsaved draft · " + N.titleOf(root.failedPath.split("/").pop(), new Date())
                                        : root.conflict ? "This note changed somewhere else while you were writing" : "Couldn’t save this note"
                                    size: Theme.tSub
                                    weight: Theme.wMedium
                                    color: Theme.orange
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                }
                                Label {
                                    id: warnDetail
                                    anchors { left: parent.left; right: parent.right; top: warnTitle.bottom; topMargin: Theme.s1 }
                                    text: !warning.here ? "What you typed there isn't saved yet. View it to save it again."
                                        : root.conflict ? "Keep mine saves what you typed over the other version. Use the other drops what you typed. The one you don't pick is gone."
                                        : "What you typed is still here, but only until you close kuwai."
                                    size: Theme.tFootnote
                                    color: Theme.textSecondary
                                    wrapMode: Text.Wrap
                                }
                                Flow {
                                    id: actions
                                    anchors { top: warnDetail.bottom; topMargin: Theme.s2; left: parent.left; right: parent.right }
                                    layoutDirection: Qt.RightToLeft
                                    spacing: Theme.s2
                                    Ui.Button {
                                        visible: !warning.here
                                        text: "View draft"
                                        label: "View unsaved draft"
                                        onClicked: root.load(root.failedPath)
                                    }
                                    Ui.Button {
                                        visible: root.conflict
                                        enabled: root.docReady && !Notes.writing[root.activePath]
                                        kind: "quiet"
                                        text: "Use the other"
                                        label: "Use the other version and drop what I typed"
                                        agentConfirm: "Discard draft"
                                        onClicked: root.reloadNote()
                                    }
                                    Ui.Button {
                                        visible: warning.here
                                        enabled: root.docReady && !Notes.writing[root.activePath]
                                        text: root.conflict ? "Keep mine" : "Save again"
                                        label: root.conflict ? "Keep mine and replace the other version" : "Save this note again"
                                        agentConfirm: root.conflict ? "Overwrite note" : ""
                                        onClicked: root.saveDraft(root.conflict)
                                    }
                                }
                            }
                            Item {
                                id: page
                                anchors { top: warning.bottom; topMargin: Theme.s3; bottom: parent.bottom }
                                width: parent.width

                                NoteEditor {
                                    id: editor
                                    anchors.fill: parent
                                    focus: true
                                    visible: root.docReady
                                    ready: root.docReady && !root.deleting
                                    name: "Note: " + root.activeTitle
                                    keys: e => root.key(e)
                                    highlighter: root.highlighter
                                    onChanged: root.edited()
                                    onTasksAllChanged: root.tasksAll = tasksAll
                                    onTasksDoneChanged: root.tasksDone = tasksDone
                                    Component.onCompleted: {
                                        root.editor = editor;
                                        if (root.docReady) show(root.docText, false);
                                        Qt.callLater(() => { if (root.open) editor.focusCaret(); });
                                    }
                                    Connections {
                                        target: root
                                        function onDocReplaced(keep) {
                                            if (keep && editor.text() === root.docText) return;
                                            editor.show(root.docText, keep);
                                        }
                                    }
                                }
                            }
                        }

                        KeyHints {
                            id: hints
                            x: body.pad
                            width: body.width - body.pad * 2
                            y: body.height - body.footH + Theme.s1
                            hints: [["Ctrl E", "Editor"], ["/", "Blocks"], ["Ctrl L", "Checklist"], ["Ctrl N", "New"], ["Esc", "Close"]]
                        }
                    }

                    Item {
                        id: grabber
                        z: 50
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: frame.height - height
                        width: Math.min(frame.width - 300, 180)
                        height: Theme.s5
                        visible: root.open && width >= 48 && frame.height >= win.pillH + height
                        Accessible.role: Accessible.Button
                        Accessible.name: "Close notes"
                        Accessible.onPressAction: Notes.hide()
                        MouseArea {
                            id: grabArea
                            anchors.fill: parent
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            readonly property Fling fling: Fling {}
                            property real pressY: 0
                            property bool dragging: false
                            onPressed: mouse => {
                                pressY = mapToItem(win.contentItem, mouse.x, mouse.y).y;
                                dragging = false;
                                fling.reset();
                                fling.add(0, 0);
                            }
                            onPositionChanged: mouse => {
                                if (!pressed) return;
                                const dy = mapToItem(win.contentItem, mouse.x, mouse.y).y - pressY;
                                if (!dragging && Math.abs(dy) < 4) return;
                                dragging = true;
                                fling.add(0, dy);
                                win.pulled(-dy);
                            }
                            onReleased: {
                                const was = dragging;
                                dragging = false;
                                if (was) win.released(fling.vy());
                            }
                            onCanceled: {
                                const was = dragging;
                                dragging = false;
                                if (was) { win.dragging = false; win.pull = 0; }
                            }
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: parent.height - height - Theme.s1 - 1
                            width: 32; height: 3; radius: height / 2
                            color: grabArea.dragging || grabArea.containsMouse ? Theme.edge(4) : Theme.edge(1)
                            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                        }
                    }
                }
            }
        }
    }
}
