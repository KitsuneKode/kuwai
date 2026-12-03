import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "notes.mjs" as N
import "../island/panelSwipe.mjs" as PanelSwipe
import "../../services/links.mjs" as Links

Scope {
    id: root

    readonly property bool open: Notes.shown
    readonly property var hostScreen: Notes.screen || Screens.focused
    Spring { id: grow; tier: root.open ? Theme.surfaceKeyIn : Theme.surfaceKeyOut; epsilon: 0.001; target: root.open ? 1 : 0 }
    readonly property real g: Math.max(0, Math.min(1, grow.value))
    readonly property bool shownAtAll: root.open || grow.value > 0.003

    property string query: ""
    readonly property var shownNotes: N.filterNotes(Notes.notes, root.query)
    property int sel: 0
    property bool picking: false
    property string activePath: Notes.file
    readonly property var activeNote: Notes.notes.find(n => n.path === root.activePath) || null
    readonly property string activeTitle: root.activeNote ? root.activeNote.title : N.titleOf(root.activePath.slice(Notes.dir.length + 1), new Date())
    property string docText: ""
    property string savedText: ""
    property bool docReady: false
    property int loadSeq: 0
    property bool saveFailed: false
    readonly property bool dirty: root.docReady && root.docText !== root.savedText
    property bool previewMode: false
    property var rendered: ({ kind: "text" })
    property bool renderAgain: false
    readonly property var taskList: N.tasks(root.docText)
    readonly property int tasksDone: root.taskList.filter(t => t.done).length

    property Item editor: null
    property Item filterField: null
    property Item newField: null
    signal docReplaced()

    onOpenChanged: {
        if (open) {
            query = "";
            sel = 0;
            picking = false;
            load(Notes.owns(activePath) ? activePath : Notes.file, true);
        } else {
            flush();
        }
    }
    onShownNotesChanged: sel = Math.max(0, Math.min(sel, shownNotes.length - 1))

    function load(path, again) {
        if (!Notes.owns(path)) return;
        if (path === activePath && docReady && !again) return;
        flush();
        activePath = path;
        docReady = false;
        saveFailed = false;
        const seq = ++loadSeq;
        Notes.readNote(path, text => {
            if (seq !== root.loadSeq) return;
            root.docText = text;
            root.savedText = text;
            root.docReady = true;
            root.docReplaced();
            if (root.previewMode) root.render();
        });
    }
    function edited(text) {
        if (!docReady || text === docText) return;
        docText = text;
        saveTimer.restart();
        if (previewMode) renderTimer.restart();
    }
    Timer { id: saveTimer; interval: 350; onTriggered: root.flush() }
    function flush() {
        saveTimer.stop();
        if (!dirty || !activePath) return;
        const path = activePath, body = docText;
        Notes.writeNote(path, body, ok => {
            if (path !== root.activePath) return;
            root.saveFailed = !ok;
            if (ok) root.savedText = body;
        });
    }
    Connections {
        target: Notes
        function onTouched(path) { if (path === root.activePath && !root.dirty && root.open) root.load(path, true); }
    }

    function handoff() {
        const path = activePath;
        if (!Notes.owns(path)) return;
        saveTimer.stop();
        if (dirty || Notes.writing[path]) {
            const body = docText;
            savedText = body;
            Notes.writeNote(path, body, () => Notes.openInEditor(path));
        } else {
            Notes.openInEditor(path);
        }
        Notes.hide();
    }

    function setPreview(on) {
        previewMode = on;
        if (on) render();
        else if (editor) editor.forceActiveFocus();
    }
    Timer { id: renderTimer; interval: 350; onTriggered: root.render() }
    function render() {
        if (!docText.trim()) { rendered = { kind: "text" }; return; }
        if (renderer.running) { renderAgain = true; return; }
        renderer.payload = docText;
        renderer.stdinEnabled = true;
        renderer.running = true;
    }
    Process {
        id: renderer
        property string payload: ""
        command: [Paths.bin + "/kuwai-render"]
        onStarted: {
            write(payload);
            payload = "";
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                let d = { kind: "text" };
                try { d = JSON.parse(text); } catch (e) {}
                root.rendered = d;
            }
        }
        onExited: if (root.renderAgain) { root.renderAgain = false; root.render(); }
    }

    function flip(line) {
        const next = N.flipTask(docText, line);
        if (next === docText) return;
        docText = next;
        docReplaced();
        flush();
        if (previewMode) render();
    }
    function checklist() {
        if (!editor || previewMode || !docReady) return;
        const r = N.toggleChecklist(editor.text, editor.cursorPosition);
        editor.remove(r.start, r.end);
        editor.insert(r.start, r.line);
        editor.cursorPosition = r.cursor;
    }
    function step(d) {
        const list = shownNotes;
        if (!list.length) return;
        const at = list.findIndex(n => n.path === activePath);
        const i = Math.max(0, Math.min(list.length - 1, (at < 0 ? 0 : at) + d));
        sel = i;
        load(list[i].path);
    }
    function pickSel() {
        const n = shownNotes[sel];
        if (!n) return;
        load(n.path);
        focusEditor();
    }
    function focusEditor() {
        if (previewMode) previewMode = false;
        if (editor) editor.forceActiveFocus();
    }
    function focusFilter() { if (filterField) filterField.take(); }
    function focusNew() { if (newField) newField.take(); }
    function create(name) {
        const t = String(name || "").trim();
        if (!t) return;
        Notes.createNote(t, path => {
            if (!path) return;
            root.query = "";
            root.load(path);
            if (root.newField) root.newField.clear();
            root.focusEditor();
        });
    }

    function key(e) {
        const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        const alt = (e.modifiers & Qt.AltModifier) !== 0;
        if (e.key === Qt.Key_Escape && !ctrl && !alt) { Notes.hide(); return true; }
        if (alt && !ctrl && (e.key === Qt.Key_Up || e.key === Qt.Key_Down)) { step(e.key === Qt.Key_Up ? -1 : 1); return true; }
        if (!ctrl) return false;
        if (e.key === Qt.Key_E) handoff();
        else if (e.key === Qt.Key_R) setPreview(!previewMode);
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

    function iconOf(n) { return n.isInbox ? "tray" : n.isToday ? "sun" : "note"; }
    function subOf(n) {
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
                readonly property bool notch: inIsland && Settings.islandStyle !== "floating"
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
                    fill: Qt.rgba(0, 0, 0, 0.94)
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
                        tint: win.inIsland ? Qt.rgba(0, 0, 0, 0.9) : Theme.glassTintElevated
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
                                placeholder: "Filter notes…"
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
                                    readonly property bool divides: index === 1 && list.count > 2 && root.query === ""
                                    width: ListView.view.width
                                    height: Theme.sp(44) + (divides ? Theme.s2 + 1 : 0)
                                    Rectangle {
                                        id: plate
                                        width: parent.width
                                        height: Theme.sp(44)
                                        radius: Theme.r2
                                        color: row.active ? Qt.alpha(Theme.accent, Theme.tintChip) : row.keyed || rowArea.containsMouse ? Theme.rowHover : "transparent"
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
                                            onClicked: { root.sel = row.index; root.load(row.modelData.path); root.focusEditor(); }
                                        }
                                        Accessible.role: Accessible.ListItem
                                        Accessible.name: row.modelData.title
                                        Accessible.description: root.subOf(row.modelData)
                                        Accessible.selected: row.active
                                        Accessible.onPressAction: { root.sel = row.index; root.load(row.modelData.path); root.focusEditor(); }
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
                                width: parent.width
                                placeholder: "New note"
                                icon: "plus"
                                handle: e => e.key !== Qt.Key_Escape && root.key(e)
                                onAccepted: root.create(text)
                                onEscaped: { if (text !== "") clear(); else root.focusEditor(); }
                                Component.onCompleted: root.newField = newNote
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
                                        kind: "quiet"
                                        icon: root.previewMode ? "pencil-simple" : "eye"
                                        text: root.previewMode ? "Edit" : "Preview"
                                        size: Theme.tSub
                                        onClicked: root.setPreview(!root.previewMode)
                                    }
                                    Ui.Button {
                                        kind: "secondary"
                                        icon: "terminal-window"
                                        text: "Open in Neovim"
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
                                        text: !root.docReady ? "Opening…" : root.saveFailed ? "Couldn’t save · Ctrl+S tries again" : root.dirty || Notes.writing[root.activePath] ? "Saving…" : "Saved"
                                        size: Theme.tCaption
                                        color: root.saveFailed ? Theme.orange : Theme.textTertiary
                                    }
                                }
                            }

                            Item {
                                id: page
                                anchors { top: head.bottom; topMargin: Theme.s3; bottom: parent.bottom }
                                width: parent.width

                                Flickable {
                                    id: edFlick
                                    visible: !root.previewMode
                                    anchors.fill: parent
                                    clip: true
                                    contentWidth: width
                                    contentHeight: editor.implicitHeight + Theme.s4
                                    boundsBehavior: Flickable.StopAtBounds
                                    function ensureVisible(r) {
                                        if (contentY >= r.y) contentY = r.y;
                                        else if (contentY + height <= r.y + r.height) contentY = r.y + r.height - height;
                                    }
                                    TextEdit {
                                        id: editor
                                        width: edFlick.width - Theme.s3
                                        focus: true
                                        readOnly: !root.docReady
                                        wrapMode: TextEdit.Wrap
                                        textFormat: TextEdit.PlainText
                                        selectByMouse: true
                                        persistentSelection: true
                                        color: Theme.textPrimary
                                        selectionColor: Qt.alpha(Theme.accent, 0.45)
                                        selectedTextColor: Theme.textPrimary
                                        font.family: Theme.fontText
                                        font.pixelSize: Theme.sp(Theme.tCallout)
                                        renderType: Text.NativeRendering
                                        cursorDelegate: SpringCaret {}
                                        onTextChanged: root.edited(text)
                                        onCursorRectangleChanged: edFlick.ensureVisible(cursorRectangle)
                                        Keys.onPressed: e => { if (root.key(e)) e.accepted = true; }
                                        Component.onCompleted: {
                                            root.editor = editor;
                                            if (root.docReady) text = root.docText;
                                            Qt.callLater(() => { if (root.open) editor.forceActiveFocus(); });
                                        }
                                        Connections {
                                            target: root
                                            function onDocReplaced() {
                                                if (editor.text === root.docText) return;
                                                const at = editor.cursorPosition;
                                                editor.text = root.docText;
                                                editor.cursorPosition = Math.min(at, editor.length);
                                            }
                                        }
                                        Accessible.role: Accessible.EditableText
                                        Accessible.name: "Note: " + root.activeTitle
                                        Accessible.multiLine: true
                                        Accessible.description: "Control E opens it in Neovim, Control R previews it"
                                    }
                                    Label {
                                        visible: root.docReady && editor.text === ""
                                        width: editor.width
                                        wrapMode: Text.Wrap
                                        text: "Start typing. It saves as you go, as plain Markdown."
                                        size: Theme.tCallout
                                        color: Theme.textTertiary
                                    }
                                }
                                ScrollFade { flickable: edFlick }
                                ScrollHint { flickable: edFlick; anchors { right: parent.right; top: parent.top; bottom: parent.bottom } }

                                Flickable {
                                    id: viewFlick
                                    visible: root.previewMode
                                    anchors.fill: parent
                                    clip: true
                                    contentWidth: width
                                    contentHeight: viewCol.implicitHeight + Theme.s4
                                    boundsBehavior: Flickable.StopAtBounds
                                    Column {
                                        id: viewCol
                                        width: viewFlick.width - Theme.s3
                                        spacing: Theme.s3
                                        Column {
                                            visible: root.taskList.length > 0
                                            width: parent.width
                                            spacing: 2
                                            Label {
                                                text: "Checklist · " + root.tasksDone + " of " + root.taskList.length + " done"
                                                size: Theme.tFootnote
                                                weight: Theme.wMedium
                                                color: Theme.textSecondary
                                                tabular: true
                                            }
                                            Repeater {
                                                model: root.taskList
                                                Rectangle {
                                                    id: task
                                                    required property var modelData
                                                    width: viewCol.width
                                                    height: Math.max(Theme.sp(30), taskLabel.implicitHeight + Theme.s2)
                                                    radius: Theme.r1
                                                    color: taskArea.containsMouse ? Theme.rowHover : "transparent"
                                                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                                                    Rectangle {
                                                        id: box
                                                        x: Theme.s2
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: Theme.sp(16)
                                                        height: width
                                                        radius: 4
                                                        color: task.modelData.done ? Theme.accent : "transparent"
                                                        border.width: task.modelData.done ? 0 : 1.5
                                                        border.color: Theme.edge(4)
                                                        Behavior on color { ColorAnimation { duration: Theme.microMs } }
                                                        Icon {
                                                            anchors.centerIn: parent
                                                            visible: task.modelData.done
                                                            name: "check"
                                                            style: "bold"
                                                            size: Theme.sp(Theme.tCaption)
                                                            color: Theme.contrastInk(Theme.accent)
                                                        }
                                                    }
                                                    Label {
                                                        id: taskLabel
                                                        anchors { left: box.right; leftMargin: Theme.s2 + 2; right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                                        wrapMode: Text.Wrap
                                                        text: task.modelData.label
                                                        size: Theme.tSub
                                                        font.strikeout: task.modelData.done
                                                        color: task.modelData.done ? Theme.textTertiary : Theme.textPrimary
                                                    }
                                                    MouseArea {
                                                        id: taskArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: root.flip(task.modelData.line)
                                                    }
                                                    Accessible.role: Accessible.CheckBox
                                                    Accessible.name: task.modelData.label
                                                    Accessible.checkable: true
                                                    Accessible.checked: task.modelData.done
                                                    Accessible.onPressAction: root.flip(task.modelData.line)
                                                    Accessible.onToggleAction: root.flip(task.modelData.line)
                                                }
                                            }
                                        }
                                        Rectangle {
                                            visible: root.taskList.length > 0
                                            width: parent.width
                                            height: 1
                                            color: Theme.edge(1)
                                        }
                                        TextEdit {
                                            visible: !!root.rendered.html
                                            width: parent.width
                                            readOnly: true
                                            selectByMouse: true
                                            textFormat: TextEdit.RichText
                                            wrapMode: TextEdit.Wrap
                                            text: root.rendered.html || ""
                                            color: Theme.textPrimary
                                            selectionColor: Qt.alpha(Theme.accent, 0.45)
                                            font.family: Theme.fontText
                                            font.pixelSize: Theme.sp(Theme.tCallout)
                                            onLinkActivated: link => { if (Links.safeLink(link)) Apps.open(link); }
                                            Accessible.role: Accessible.StaticText
                                            Accessible.name: "Preview of " + root.activeTitle
                                        }
                                        Label {
                                            visible: !root.rendered.html
                                            width: parent.width
                                            wrapMode: Text.Wrap
                                            text: root.docText.trim() === "" ? "Nothing to preview yet." : root.docText
                                            size: Theme.tCallout
                                            color: root.docText.trim() === "" ? Theme.textTertiary : Theme.textPrimary
                                        }
                                    }
                                }
                                ScrollFade { flickable: viewFlick }
                                ScrollHint { flickable: viewFlick; anchors { right: parent.right; top: parent.top; bottom: parent.bottom } }
                            }
                        }

                        KeyHints {
                            id: hints
                            x: body.pad
                            width: body.width - body.pad * 2
                            y: body.height - body.footH + Theme.s1
                            hints: [["Ctrl E", "Neovim"], ["Ctrl R", root.previewMode ? "Edit" : "Preview"], ["Ctrl L", "Checklist"], ["Ctrl N", "New"], ["Esc", "Close"]]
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
