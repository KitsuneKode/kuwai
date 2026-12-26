// One card on the island's shelf: the entry shown as what it is. An image
// full-bleed, a colour as a swatch with its hex, code highlighted in SF
// Mono, a link as its domain and path, text as its first lines, a secret
// masked. Under it: what it is and when it was copied. A section header
// (Pinned, Today…) is a slim vertical label between cards.
//
// Chosen: an accent ring and a subtle tint, drawn at once (keys step it,
// nothing glides or grows). Hovered: pin / open / delete on the card's
// corner. Alt held: the ⌥n that pastes it.
import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import "../../services/sizes.mjs" as Sizes

Item {
    id: card

    required property var modelData
    required property int index
    property var panel
    readonly property var r: modelData
    readonly property bool header: !!r.header
    readonly property var e: r.e || null
    readonly property bool selected: !header && panel.curKey === r.key
    readonly property bool marked: !header && !!panel.marked[r.key]
    readonly property bool pinned: e ? Clipboard.isPinned(e) : false
    readonly property bool masked: e ? e.secret && !(selected && panel.revealed) : false
    readonly property int rank: header ? -1 : panel.entries.indexOf(r)
    readonly property alias markItem: face
    // Files: what was copied, checked now (exists? moved?).
    readonly property bool isFiles: e ? (e.kind === "files" || e.kind === "path") : false
    readonly property var fileList: isFiles ? (Clipboard.fileInfo[Clipboard.ref(e)] || null) : null
    readonly property var file0: fileList && fileList.length ? fileList[0] : null
    readonly property int missing: fileList ? fileList.filter(f => !f.exists).length : 0
    function bytes(n) { return Sizes.bytes(n); }
    function baseName(s) {
        const last = String(s).trim().split("\n")[0].replace(/^file:\/\//, "").replace(/\/+$/, "").split("/").pop();
        try { return decodeURIComponent(last); } catch (err) { return last; }
    }

    width: header ? Theme.sp(30) : panel.cardW
    height: ListView.view ? ListView.view.height : 220

    onSelectedChanged: if (selected) panel.selRow = card
    Component.onCompleted: {
        if (selected) panel.selRow = card;
        if (isFiles) Clipboard.files(e);
    }
    Component.onDestruction: if (panel.selRow === card) panel.selRow = null

    // ── Section label, standing up between cards ──────────────────────────
    Label {
        visible: card.header
        anchors.centerIn: parent
        rotation: -90
        text: (card.r.header || "").toUpperCase()
        size: Theme.tFootnote
        weight: Theme.wSemibold
        extraTracking: 1.2
        color: Theme.textTertiary
    }

    // ── The card ─────────────────────────────────────────────────────────
    Item {
        id: body
        visible: !card.header
        readonly property bool chosen: card.selected
        anchors.fill: parent
        anchors.topMargin: 4
        anchors.bottomMargin: 4
        scale: tap.pressed ? Theme.pressScaleRow : 1
        Behavior on scale { NumberAnimation { duration: tap.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

        Rectangle {
            id: plate
            anchors.fill: parent
            radius: Theme.r3
            color: card.selected ? Theme.tint(Theme.accent, 0.08) : hover.hovered ? Theme.wash(2) : Theme.cardTop
            border.width: card.selected ? 2 : card.marked ? 1.5 : 1
            border.color: card.selected ? Qt.alpha(Theme.accent, 0.90) : card.marked ? Qt.alpha(Theme.accent, 0.60) : Theme.edge(1)
        }
        HoverHandler { id: hover }
        // Screen readers: one entry of the list; pressing it pastes, as a double click does.
        Accessible.role: Accessible.ListItem
        Accessible.name: !card.e ? ""
            : card.masked ? "Hidden secret"
            : card.e.kind === "image" ? "Image" + (card.e.dims ? " " + card.e.dims.replace("x", " by ") : "")
            : card.isFiles && card.file0 ? card.file0.name + (card.fileList.length > 1 ? " and " + (card.fileList.length - 1) + " more" : "")
            : card.e.preview.replace(/\s+/g, " ").slice(0, 120)
        Accessible.description: (card.e ? card.panel.metaOf(card.e) : "") + (card.pinned ? ", pinned" : "") + (card.marked ? ", marked" : "")
        Accessible.selected: card.selected
        Accessible.onPressAction: { card.panel.select(card.r.key); card.panel.run("paste"); }
        TapHandler {
            id: tap
            acceptedModifiers: Qt.NoModifier
            onTapped: { card.panel.clearMarks(); card.panel.select(card.r.key); }
            onDoubleTapped: { card.panel.select(card.r.key); card.panel.run("paste"); }
        }
        TapHandler {
            acceptedModifiers: Qt.ControlModifier
            onTapped: { card.panel.mark(card.r.key); card.panel.select(card.r.key); }
        }
        TapHandler {
            acceptedModifiers: Qt.ShiftModifier
            onTapped: { card.panel.mark(card.panel.curKey, true); card.panel.markRange(card.r.key); card.panel.focusSearch(); }
        }
        // Marked: a check in the theme's colour, top left.
        Rectangle {
            z: 5
            visible: card.marked
            x: 12; y: 12
            width: Theme.sp(20); height: width; radius: width / 2
            color: Theme.accentFill
            border.width: 2; border.color: Theme.cutoutSoft
            Icon { anchors.centerIn: parent; name: "check"; style: "bold"; size: Theme.sp(Theme.tFootnote); color: Theme.contrastInk(Theme.accentFill) }
        }

        // Face: the entry itself (4 px inset inside r3 = concentric r2).
        ClippingRectangle {
            id: face
            x: 4; y: 4
            width: parent.width - 8
            height: parent.height - Theme.sp(38)
            radius: Theme.r2
            color: card.e && card.e.kind === "color" ? card.panel.colorOf(card.e.preview)
                 : card.e && card.e.kind === "image" ? Theme.well(0.25)
                 : card.e && card.e.secret ? Theme.tint(Theme.orange, 0.10)
                 : Theme.well(0.18)

            Image {
                id: img
                visible: !!(card.e && (card.e.kind === "image" || card.e.shot))
                anchors.fill: parent
                source: visible ? (card.e.shot ? "file://" + (card.e.thumb || card.e.path) : card.e.kind === "image" ? Clipboard.thumb(card.e) : "") : ""
                sourceSize: Qt.size(Math.round(face.width * 2), Math.round(face.height * 2))
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
                mipmap: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.quickMs } }
            }
            Rectangle {
                visible: !!(card.e && card.e.shot && card.e.hasSecret)
                anchors { left: parent.left; bottom: parent.bottom; margins: Theme.s2 }
                height: Theme.sp(20); radius: height / 2
                width: shotSecLbl.implicitWidth + Theme.s3
                color: Qt.alpha(Theme.lively(Theme.orange), 0.92)
                Label {
                    id: shotSecLbl
                    anchors.centerIn: parent
                    text: "Secret"
                    size: Theme.tFootnote
                    weight: Theme.wSemibold
                    color: Theme.inkOnLight
                }
            }
            Skeleton { anchors.fill: parent; radius: Theme.r2; visible: card.e && card.e.kind === "image" && img.status !== Image.Ready }
            ImageEdge { radius: Theme.r2; visible: card.e && (card.e.kind === "image" || (card.isFiles && !!(card.file0 && card.file0.preview))) }

            // Files: a PDF's first page or the image itself; else its kind.
            Image {
                visible: card.isFiles && !!(card.file0 && card.file0.preview)
                anchors.fill: parent
                source: visible ? "file://" + card.file0.preview : ""
                sourceSize: Qt.size(Math.round(face.width * 2), Math.round(face.height * 2))
                fillMode: Image.PreserveAspectCrop
                verticalAlignment: Image.AlignTop
                asynchronous: true
                cache: false
                smooth: true
                mipmap: true
                opacity: card.missing && card.missing === (card.fileList || []).length ? 0.35 : 1
            }
            Column {
                visible: card.isFiles && !(card.file0 && card.file0.preview)
                anchors.centerIn: parent
                spacing: 6
                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: card.file0 && card.file0.dir ? "folder" : "file"
                    style: "duotone"
                    size: Theme.sp(Theme.glyphXL)
                    color: card.file0 && card.file0.dir ? Theme.cyan : Theme.textSecondary
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: card.file0 ? (card.file0.name.split(".").length > 1 && !card.file0.dir ? card.file0.name.split(".").pop().toUpperCase() : card.file0.dir ? "Folder" : "File") : ""
                    size: Theme.tFootnote
                    weight: Theme.wSemibold
                    color: Theme.textTertiary
                }
            }
            // How many, and whether they're all still there.
            Rectangle {
                visible: card.isFiles && card.fileList !== null && (card.fileList.length > 1 || card.missing > 0)
                anchors { left: parent.left; bottom: parent.bottom; margins: 8 }
                height: Theme.sp(20); radius: height / 2
                width: fcount.implicitWidth + 14
                color: card.missing ? Qt.alpha(Theme.red, 0.9) : Theme.pictureTag
                Label {
                    id: fcount
                    anchors.centerIn: parent
                    text: !card.fileList ? "" : card.missing ? (card.missing === card.fileList?.length ? "Missing" : card.missing + " missing") : card.fileList.length + " files"
                    size: Theme.tFootnote
                    weight: Theme.wSemibold
                    color: Theme.white
                }
            }

            // Colour: its value on the swatch, in whichever ink reads on it.
            Label {
                visible: card.e && card.e.kind === "color"
                anchors { left: parent.left; bottom: parent.bottom; margins: 10 }
                readonly property color c: card.e && card.e.kind === "color" ? card.panel.colorOf(card.e.preview) : "black"
                text: card.e ? card.e.preview.trim() : ""
                size: Theme.tBody
                weight: Theme.wSemibold
                font.family: Theme.fontMono
                color: (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) > 0.6 ? Theme.inkOnLight : Theme.white
            }

            // Link: domain big, path small.
            Column {
                visible: card.e && card.e.kind === "link" && !card.masked
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                spacing: 4
                readonly property var u: card.e && card.e.kind === "link" ? card.e.preview.trim().replace(/^\w+:\/\//, "") : ""
                Icon { name: "link"; size: Theme.sp(Theme.glyphL); color: Theme.accent }
                Label { width: parent.width; elide: Text.ElideRight; text: parent.u ? parent.u.split("/")[0] : ""; size: Theme.tCallout; weight: Theme.wSemibold }
                Label { width: parent.width; elide: Text.ElideMiddle; text: parent.u ? "/" + parent.u.split("/").slice(1).join("/") : ""; size: Theme.tFootnote; color: Theme.textTertiary; visible: text.length > 1 }
            }

            // Code: highlighted (rendered once, cached); text: its first lines.
            TextEdit {
                id: snippet
                visible: card.e && !card.masked && ["code", "text", "email"].includes(card.e.kind)
                anchors { fill: parent; margins: 10; rightMargin: 10 + (card.pinned ? Theme.sp(Theme.glyphS) + Theme.s1 : 0) }
                readOnly: true
                activeFocusOnPress: false
                selectByMouse: false
                clip: true
                wrapMode: TextEdit.Wrap
                textFormat: card.rendered ? TextEdit.RichText : TextEdit.PlainText
                text: card.rendered ? card.rendered : (card.e ? card.e.preview.slice(0, 400) : "")
                color: Theme.textPrimary
                font.family: card.e && card.e.kind === "code" ? Theme.fontMono : Theme.fontText
                font.pixelSize: Theme.sp(Theme.tFootnote)
                renderType: Text.NativeRendering
            }
            Column {
                visible: card.masked
                anchors.centerIn: parent
                spacing: 6
                Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "key"; style: "duotone"; size: Theme.sp(Theme.glyphXL); color: Theme.orange }
                Label { anchors.horizontalCenter: parent.horizontalCenter; text: "Looks like a secret"; size: Theme.tFootnote; color: Theme.orange }
            }
            Icon {
                visible: card.e && card.e.kind === "file"
                anchors.centerIn: parent
                name: "file"
                style: "duotone"
                size: Theme.sp(Theme.glyphXL)
                color: Theme.textTertiary
            }

            // Quick actions on hover, Alt numbers while ⌥ is held.
            Row {
                visible: hover.hovered && !card.panel.altHeld
                anchors { right: parent.right; top: parent.top; margins: 4 }
                spacing: 3
                Repeater {
                    readonly property var detect: ({ a: "ocr", g: "text-aa", t: "Detect text (OCR)", k: ["Ctrl", "O"] })
                    model: card.e && card.e.shot ? [
                        detect,
                        { a: "open", g: "arrow-square-out", t: "Open file", k: ["Ctrl", "↵"] }
                    ] : card.e && card.e.dictation ? [
                        { a: "delete", g: "trash", t: "Delete", k: ["Shift", "Del"] }
                    ] : (card.e && card.e.kind === "image" ? [detect] : []).concat([
                        { a: "pin", g: "push-pin", t: card.pinned ? "Unpin" : "Pin", k: ["Ctrl", "P"] },
                        { a: "open", g: "arrow-square-out", t: "Open with its app", k: ["Ctrl", "↵"] },
                        { a: "delete", g: "trash", t: "Delete", k: ["Shift", "Del"] }
                    ])
                    Rectangle {
                        id: q
                        required property var modelData
                        width: Theme.sp(26); height: width; radius: Theme.r1
                        color: qa.containsMouse ? (q.modelData.a === "delete" ? Qt.alpha(Theme.red, 0.9) : Theme.sheet(Qt.rgba(0.25, 0.25, 0.28, 0.98), 0.88)) : Theme.sheet(Qt.rgba(0.12, 0.12, 0.14, 0.92))
                        scale: qa.pressed ? Theme.pressScaleHold : 1
                        Behavior on scale { NumberAnimation { duration: qa.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        Icon {
                            anchors.centerIn: parent
                            name: q.modelData.g
                            style: q.modelData.a === "pin" && card.pinned ? "fill" : "auto"
                            size: Theme.sp(Theme.glyphS)
                            color: q.modelData.a === "pin" && card.pinned ? Theme.yellow : Theme.textPrimary
                        }
                        MouseArea {
                            id: qa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: card.panel.tip(q, containsMouse, q.modelData.t, q.modelData.k)
                            onClicked: { card.panel.tip(q, false); card.panel.select(card.r.key); card.panel.run(q.modelData.a); }
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: q.modelData.t
                        Accessible.onPressAction: { card.panel.select(card.r.key); card.panel.run(q.modelData.a); }
                    }
                }
            }
            KeyCap {
                visible: card.panel.altHeld && card.rank >= 0 && card.rank < 9
                anchors { right: parent.right; top: parent.top; margins: 8 }
                text: "Alt+" + (card.rank + 1)
            }
            Icon {
                visible: card.pinned && !hover.hovered
                anchors { right: parent.right; top: parent.top; margins: 8 }
                name: "push-pin"
                style: "fill"
                size: Theme.sp(Theme.glyphS)
                color: Theme.yellow
            }
        }

        // One line under the face: what it is and when; a file's name; while you search, why it matched.
        Label {
            readonly property bool hit: !!(card.r.m && card.r.m.pos && card.r.m.pos.length) && !card.masked && !card.isFiles
            anchors { left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10; top: face.bottom; bottom: parent.bottom }
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            textFormat: (card.isFiles && card.file0) || hit ? Text.StyledText : Text.PlainText
            text: !card.e ? ""
                : card.isFiles && card.file0 ? (card.missing === card.fileList?.length ? "Moved or deleted" : Clipboard.marked(card.file0.name, [], Theme.yellow))
                : card.isFiles ? card.baseName(card.e.preview)
                : hit ? Clipboard.marked(card.e.preview.replace(/\s+/g, " ").slice(0, 120), card.r.m.pos, Theme.yellow)
                : card.e.shot ? card.e.title
                : card.e.kind === "image" ? [card.e.ext.toUpperCase(), card.e.dims.replace("x", " × "), card.panel.ago(Clipboard.times[card.e.id])].filter(x => x).join("  ·  ")
                : card.panel.metaOf(card.e)
            size: Theme.tFootnote
            color: card.isFiles || hit ? Theme.textSecondary : Theme.textTertiary
        }
    }

    // Code gets highlighted once it's on screen (cached per entry).
    property string rendered: ""
    readonly property string previewKey: e ? Clipboard.ref(e) : ""
    onPreviewKeyChanged: rendered = ""
    Timer {
        running: !card.header && card.e && card.e.kind === "code" && !card.e.secret && card.rendered === ""
        interval: 80 + card.index * 30
        onTriggered: {
            const key = card.previewKey;
            Clipboard.render(card.e, d => {
                if (card && card.previewKey === key && (d.kind === "code" || d.kind === "markdown")) card.rendered = d.html;
            });
        }
    }
}
