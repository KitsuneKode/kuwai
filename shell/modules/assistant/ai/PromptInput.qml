import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.services
import "../../../services/readline.mjs" as Readline
import "../../../services/keynav.mjs" as Nav

Rectangle {
    id: root

    property alias text: inputArea.text
    property var picker: null
    property var popups: []
    readonly property alias slashAnchor: slashAnchor
    signal slashRequested()
    readonly property alias modelPill: modelPill
    signal submitted(string prompt)
    signal modelPickerRequested()
    signal openAppLauncherRequested()
    signal toggleSidebarRequested()
    signal toggleStudioRequested()
    signal escapeRequested()
    signal searchRequested()
    signal pageRequested(int dir)

    implicitHeight: mainCol.implicitHeight + 24
    radius: Theme.r3
    color: Theme.sheet(Qt.rgba(0.08, 0.08, 0.10, 0.85), 1)
    border.width: 1
    border.color: inputArea.activeFocus ? Theme.accent : Theme.edge(1)

    Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
    Behavior on implicitHeight {
        enabled: !Theme.reduceMotion
        NumberAnimation {
            duration: Theme.reflowMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.easeOut
        }
    }

    function routeToPopup(event) {
        const open = [root.picker].concat(root.popups).find(p => p && p.open);
        if (!open) return false;
        open.key(event);
        event.accepted = true;
        return true;
    }

    function firstLine(t) {
        const l = String(t || "").trim().split("\n")[0];
        return l.length > 60 ? l.slice(0, 60) + "…" : l;
    }
    readonly property var chips: {
        const out = [];
        const c = OllamaService.pendingContext || {};
        const home = Quickshell.env("HOME") || "";
        if (OllamaService.pendingImage)
            out.push({ key: "image", thumb: OllamaService.pendingImage, label: c.app ? [c.app, c.title].filter(x => !!x).join(" · ") : "Screenshot" });
        if (c.cwd)
            out.push({ key: "cwd", icon: "folder-simple", label: c.cwd.replace(home, "~") + (c.git && c.git.branch ? " · " + c.git.branch : "") });
        if (c.terminal && c.terminal.last_command)
            out.push({ key: "terminal", icon: "terminal-window", label: "$ " + firstLine(c.terminal.last_command) + (c.terminal.last_output ? " · output" : "") });
        if (c.selection) out.push({ key: "selection", icon: "cursor-text", label: firstLine(c.selection) });
        if (c.clipboard && c.clipboard !== c.selection) out.push({ key: "clipboard", icon: "clipboard-text", label: firstLine(c.clipboard) });
        (c.files || []).forEach((f, i) => out.push({ key: "file:" + i, label: f.name,
            icon: /\.pdf$/i.test(f.name) ? "file-pdf" : /\.(md|txt|log|csv|json)$/i.test(f.name) ? "file-text" : "file-code" }));
        return out;
    }
    function removeChip(key) {
        const c = Object.assign({}, OllamaService.pendingContext || {});
        if (key === "image") {
            OllamaService.pendingImage = "";
            OllamaService.pendingAppTitle = "";
            c.app = ""; c.title = ""; c.workspace = "";
        } else if (key === "cwd") { c.cwd = ""; c.git = null; }
        else if (key.indexOf("file:") === 0) { const i = parseInt(key.slice(5)); c.files = (c.files || []).filter((_, j) => j !== i); }
        else c[key] = "";
        OllamaService.pendingContext = c;
    }

    function returnKey(event) {
        if (event.isAutoRepeat || inputArea.inputMethodComposing) return;
        if (root.routeToPopup(event)) return;
        const pend = OllamaService.pendingHere;
        if (pend && pend.kind === "question" && !(event.modifiers & Qt.ShiftModifier)) {
            event.accepted = true;
            const t = inputArea.text.trim();
            if (t) { OllamaService.resolveRequest(pend.id, "accept", t); inputArea.text = ""; }
        } else if ((event.modifiers & Qt.ControlModifier) && pend && pend.kind !== "question") {
            event.accepted = true;
            OllamaService.resolveRequest(OllamaService.pendingHere.id, "accept");
        } else if (event.modifiers & Qt.ShiftModifier) {
            event.accepted = false;
        } else {
            event.accepted = true;
            root.submit();
        }
    }
    function focusInput() {
        inputArea.forceActiveFocus();
    }

    DropArea {
        id: drop
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: drop => { (drop.urls || []).forEach(u => OllamaService.attach(decodeURIComponent(String(u)))); drop.accept(); }
    }
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: Theme.tint(Theme.accent, 0.08)
        border.width: 1.5
        border.color: Qt.alpha(Theme.accent, 0.6)
        opacity: drop.containsDrag ? 1 : 0
        visible: opacity > 0
        z: 20
        Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
        Label { anchors.centerIn: parent; text: "Drop to attach"; size: Theme.tBody; weight: Theme.wMedium; color: Theme.accent }
    }

    property int editIndex: -1
    property string micState: "idle"
    property string dictPath: ""
    function toggleMic() {
        if (micState === "idle") {
            dictPath = Paths.runtime + "/kuwai/ai/dictation-" + Date.now() + ".txt";
            micProc.command = ["voxtype", "record", "start", "--file=" + dictPath];
            micProc.running = true;
            micState = "recording";
        } else if (micState === "recording") {
            micProc.command = ["voxtype", "record", "stop"];
            micProc.running = true;
            micState = "transcribing";
            micTimeout.restart();
        }
    }
    function cancelMic() {
        if (micState === "idle") return false;
        micProc.command = ["voxtype", "record", "cancel"];
        micProc.running = true;
        micState = "idle";
        return true;
    }
    Process { id: micProc }
    Timer { id: micTimeout; interval: 30000; onTriggered: if (root.micState === "transcribing") root.micState = "idle" }
    FileView {
        id: dictFile
        path: root.dictPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const t = text().trim();
            if (!t || root.micState === "idle") return;
            root.micState = "idle";
            const pos = inputArea.cursorPosition;
            const before = inputArea.text.slice(0, pos);
            inputArea.insert(pos, (before && !/\s$/.test(before) ? " " : "") + t);
            inputArea.forceActiveFocus();
        }
    }

    Column {
        id: mainCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 10

        Column {
            id: queueList
            readonly property var mine: OllamaService.queue.filter(x => !x.session || x.session === OllamaService.activeSessionId)
            readonly property var items: (OllamaService.busyHere ? OllamaService.steering.map(x => ({ id: x.id, text: x.text, steering: true })) : [])
                .concat(mine.map(x => ({ id: x.id, text: x.text || "Screenshot", steering: false, image: !!x.image })))
            visible: items.length > 0
            width: parent.width
            spacing: 2

            Label {
                text: queueList.mine.length === 0 ? "Steering"
                    : OllamaService.busyHere ? "Queued · sends when this answer is done"
                    : OllamaService.streaming ? "Queued · another chat is answering; this one is next" : "Queued"
                visible: queueList.items.length > 0
                size: Theme.tFootnote
                weight: Theme.wMedium
                color: Theme.textTertiary
                leftPadding: 6
                bottomPadding: 2
            }

            Repeater {
                model: queueList.items
                Rectangle {
                    id: qrow
                    required property var modelData
                    width: queueList.width
                    height: Theme.sp(22) + 8
                    radius: Theme.r1
                    color: Theme.ink(qArea.containsMouse ? 0.06 : 0)
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    opacity: 0
                    Component.onCompleted: opacity = 1
                    Behavior on opacity { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

                    HoverHandler { id: qArea; readonly property bool containsMouse: hovered }

                    Item {
                        id: ring
                        x: 8
                        width: Theme.sp(14); height: Theme.sp(14)
                        anchors.verticalCenter: parent.verticalCenter
                        Rectangle {
                            visible: !qrow.modelData.steering
                            anchors.centerIn: parent
                            width: Theme.sp(9); height: Theme.sp(9); radius: height / 2
                            color: "transparent"
                            border.width: 1.5
                            border.color: Theme.textTertiary
                        }
                        Icon {
                            visible: qrow.modelData.steering
                            anchors.centerIn: parent
                            name: "circle-notch"; style: "bold"; size: Theme.sp(Theme.tFootnote); color: Theme.accent
                            RotationAnimation on rotation { running: qrow.visible && qrow.modelData.steering && !Theme.reduceMotion; loops: Animation.Infinite; from: 0; to: 360; duration: Theme.spinMs }
                        }
                    }
                    Label {
                        anchors { left: ring.right; leftMargin: 8; right: qActions.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        text: (qrow.modelData.image ? "Screenshot · " : "") + qrow.modelData.text.split("\n")[0]
                        size: Theme.tBody
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                    }
                    Row {
                        id: qActions
                        anchors.right: parent.right
                        anchors.rightMargin: 2
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !qrow.modelData.steering
                        opacity: qArea.containsMouse || qSend.activeFocus || qEdit.activeFocus || qDrop.activeFocus ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                        spacing: 0
                        MessageAction { id: qSend; width: Theme.sp(18) + 8; height: Theme.sp(18) + 8; icon: "arrow-up"; tip: "Send now"; onClicked: OllamaService.sendQueuedNow(qrow.modelData.id) }
                        MessageAction {
                            id: qEdit
                            width: Theme.sp(18) + 8; height: Theme.sp(18) + 8; icon: "pencil-simple"; tip: "Edit"
                            onClicked: { inputArea.text = OllamaService.takeQueued(qrow.modelData.id); inputArea.cursorPosition = inputArea.text.length; root.focusInput(); }
                        }
                        MessageAction { id: qDrop; width: Theme.sp(18) + 8; height: Theme.sp(18) + 8; icon: "x"; tip: "Remove"; onClicked: { OllamaService.removeQueued(qrow.modelData.id); root.focusInput(); } }
                    }
                }
            }
        }

        Flow {
            id: chipFlow
            width: parent.width
            spacing: 6
            visible: root.chips.length > 0

            Repeater {
                model: root.chips
                Rectangle {
                    id: chip
                    required property var modelData
                    height: Theme.sp(22) + 8
                    width: chipRow.implicitWidth + 14
                    radius: Theme.r1
                    color: Theme.wash(1)
                    border.width: 1
                    border.color: Theme.edge(1)
                    opacity: 0
                    transform: Translate { id: chipLift; y: Theme.reduceMotion ? 0 : 4
                        Behavior on y { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } } }
                    Behavior on opacity { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Component.onCompleted: { opacity = 1; chipLift.y = 0; }

                    Row {
                        id: chipRow
                        anchors.left: parent.left
                        anchors.leftMargin: chip.modelData.thumb ? 4 : 9
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Rectangle {
                            visible: !!chip.modelData.thumb
                            width: 30; height: 22
                            radius: Theme.r1
                            clip: true
                            color: "black"
                            anchors.verticalCenter: parent.verticalCenter
                            Image {
                                anchors.fill: parent
                                source: chip.modelData.thumb ? "file://" + chip.modelData.thumb : ""
                                sourceSize.width: 60
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                            }
                        }
                        Icon {
                            visible: !chip.modelData.thumb
                            name: chip.modelData.icon
                            size: Theme.sp(Theme.tSub)
                            color: Theme.textTertiary
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Label {
                            text: chip.modelData.label
                            size: Theme.tSub
                            color: Theme.textSecondary
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, 240)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Rectangle {
                            width: Theme.sp(18); height: Theme.sp(18)
                            radius: height / 2
                            color: Theme.ink(xArea.containsMouse ? 0.14 : 0)
                            anchors.verticalCenter: parent.verticalCenter
                            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                            Icon { anchors.centerIn: parent; name: "x"; style: "bold"; size: Theme.sp(Theme.tCaption); color: Theme.textTertiary }
                            MouseArea { id: xArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.removeChip(chip.modelData.key) }
                            Accessible.role: Accessible.Button
                            Accessible.name: "Remove " + chip.modelData.label
                            Accessible.onPressAction: { root.removeChip(chip.modelData.key); root.focusInput(); }
                            activeFocusOnTab: true
                            Keys.onPressed: e => { if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) { root.removeChip(chip.modelData.key); root.focusInput(); e.accepted = true; } }
                            FocusRing {}
                        }
                    }
                }
            }
        }

        Item {
            width: parent.width
            implicitHeight: Math.max(Theme.sp(42), Math.min(Theme.sp(160), inputArea.contentHeight + Theme.s3))

            Item { id: slashAnchor; x: 0; y: 0; width: 300; height: 1 }

            TextEdit {
                id: inputArea
                anchors.fill: parent
                anchors.leftMargin: 6
                anchors.rightMargin: 6
                anchors.topMargin: 4
                color: Theme.textPrimary
                font.family: Theme.fontText
                font.pixelSize: Theme.sp(15)
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                selectByMouse: true
                selectionColor: Theme.accent
                selectedTextColor: Theme.accentInk

                Label {
                    anchors.fill: parent
                    text: root.micState === "recording" ? "Listening… click the mic or Ctrl+D to stop"
                        : root.micState === "transcribing" ? "Writing it down…"
                        : root.editIndex >= 0 ? "Edit your message"
                        : OllamaService.pendingHere && OllamaService.pendingHere.kind === "question"
                        ? (OllamaService.pendingHere.options.length ? "Pick 1–" + OllamaService.pendingHere.options.length + ", or type your answer" : "Type your answer")
                        : OllamaService.busyHere ? "Enter steers this answer · Tab queues for after"
                        : OllamaService.pendingImage !== "" ? "Ask about the screenshot" : OllamaService.agent ? "Ask " + OllamaService.modelLabel("") : "Ask anything"
                    color: Theme.textSecondary
                    size: Theme.tCallout
                    visible: !inputArea.text && !inputArea.inputMethodComposing
                }

                activeFocusOnTab: true
                Accessible.role: Accessible.EditableText
                Accessible.name: "Ask the assistant"
                Accessible.multiLine: true
                Keys.onEnterPressed: event => root.returnKey(event)
                Keys.onReturnPressed: event => root.returnKey(event)

                Keys.onPressed: event => {
                    if (inputArea.inputMethodComposing || root.routeToPopup(event)) return;
                    const pend = OllamaService.pendingHere;
                    if (pend && pend.kind === "question" && inputArea.text === "" && !(event.modifiers & Qt.ControlModifier)
                            && event.key >= Qt.Key_1 && event.key <= Qt.Key_9 && event.key - Qt.Key_1 < pend.options.length) {
                        event.accepted = true;
                        OllamaService.resolveRequest(pend.id, "accept", pend.options[event.key - Qt.Key_1]);
                        return;
                    }
                    if (event.key === Qt.Key_Tab && OllamaService.busyHere && root.canSend && !(event.modifiers & Qt.ShiftModifier)) {
                        event.accepted = true;
                        OllamaService.enqueue(inputArea.text);
                        inputArea.text = "";
                        return;
                    }
                    if ((event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
                        event.accepted = true;
                        const next = inputArea.nextItemInFocusChain(event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier));
                        if (next && next !== inputArea) next.forceActiveFocus(event.key === Qt.Key_Tab ? Qt.TabFocusReason : Qt.BacktabFocusReason);
                        return;
                    }
                    if ((event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) && !(event.modifiers & Qt.ControlModifier)) {
                        event.accepted = true;
                        root.pageRequested(event.key === Qt.Key_PageDown ? 1 : -1);
                        return;
                    }
                    if (inputArea.text === "" && !(event.modifiers & Qt.ControlModifier)) {
                        if (event.text === "/") { event.accepted = true; root.slashRequested(); return; }
                        if (event.key === Qt.Key_Backspace && root.chips.length > 0) {
                            event.accepted = true;
                            root.removeChip(root.chips[root.chips.length - 1].key);
                            return;
                        }
                    }
                    if (event.key === Qt.Key_Up && inputArea.text === "" && !OllamaService.busyHere && root.editIndex < 0) {
                        const msgs = OllamaService.messages;
                        for (let i = msgs.length - 1; i >= 0; i--) {
                            if (msgs[i].role === "user") {
                                event.accepted = true;
                                root.editIndex = i;
                                inputArea.text = msgs[i].text || "";
                                inputArea.cursorPosition = inputArea.text.length;
                                return;
                            }
                        }
                    }
                    const ctrl = (event.modifiers & Qt.ControlModifier);
                    if (ctrl && event.key === Qt.Key_D) { event.accepted = true; root.toggleMic(); return; }
                    if (ctrl && event.key === Qt.Key_F) { event.accepted = true; root.searchRequested(); return; }
                    if (ctrl && event.key === Qt.Key_Period) {
                        event.accepted = true;
                        OllamaService.mode = OllamaService.mode === "agent" ? "chat" : "agent";
                        OllamaService.syncCurrentSession();
                        return;
                    }
                    if (ctrl && (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_C) {
                        event.accepted = true;
                        const msgs = OllamaService.messages;
                        for (let i = msgs.length - 1; i >= 0; i--) if (msgs[i].role === "assistant") { Clipboard.copyText(msgs[i].text || ""); break; }
                        return;
                    }
                    if (ctrl) {
                        if (event.key === Qt.Key_V) {
                            event.accepted = true;
                            OllamaService.pasteClipboardImage();
                        } else if (event.key === Qt.Key_N) {
                            event.accepted = true;
                            inputArea.text = "";
                            OllamaService.newChat();
                        } else if (event.key === Qt.Key_O || event.key === Qt.Key_P) {
                            event.accepted = true;
                            root.openAppLauncherRequested();
                        } else if (event.key === Qt.Key_K) {
                            event.accepted = true;
                            root.modelPickerRequested();
                        } else if (event.key === Qt.Key_L) {
                            event.accepted = true;
                            OllamaService.requestClear();
                        } else if (event.key === Qt.Key_B) {
                            event.accepted = true;
                            root.toggleSidebarRequested();
                        } else if (event.key === Qt.Key_M && (event.modifiers & Qt.ShiftModifier)) {
                            event.accepted = false;
                        } else if (event.key === Qt.Key_M || event.key === Qt.Key_E) {
                            event.accepted = true;
                            root.toggleStudioRequested();
                        }
                    } else if (event.key === Qt.Key_Escape) {
                        event.accepted = true;
                        if (root.cancelMic()) return;
                        if (root.editIndex >= 0) { root.editIndex = -1; inputArea.text = ""; return; }
                        root.escapeRequested();
                    }
                    Readline.handleKey(inputArea, event, { multiline: true });
                }

                Keys.onUpPressed: event => {
                    if (inputArea.inputMethodComposing || root.routeToPopup(event)) return;
                    if (inputArea.text === "" && OllamaService.messages.length > 0) {
                        for (let i = OllamaService.messages.length - 1; i >= 0; i--) {
                            if (OllamaService.messages[i].role === "user") {
                                inputArea.text = OllamaService.messages[i].text;
                                inputArea.cursorPosition = inputArea.text.length;
                                event.accepted = true;
                                return;
                            }
                        }
                    }
                }
            }
        }

        Item {
            id: tools
            width: parent.width
            height: Theme.sp(24) + 12
            readonly property real nameRoom: sendBox.x - (meter.visible ? meter.width + 6 : 0) - Theme.s2 - modelPill.x - 22 - modelRow.spacing - modelCaret.width

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                MessageAction { width: Theme.sp(22) + 8; height: Theme.sp(22) + 8; radius: height / 2; icon: "paperclip"; tip: "Attach files · or drop them here"; onClicked: OllamaService.pickFiles() }
                Item {
                    id: micBtn
                    width: Theme.sp(22) + 8; height: Theme.sp(22) + 8
                    activeFocusOnTab: true
                    FocusRing { cornerRadius: Theme.r3 }
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                        anchors.centerIn: parent
                        width: Theme.sp(22) + 8; height: Theme.sp(22) + 8; radius: height / 2
                        color: root.micState === "recording" ? Theme.tint(Theme.red, 0.18) : Theme.ink(micArea.containsMouse ? 0.08 : 0)
                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                        SequentialAnimation on scale {
                            running: root.visible && root.micState === "recording" && !Theme.reduceMotion
                            loops: Animation.Infinite
                            onRunningChanged: if (!running) parent.scale = 1
                            NumberAnimation { to: 1.12; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                            NumberAnimation { to: 1.0; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                        }
                    }
                    Icon {
                        anchors.centerIn: parent
                        name: root.micState === "transcribing" ? "circle-notch" : "microphone"
                        style: root.micState === "recording" ? "fill" : root.micState === "transcribing" ? "bold" : "regular"
                        size: Theme.sp(Theme.tCallout)
                        color: root.micState === "recording" ? Theme.red : micArea.containsMouse ? Theme.textPrimary : Theme.textTertiary
                        RotationAnimation on rotation {
                            running: root.visible && root.micState === "transcribing" && !Theme.reduceMotion
                            loops: Animation.Infinite; from: 0; to: 360; duration: Theme.spinMs
                        }
                        onNameChanged: rotation = 0
                    }
                    MouseArea { id: micArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleMic() }
                    Accessible.role: Accessible.Button
                    Accessible.name: root.micState === "recording" ? "Stop dictating" : root.micState === "transcribing" ? "Writing it down" : "Dictate"
                    Accessible.description: "Control D"
                    Accessible.onPressAction: root.toggleMic()
                    MessageAction {
                        anchors.fill: parent
                        color: "transparent"
                        icon: ""
                        enabled: false
                        opacity: 1
                        tip: root.micState === "recording" ? "Stop and write it down · Ctrl+D" : root.micState === "transcribing" ? "Writing it down…" : "Dictate · Ctrl+D"
                        hoverSource: micArea
                    }
                }
                MessageAction { width: Theme.sp(22) + 8; height: Theme.sp(22) + 8; radius: height / 2; icon: "app-window"; tip: "Attach the window you were in"; onClicked: OllamaService.snapshotActiveWindow() }
                MessageAction { width: Theme.sp(22) + 8; height: Theme.sp(22) + 8; radius: height / 2; icon: "selection"; tip: "Attach part of the screen"; onClicked: OllamaService.takeScreenshot() }

                Item { width: 4; height: 1 }

                Rectangle {
                    id: modeSwitch
                    height: Theme.sp(22) + 8
                    width: chatSeg.width + agentSeg.width + 6
                    radius: height / 2
                    color: Theme.wash(1)
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property bool agent: OllamaService.mode === "agent"
                    readonly property string chatDoes: OllamaService.agent ? "Answers and web search" : "Read-only answers and search"
                    readonly property string agentDoes: !OllamaService.agent ? "Files, plans, and actions (asks first)"
                        : OllamaService.agent === "codex" ? "Commands and files in this chat's folder (asks first)" : "Files in this chat's folder (asks first)"
                    function pick(m) { OllamaService.mode = m; OllamaService.syncCurrentSession(); }
                    activeFocusOnTab: true
                    Keys.onPressed: e => {
                        const dir = Nav.direction(e.key);
                        if (Nav.press(e, () => modeSwitch.pick(modeSwitch.agent ? "chat" : "agent")) || Nav.chorded(e.modifiers) || (dir !== "left" && dir !== "right")) return;
                        modeSwitch.pick(dir === "left" ? "chat" : "agent");
                        e.accepted = true;
                    }
                    Accessible.role: Accessible.PageTabList
                    Accessible.name: "Mode, " + (modeSwitch.agent ? "Agent" : "Chat")
                    Accessible.description: "Left and right arrows, or Control period"
                    FocusRing { cornerRadius: modeSwitch.radius }
                    Rectangle {
                        x: 3 + (modeSwitch.agent ? chatSeg.width : 0)
                        y: 3
                        width: modeSwitch.agent ? agentSeg.width : chatSeg.width
                        height: Theme.sp(22) + 2
                        radius: Theme.r2
                        color: modeSwitch.agent ? Theme.tint(Theme.accent, 0.22) : Theme.wash(2)
                        Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    }
                    Row {
                        x: 3; y: 3
                        Item {
                            id: chatSeg
                            width: chatLbl.implicitWidth + 20; height: Theme.sp(22) + 2
                            Label { id: chatLbl; anchors.centerIn: parent; text: "Chat"; size: Theme.tSub; weight: Theme.wMedium
                                    color: !modeSwitch.agent ? Theme.textPrimary : Theme.textTertiary }
                            MouseArea { id: chatSegArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: { OllamaService.mode = "chat"; OllamaService.syncCurrentSession(); } }
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: "Chat"
                            Accessible.description: modeSwitch.chatDoes + ". Ctrl+. switches"
                            Accessible.checkable: true
                            Accessible.checked: !modeSwitch.agent
                            Accessible.onPressAction: { OllamaService.mode = "chat"; OllamaService.syncCurrentSession(); }
                        }
                        Item {
                            id: agentSeg
                            width: agentRow.implicitWidth + 20; height: Theme.sp(22) + 2
                            Row {
                                id: agentRow
                                anchors.centerIn: parent
                                spacing: 5
                                Icon { anchors.verticalCenter: parent.verticalCenter; name: "lightning"; style: modeSwitch.agent ? "fill" : "regular"; size: Theme.sp(Theme.tFootnote)
                                       color: modeSwitch.agent ? Theme.accent : Theme.textTertiary }
                                Label { anchors.verticalCenter: parent.verticalCenter; text: "Agent"; size: Theme.tSub; weight: Theme.wMedium
                                        color: modeSwitch.agent ? Theme.textPrimary : Theme.textTertiary }
                            }
                            MouseArea { id: agentSegArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: { OllamaService.mode = "agent"; OllamaService.syncCurrentSession(); } }
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: "Agent"
                            Accessible.description: modeSwitch.agentDoes + ". Ctrl+. switches"
                            Accessible.checkable: true
                            Accessible.checked: modeSwitch.agent
                            Accessible.onPressAction: { OllamaService.mode = "agent"; OllamaService.syncCurrentSession(); }
                        }
                    }
                    MessageAction { x: 0; width: chatSeg.width; height: Theme.sp(22) + 8; color: "transparent"; icon: ""; enabled: false; hoverSource: chatSegArea
                                    tip: modeSwitch.chatDoes + " · Ctrl+." }
                    MessageAction { x: chatSeg.width; width: agentSeg.width; height: Theme.sp(22) + 8; color: "transparent"; icon: ""; enabled: false; hoverSource: agentSegArea
                                    tip: modeSwitch.agentDoes + " · Ctrl+." }
                }

                Item { width: 2; height: 1 }

                Rectangle {
                    id: modelPill
                    height: Theme.sp(22) + 8
                    activeFocusOnTab: true
                    FocusRing { cornerRadius: modelPill.radius }
                    width: modelRow.implicitWidth + 22
                    radius: height / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.ink(modelArea.containsMouse || (root.picker && root.picker.open) ? 0.10 : 0.05)
                    scale: modelArea.pressed ? Theme.pressScale : 1
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    Behavior on scale { NumberAnimation { duration: modelArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

                    Row {
                        id: modelRow
                        anchors.centerIn: parent
                        spacing: 6

                        Label {
                            text: OllamaService.modelLabel(OllamaService.model)
                            size: Theme.tBody
                            weight: Theme.wMedium
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, Theme.sp(260), Math.max(Theme.sp(40), tools.nameRoom))
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Icon {
                            id: modelCaret
                            name: "caret-down"
                            style: "bold"
                            size: Theme.sp(Theme.tCaption)
                            color: Theme.textTertiary
                            rotation: root.picker && root.picker.open ? 180 : 0
                            anchors.verticalCenter: parent.verticalCenter
                            Behavior on rotation {
                                enabled: !Theme.reduceMotion
                                NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                            }
                        }
                    }

                    MouseArea {
                        id: modelArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.modelPickerRequested()
                    }
                    Accessible.role: Accessible.ButtonMenu
                    Accessible.name: "Who answers, " + OllamaService.modelLabel(OllamaService.model) + ", " + AssistantAgents.whoLine(OllamaService.agent, OllamaService.model)
                    Accessible.description: "Control K"
                    Accessible.onPressAction: root.modelPickerRequested()
                    MessageAction {
                        anchors.fill: parent
                        color: "transparent"; icon: ""; enabled: false
                        tip: "Who answers · Ctrl+K"
                        hoverSource: modelArea
                    }
                }
            }

            ContextMeter {
                id: meter
                anchors.right: sendBox.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
            }

            Item {
                id: sendBox
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.sp(24) + 12; height: Theme.sp(24) + 12

                Rectangle {
                    id: sendBtn
                    anchors.fill: parent
                    radius: height / 2
                    readonly property bool stopping: OllamaService.busyHere && !root.canSend
                    function press() { if (stopping) OllamaService.cancel(); else if (root.canSend) root.submit(); }
                    activeFocusOnTab: stopping || root.canSend
                    FocusRing { cornerRadius: sendBtn.radius }
                    color: stopping
                        ? (btnArea.containsMouse ? Theme.red : Qt.alpha(Theme.red, 0.90))
                        : (root.canSend ? Theme.accentFill : Theme.wash(2))
                    scale: btnArea.pressed ? Theme.pressScale : 1

                    Behavior on scale { NumberAnimation { duration: btnArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }

                    Icon {
                        anchors.centerIn: parent
                        name: parent.stopping ? "stop" : "arrow-up"
                        style: parent.stopping ? "fill" : "bold"
                        size: Theme.sp(Theme.glyphS)
                        color: parent.stopping ? Theme.onDanger : root.canSend ? Theme.contrastInk(Theme.accentFill) : Theme.textDim
                    }

                    MouseArea {
                        id: btnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (parent.stopping) OllamaService.cancel();
                            else if (root.canSend) root.submit();
                        }
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: stopping ? "Stop" : OllamaService.busyHere ? "Steer this answer" : "Send"
                    Accessible.onPressAction: { if (stopping) OllamaService.cancel(); else if (root.canSend) root.submit(); }
                    MessageAction {
                        anchors.fill: parent
                        color: "transparent"; icon: ""; enabled: false
                        tip: parent.stopping ? "Stop · Esc" : OllamaService.busyHere ? "Steer this answer · ↵" : OllamaService.streaming ? "Queue · another chat is answering" : "Send · ↵"
                        hoverSource: btnArea
                        tipAlign: 1
                    }
                }
            }
        }

    }

    readonly property bool canSend: (inputArea.text.trim().length > 0) || (OllamaService.pendingImage !== "")

    function submit() {
        const val = inputArea.text.trim();
        const prompt = val !== "" ? val : (OllamaService.pendingImage !== "" ? "Analyse this screenshot in detail." : "");
        if (prompt === "") return;

        inputArea.text = "";
        if (root.editIndex >= 0 && !OllamaService.busyHere) {
            const i = root.editIndex;
            root.editIndex = -1;
            root.submitted(prompt);
            OllamaService.editAndResend(i, prompt);
            return;
        }
        if (OllamaService.busyHere) { OllamaService.steer(prompt); return; }
        root.submitted(prompt);
        OllamaService.send(prompt);
    }
}
