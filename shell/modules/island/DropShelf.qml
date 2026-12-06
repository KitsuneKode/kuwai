import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Item {
    id: shelf
    property string filePath: ""
    readonly property bool open: filePath !== ""
    readonly property string fileName: filePath ? filePath.split("/").pop() : ""
    readonly property bool isImage: /\.(png|jpe?g|webp|bmp|gif|tiff?)$/i.test(filePath)
    property bool busy: ocrProc.running
    property string note: ""
    visible: open
    width: Math.min(Theme.panelS, Math.max(Theme.sp(320), contentCol.implicitWidth + Theme.s4 * 2))
    height: contentCol.implicitHeight + Theme.s3 * 2
    z: 950

    Timer { id: autoClose; interval: 12000; running: shelf.open && !hover.hovered && !shelf.busy; onTriggered: shelf.close() }
    Timer { id: noteClear; interval: Theme.copiedMs; onTriggered: shelf.note = "" }
    HoverHandler { id: hover }

    function close() { filePath = ""; note = ""; }
    function flash(msg) { note = msg; noteClear.restart(); }
    function copyPath() {
        if (!filePath) return;
        Clipboard.copyText(filePath);
        Moments.show({ kind: "copied", glyph: "\u{f018f}", label: "Path copied", value: fileName, ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
        close();
    }
    function annotate() {
        if (!filePath) return;
        const p = filePath;
        close();
        Clipboard.annotateShot(p);
    }
    function openFile() {
        if (!filePath) return;
        const p = filePath;
        close();
        Apps.open(p);
    }
    function sendPhone() {
        if (!filePath) return;
        const p = filePath;
        close();
        Apps.run(["sh", "-c", 'id=$(kdeconnect-cli -a --id-only 2>/dev/null | head -n 1); [ -n "$id" ] && exec kdeconnect-cli -d "$id" --share "$1"', "share", p]);
        Moments.show({ kind: "copied", glyph: "\u{f011c}", label: "Sent to phone", value: fileName, ring: -1, tone: Theme.accent }, Theme.copiedMs);
    }
    function runOcr() {
        if (!filePath || ocrProc.running) return;
        ocrProc.command = ["tesseract", filePath, "stdout", "--psm", "6", "-l", "eng"];
        ocrProc.running = true;
    }

    Process {
        id: ocrProc
        stdout: StdioCollector {
            onStreamFinished: {
                const t = text.trim();
                if (t) {
                    Clipboard.run(["copy-text", "-"], t);
                    Moments.show({ kind: "copied", glyph: "\u{f05e7}", label: "OCR copied", value: t.slice(0, 48), ring: -1, tone: Theme.green }, Theme.copiedMs);
                    shelf.close();
                } else {
                    shelf.flash("No text found");
                }
            }
        }
    }

    Ui.MenuSurface { anchors.fill: parent; radius: Theme.r3 }

    Column {
        id: contentCol
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s4; rightMargin: Theme.s4 }
        spacing: Theme.s2

        Item {
            width: parent.width
            height: Theme.sp(22)
            Row {
                anchors { left: parent.left; right: closeDrop.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                spacing: Theme.s2
                Icon { anchors.verticalCenter: parent.verticalCenter; name: shelf.isImage ? "image" : "file"; size: Theme.sp(Theme.glyphS); color: Theme.accent }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - Theme.sp(Theme.glyphS) - Theme.s2
                    elide: Text.ElideMiddle
                    text: shelf.note !== "" ? shelf.note : shelf.fileName
                    size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textPrimary
                }
            }
            Ui.Button {
                id: closeDrop
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                height: Theme.sp(22); size: Theme.tFootnote
                kind: "quiet"
                text: "Dismiss"
                onClicked: shelf.close()
            }
        }

        Flow {
            width: parent.width
            spacing: Theme.s2
            Ui.Button {
                visible: shelf.isImage
                height: Theme.sp(28); size: Theme.tFootnote
                kind: "primary"
                text: "Annotate"
                onClicked: shelf.annotate()
            }
            Ui.Button {
                visible: shelf.isImage
                height: Theme.sp(28); size: Theme.tFootnote
                kind: "secondary"
                text: shelf.busy ? "Reading…" : "OCR text"
                onClicked: shelf.runOcr()
            }
            Ui.Button {
                height: Theme.sp(28); size: Theme.tFootnote
                kind: shelf.isImage ? "secondary" : "primary"
                text: "Copy path"
                onClicked: shelf.copyPath()
            }
            Ui.Button {
                height: Theme.sp(28); size: Theme.tFootnote
                kind: "secondary"
                text: "Send to phone"
                onClicked: shelf.sendPhone()
            }
            Ui.Button {
                height: Theme.sp(28); size: Theme.tFootnote
                kind: "quiet"
                text: "Open"
                onClicked: shelf.openFile()
            }
        }
    }
}
