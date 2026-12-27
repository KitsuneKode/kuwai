// Quick Look (Space): the selected card grows into the whole island, the
// way Aceternity's expandable card grows out of its list (shared element:
// one rectangle morphing from the card's face to the view) over a backdrop
// that steps the shelf back. Space or Esc folds it back into its card;
// ←→ keep browsing inside it.
//
// What it shows: an image at full resolution, sized to its own aspect; text
// as what it is (bin/kuwai-render: Markdown rendered with highlighted code
// blocks, code highlighted, a Mermaid diagram drawn), ⌃R for the raw text;
// a colour with its hex, rgb and hsl. ⌃E edits the text in place, ⌃↵ pastes
// the edit, Esc drops it.
import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "ocrText.mjs" as OcrText
import "../../services/readline.mjs" as Readline

Item {
    id: ql

    property var panel
    property var entry: null
    // Both come from the panel's one mode (quicklook, edit); Quick Look asks
    // the panel to change it and never sets them itself.
    readonly property bool open: !!panel && panel.qlOpen
    readonly property bool editing: !!panel && panel.mode === "edit"
    property bool raw: false
    property rect from: Qt.rect(width / 2, height / 2, 32, 32)
    property string full: ""
    property var rendered: ({ kind: "text" })

    property bool ocrOpen: false
    property bool detecting: false
    property string detectedText: ""
    property int ocrRequest: 0
    property bool joinLines: false
    property bool finding: false
    property string findQuery: ""
    property int findAt: -1
    property string findText: ""
    onFindTextChanged: if (findField.text !== findText) findField.text = findText
    readonly property string shownText: joinLines ? OcrText.joinLines(detectedText) : detectedText
    readonly property var findHits: finding ? OcrText.findMatches(shownText, findQuery) : []
    readonly property string liveTextPath: OcrText.liveTextPath(entry)
    readonly property bool canEdit: !!entry && !editing && !masked && !isImage && !isColor && !["file", "files"].includes(entry.kind)

    function resetText() {
        ++ocrRequest;
        ocrOpen = false;
        detecting = false;
        detectedText = "";
        joinLines = false;
        finding = false;
        findText = "";
        findQuery = "";
        findAt = -1;
        ocrView.contentY = 0;
    }
    function toggleJoin() {
        if (!ocrOpen || !detectedText) return;
        joinLines = !joinLines;
        findAt = -1;
        if (finding) stepFind(1);
    }
    function openFind() {
        if (!ocrOpen || !detectedText) return;
        finding = true;
        findField.text = findQuery;
        findField.take(true);
    }
    function closeFind() {
        if (!finding) return;
        finding = false;
        findText = "";
        findQuery = "";
        findAt = -1;
        ocrText.deselect();
        ql.forceActiveFocus();
    }
    function stepFind(dir) {
        const hits = findHits;
        findAt = OcrText.stepMatch(findAt, hits.length, dir);
        if (findAt < 0) { ocrText.deselect(); return; }
        const hit = hits[findAt];
        ocrText.select(hit.start, hit.end);
        const r = ocrText.positionToRectangle(hit.start);
        if (r.y < ocrView.contentY || r.y + r.height > ocrView.contentY + ocrView.height)
            ocrView.contentY = Math.max(0, Math.min(ocrView.contentHeight - ocrView.height, r.y - ocrView.height / 3));
    }
    function closeText() {
        resetText();
        panel.focusSearch();
    }
    function detectText() {
        if (!entry || entry.kind !== "image" || detecting || detectedText) return;
        const request = ++ocrRequest;
        ocrOpen = true;
        if (liveTextPath) Clipboard.probeLiveText();
        detectedText = entry.shot && entry.ocr ? entry.ocr : "";
        if (detectedText.trim()) return;
        detectedText = "";
        detecting = true;
        Clipboard.ocr(entry, text => {
            if (request !== ql.ocrRequest) return;
            ql.detectedText = text;
            ql.detecting = false;
        });
    }
    function selectText() {
        const view = ocrOpen ? ocrText : richView.visible ? richText : rawView.visible && !masked ? editor : null;
        if (view) { view.forceActiveFocus(); view.selectAll(); }
    }
    function copyText(all) {
        if (!open || masked || (all && !ocrOpen)) return;
        const selected = ocrOpen ? (all ? shownText : ocrText.selectedText)
                       : richView.visible ? richText.selectedText : rawView.visible ? editor.selectedText : "";
        if (!selected) return;
        Clipboard.run(["copy-text", "-"], selected);
        panel.say(all ? "Copied all text" : "Copied selection");
    }

    anchors.fill: parent
    Keys.forwardTo: ql.open && !ql.editing ? [ql.panel.searchKeys] : []
    visible: t.value > 0.002 || open
    z: 25

    Spring { id: t; tier: Theme.surfaceIn; epsilon: 0.001 }
    readonly property real progress: t.value
    onVisibleChanged: if (!visible && !open) {
        entry = null;
        full = "";
        raw = false;
        rendered = { kind: "text" };
    }
    onOpenChanged: {
        if (!open) resetText();
        else if (!editing) ql.forceActiveFocus();
        t.target = open ? 1 : 0;
        if (Theme.reduceMotion) t.settle();
    }
    onEditingChanged: if (editing) { editor.forceActiveFocus(); editor.cursorPosition = editor.length; }
    function lerp(a, b, k) { return a + (b - a) * k; }
    function scroll(by) {
        const f = ocrOpen ? ocrView : richView.visible ? richView : rawView.visible ? rawView : null;
        if (!f) return;
        const top = f.originY || 0, bottom = top + Math.max(0, f.contentHeight - f.height);
        const dy = Math.abs(by) < 1 ? by * f.height : by;
        f.contentY = Math.max(top, Math.min(bottom, dy === Infinity ? bottom : dy === -Infinity ? top : f.contentY + dy));
    }

    readonly property bool isImage: entry && entry.kind === "image"
    readonly property bool isColor: entry && entry.kind === "color"
    readonly property bool masked: entry && entry.secret && !panel.revealed
    readonly property bool rich: !raw && !editing && !masked && !isImage && !isColor && ["markdown", "code", "mermaid"].includes(rendered.kind)
    readonly property var dims: {
        const m = entry && entry.dims ? entry.dims.match(/(\d+)x(\d+)/) : null;
        return m ? { w: +m[1], h: +m[2] } : { w: 4, h: 3 };
    }
    // The view: an image keeps its aspect; everything else gets the room.
    readonly property real pad: Theme.s5
    readonly property rect to: {
        const W = width - pad * 2, H = height - pad * 2 - bar.height;
        if (!isImage || ocrOpen || !entry || !entry.dims) return Qt.rect(pad, pad, W, H);
        const s = Math.min(W / dims.w, H / dims.h, 1.5);
        const w = Math.round(dims.w * s), h = Math.round(dims.h * s);
        return Qt.rect(Math.round((width - w) / 2), Math.round(pad + (H - h) / 2), w, h);
    }

    onEntryChanged: {
        if (open && ocrOpen) panel.focusSearch();
        resetText();
        full = "";
        raw = false;
        if (editing) panel.setMode("quicklook");    // an edit belongs to the copy it started on
        rendered = { kind: "text" };
        // Read the entry's own kind here: `isImage` is a binding on `entry` and may not have re-run yet when this
        // handler does (an image then went through the text renderer, its PNG bytes shown as "code").
        if (!entry || ["image", "file", "files", "color"].includes(entry.kind)) return;
        const r = Clipboard.ref(entry);
        Clipboard.fetchText(entry);
        if (!entry.secret) Clipboard.render(entry, d => { if (ql.entry && Clipboard.ref(ql.entry) === r) ql.rendered = d; });
    }
    Connections {
        target: Clipboard
        function onTextReady(ref, text) { if (ql.entry && ref === Clipboard.ref(ql.entry)) ql.full = text; }
    }

    // Backdrop: the shelf steps back.
    Rectangle {
        anchors.fill: parent
        radius: Theme.rIsland
        color: Theme.sheet(Qt.rgba(0.05, 0.05, 0.07, 0.78 * Math.min(1, t.value)), 0.9)
        MouseArea { anchors.fill: parent; enabled: ql.open; onClicked: ql.panel.setMode("browse") }
        Accessible.role: Accessible.Button
        Accessible.name: "Close Quick Look"
        Accessible.description: "Escape"
        Accessible.onPressAction: if (ql.open) ql.panel.setMode("browse")
    }

    ClippingRectangle {
        id: frame
        x: ql.lerp(ql.from.x, ql.to.x, t.value)
        y: ql.lerp(ql.from.y, ql.to.y, t.value)
        width: Math.max(1, ql.lerp(ql.from.width, ql.to.width, t.value))
        height: Math.max(1, ql.lerp(ql.from.height, ql.to.height, t.value))
        radius: ql.lerp(Theme.r2, Theme.r3, Math.min(1, t.value))
        color: ql.isColor && ql.entry ? ql.panel.colorOf(ql.entry.preview)
             : ql.isImage ? Theme.well(0.3) : Theme.sheet(Qt.rgba(0.13, 0.13, 0.16, 0.97))
        border.width: ql.editing ? Theme.focusRingW : 1
        border.color: ql.editing ? Theme.focusRing : Theme.ink(0.10 * Math.min(1, t.value))

        Image {
            visible: ql.visible && ql.isImage
            anchors.fill: parent
            anchors.rightMargin: ql.ocrOpen ? pane.width : 0
            source: !ql.visible || !ql.isImage || !ql.entry ? ""
                  : ql.entry.shot ? "file://" + ql.entry.path.split("/").map(encodeURIComponent).join("/") : Clipboard.thumb(ql.entry)
            // Decoded at the pixels it lands on, not stretched from a thumbnail.
            sourceSize: Qt.size(Math.round(ql.to.width * 2), Math.round(ql.to.height * 2))
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            smooth: true
            mipmap: true
            retainWhileLoading: true
        }

        Rectangle {
            id: pane
            visible: ql.ocrOpen
            anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
            width: Math.min(parent.width * 0.65, Math.max(Theme.sp(300), parent.width * 0.38))
            color: Theme.glassTintElevated
            MouseArea { anchors.fill: parent; onClicked: {} }
            Label {
                id: heading
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s4 }
                text: "Detected text"
                size: Theme.tHeadline
                weight: Theme.wSemibold
                wrapMode: Text.Wrap
            }
            Item {
                id: findBar
                visible: ql.finding
                anchors { left: parent.left; right: parent.right; top: heading.bottom; leftMargin: Theme.s4; rightMargin: Theme.s4; topMargin: visible ? Theme.s2 : 0 }
                height: visible ? Theme.sp(36) : 0
                Ui.SearchField {
                    id: findField
                    anchors { left: parent.left; right: findCount.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    height: parent.height
                    placeholder: "Find in text"
                    name: "Find in detected text"
                    description: "Enter goes to the next match, Shift+Enter the previous, Escape closes"
                    tabbable: ql.finding
                    onTextChanged: {
                        if (ql.findText !== text) ql.findText = text;
                        if (ql.finding) { ql.findQuery = text; ql.findAt = -1; ql.stepFind(1); }
                    }
                    onKeyPressed: event => {
                        if (event.key === Qt.Key_Escape) { ql.closeFind(); event.accepted = true; }
                        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            ql.stepFind((event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                            event.accepted = true;
                        }
                        else if (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) { findField.selectAll(); event.accepted = true; }
                    }
                }
                Label {
                    id: findCount
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: OcrText.matchLabel(ql.findAt, ql.findHits.length, ql.findQuery)
                    size: Theme.tFootnote
                    color: Theme.textSecondary
                    tabular: true
                }
            }
            Flickable {
                id: ocrView
                anchors { top: findBar.bottom; bottom: actions.top; left: parent.left; right: parent.right; margins: Theme.s4 }
                clip: true
                contentHeight: ocrText.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    id: ocrText
                    width: ocrView.width
                    readOnly: true
                    selectByMouse: true
                    persistentSelection: true
                    textFormat: Text.PlainText
                    wrapMode: TextEdit.Wrap
                    text: ql.shownText
                    color: Theme.textPrimary
                    selectionColor: editor.selectionColor
                    font.family: Theme.fontText
                    font.pixelSize: Theme.sp(Theme.tCallout)
                    Accessible.role: Accessible.EditableText
                    Accessible.name: "Detected text"
                    Accessible.readOnly: true
                    Accessible.multiLine: true
                    Keys.forwardTo: ql.open ? [ql.panel.searchKeys] : []
                }
                Label {
                    visible: !ql.detectedText
                    width: ocrView.width
                    wrapMode: Text.Wrap
                    text: ql.detecting ? "Detecting text…" : "No text found in the image"
                    color: Theme.textSecondary
                }
            }
            ScrollFade { flickable: ocrView }
            ScrollHint { flickable: ocrView; inside: true }
            Flow {
                id: actions
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.s3 }
                spacing: Theme.s2
                Ui.Button {
                    text: "Copy selection"
                    size: Theme.tSub
                    enabled: ocrText.selectedText !== ""
                    onClicked: ql.copyText(false)
                }
                Ui.Button {
                    text: "Copy all"
                    size: Theme.tSub
                    enabled: ql.detectedText !== ""
                    onClicked: ql.copyText(true)
                }
                Ui.Button {
                    text: ql.joinLines ? "Keep lines" : "Join lines"
                    label: ql.joinLines ? "Keep the line breaks (J)" : "Join wrapped lines (J)"
                    size: Theme.tSub
                    kind: "quiet"
                    enabled: ql.detectedText !== ""
                    onClicked: ql.toggleJoin()
                }
                Ui.Button {
                    text: "Find"
                    label: "Find in text (Ctrl+F)"
                    icon: "magnifying-glass"
                    size: Theme.tSub
                    kind: "quiet"
                    enabled: ql.detectedText !== ""
                    onClicked: ql.finding ? ql.closeFind() : ql.openFind()
                }
                Ui.Button {
                    visible: ql.liveTextPath !== "" && Clipboard.liveTextBin !== ""
                    text: "Live Text"
                    label: "Select text on the picture in Reaper"
                    icon: "cursor-text"
                    size: Theme.tSub
                    kind: "quiet"
                    onClicked: Clipboard.liveText(ql.liveTextPath)
                }
                Ui.Button {
                    text: "Close text"
                    size: Theme.tSub
                    kind: "quiet"
                    onClicked: ql.closeText()
                }
            }
        }

        // Files: the first one's page or picture, big (PDFs re-rendered at the size they're shown).
        Image {
            readonly property var files: ql.entry && (ql.entry.kind === "files" || ql.entry.kind === "path") ? (Clipboard.fileInfo[Clipboard.ref(ql.entry)] || []) : []
            readonly property var first: files.length ? files[0] : null
            visible: !!(first && first.preview)
            anchors.fill: parent
            anchors.margins: 10
            source: ql.visible && visible ? "file://" + first.preview : ""
            sourceSize: Qt.size(Math.round(ql.to.width * 2), Math.round(ql.to.height * 2))
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            smooth: true
            mipmap: true
        }

        // Colour: its values, large, in whichever ink reads on it.
        Column {
            visible: ql.isColor
            anchors.centerIn: parent
            spacing: 6
            opacity: Math.max(0, Math.min(1, (t.value - 0.5) / 0.4))
            readonly property color c: ql.isColor && ql.entry ? ql.panel.colorOf(ql.entry.preview) : "black"
            readonly property color ink: (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) > 0.6 ? Theme.inkOnLight : Theme.white
            Repeater {
                model: ql.isColor ? ql.panel.colorValues(parent.c) : []
                Label {
                    required property string modelData
                    required property int index
                    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
                    text: modelData
                    size: index === 0 ? Theme.tTitle1 : Theme.tCallout
                    weight: index === 0 ? Theme.wBold : Theme.wMedium
                    font.family: Theme.fontMono
                    color: parent ? parent.ink : Theme.white
                }
            }
        }

        // Rendered: Markdown, highlighted code; or a diagram.
        Flickable {
            id: richView
            visible: ql.rich && !(ql.rendered.kind === "mermaid" && ql.rendered.image)
            anchors.fill: parent
            anchors.margins: 22
            clip: true
            contentHeight: richText.implicitHeight
            opacity: Math.max(0, Math.min(1, (t.value - 0.5) / 0.4))
            TextEdit {
                id: richText
                width: parent.width
                readOnly: true
                selectByMouse: true
                Keys.forwardTo: ql.open ? [ql.panel.searchKeys] : []
                textFormat: TextEdit.RichText
                wrapMode: TextEdit.Wrap
                text: ql.rich ? Theme.markup(ql.rendered.html || "") : ""
                color: Theme.textPrimary
                selectionColor: Qt.alpha(Theme.accent, 0.45)
                font.family: Theme.fontText
                font.pixelSize: Theme.sp(Theme.tCallout)
                onLinkActivated: link => { if (/^(https?:\/\/|mailto:)/i.test(link)) Apps.open(link); }   // the web and mail only: a copied text can carry any scheme
            }
        }
        Rectangle {
            visible: diagram.visible
            anchors { fill: diagram; margins: -Theme.s2 }
            radius: Theme.r2
            color: Theme.pictureWell
        }
        Image {
            id: diagram
            visible: ql.visible && ql.rich && ql.rendered.kind === "mermaid" && !!ql.rendered.image
            anchors.fill: parent
            anchors.margins: 22
            source: visible ? "file://" + ql.rendered.image : ""
            sourceSize: Qt.size(Math.round(ql.to.width * 2), Math.round(ql.to.height * 2))
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            smooth: true
            mipmap: true
        }

        // Raw text, readable, or being edited.
        ScrollFade { flickable: richView }
        Flickable {
            id: rawView
            visible: !ql.isImage && !ql.isColor && !ql.rich && !(ql.entry && ql.entry.kind === "files")
            anchors.fill: parent
            anchors.margins: 22
            clip: true
            contentHeight: editor.implicitHeight
            opacity: Math.max(0, Math.min(1, (t.value - 0.5) / 0.4))
            TextEdit {
                id: editor
                width: parent.width
                textFormat: Text.PlainText
                readOnly: !ql.editing
                selectByMouse: true
                wrapMode: TextEdit.Wrap
                text: ql.masked ? "•".repeat(32) : (ql.full || (ql.entry && ql.entry.preview) || "")
                color: ql.masked ? Theme.textTertiary : Theme.textPrimary
                selectionColor: Qt.alpha(Theme.accent, 0.45)
                font.family: ql.entry && (ql.entry.kind === "code" || ql.rendered.kind === "code") ? Theme.fontMono : Theme.fontText
                font.pixelSize: Theme.sp(ql.entry && (ql.entry.kind === "code" || ql.rendered.kind === "code") ? Theme.tBody : Theme.tHeadline)
                renderType: Text.NativeRendering
                cursorDelegate: SpringCaret {}
                // The text itself never goes in the name (it may be a secret); the field reads it.
                Accessible.role: Accessible.EditableText
                Accessible.name: ql.editing ? "Editing the copied text" : "Copied text"
                Accessible.description: ql.masked ? "Hidden: it looks like a secret" : ql.editing ? "Control S keeps it, Escape goes back" : "Control E edits it in place"
                Accessible.readOnly: !ql.editing
                Accessible.multiLine: true
                Accessible.onPressAction: if (!ql.editing && !ql.masked) ql.panel.run("edit")
                Keys.forwardTo: ql.open ? [ql.panel.searchKeys] : []
                Keys.onPressed: event => {
                    if (!ql.editing || editor.inputMethodComposing) return;
                    if (event.key === Qt.Key_Escape) { ql.panel.setMode("quicklook"); event.accepted = true; }   // one level: back to Quick Look
                    // Keep the edit without leaving: it lands as the newest copy
                    // (the original stays in history), the panel stays open.
                    else if (event.key === Qt.Key_S && (event.modifiers & Qt.ControlModifier)) {
                        ql.panel.keepEdited(editor.text);
                        event.accepted = true;
                    }
                    else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) {
                        Clipboard.pasteText(editor.text);
                        event.accepted = true;
                    }
                    else Readline.handleKey(editor, event, { multiline: true });
                }
            }
        }
        ScrollFade { flickable: rawView }
    }

    Row {
        id: bar
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.s2 }
        height: Theme.sp(36)
        spacing: Theme.s2
        opacity: Math.max(0, Math.min(1, (t.value - 0.6) / 0.4))
        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, ql.width - ql.pad * 2 - (editAction.visible ? editAction.width + bar.spacing : 0)))
            elide: Text.ElideRight
            text: !ql.entry ? "" : ql.panel.status || (ql.editing ? "Ctrl+S keep  ·  Ctrl+↵ paste  ·  Esc cancel"
                : [({ markdown: "Markdown", code: "Code", mermaid: "Diagram" })[ql.rendered.kind] || "",
                   ql.rendered.kind === "code" ? ql.rendered.lang : "",
                   ql.panel.detailOf(ql.entry, ql.full),
                   ql.rendered.kind !== "text" ? (ql.raw ? "Ctrl+R rendered" : "Ctrl+R raw") : ""].filter(x => x).join("  ·  "))
            size: Theme.tFootnote
            color: ql.panel.status ? Theme.textPrimary : Theme.textSecondary
        }
        Ui.Button {
            id: editAction
            visible: ql.canEdit
            anchors.verticalCenter: parent.verticalCenter
            kind: "quiet"
            size: Theme.tSub
            text: "Edit"
            icon: "pencil-simple"
            onClicked: ql.panel.run("edit")
        }
    }
}
