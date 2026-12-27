import QtQuick
import Quickshell.Io
import qs.config
import qs.components
import "../../services/lockCues.mjs" as Cues

Row {
    id: tools
    required property LineInput editor
    required property bool allowReveal
    property bool caps: false
    property bool revealed: false
    readonly property bool ready: editor.visible && editor.enabled && !editor.readOnly
    readonly property bool mayShow: ready && allowReveal
    readonly property string cue: caps && editor.activeFocus ? "Caps Lock on" : ""
    spacing: Theme.s1
    onMayShowChanged: if (!mayShow) revealed = false
    Connections {
        target: tools.editor
        function onActiveFocusChanged() {
            if (tools.editor.activeFocus) ask.restart();
            else tools.revealed = false;
        }
        function onTextChanged() { if (!tools.editor.length) tools.revealed = false; }
    }
    Connections {
        target: tools.editor.Keys
        function onPressed(event) { if (event.key === Qt.Key_CapsLock) ask.restart(); }
    }
    Component.onCompleted: if (editor.activeFocus) ask.restart()
    Timer {
        id: ask
        interval: Theme.microMs
        onTriggered: if (tools.editor.activeFocus) probe.running = true
    }
    Process {
        id: probe
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { tools.caps = Cues.keyboardCue(JSON.parse(text)).caps; }
                catch (_) {}
            }
        }
    }
    Icon {
        anchors.verticalCenter: parent.verticalCenter
        visible: !!tools.cue
        name: "arrow-fat-line-up"
        size: Theme.sp(Theme.glyphS)
        color: Theme.orange
        Tip { text: tools.cue; shown: hover.hovered }
        HoverHandler { id: hover }
    }
    Spoken { live: tools.editor.activeFocus; text: tools.cue }
    Button {
        height: Theme.sp(30)
        width: height
        visible: tools.mayShow
        kind: "quiet"
        icon: tools.revealed ? "eye-slash" : "eye"
        label: tools.revealed ? "Hide password" : "Show password"
        agentHidden: true
        onClicked: {
            if (!tools.mayShow) return;
            tools.editor.forceActiveFocus();
            tools.revealed = !tools.revealed;
        }
    }
}
