// Screen recording setup, in the island (Super+Shift+Alt+R): what to record,
// what to hear, how smooth; then Record (↵). The island folds back to a pill
// that holds the dot, the time and the stop button while it records.
//
//   ● Screen Recording                                              ✕
//   Source   [ eDP-1 ] [ DP-3 ] [ Region ]
//   Audio    [ System ] [ Mic ] [ Both ] [ None ]
//   Quality  [ 60 fps ] [ 30 fps ]
//                                                  ( ● Record  ↵ )
//
// Keys: ←→ source, A audio, F frame rate, ↵ record, Esc cancel.
// Choices are remembered for next time (in memory, for this session).
import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.services

FocusScope {
    id: setup

    property var panel
    focus: true

    readonly property var sources: [...Quickshell.screens.map(s => ({ id: s.name, label: s.name, sub: s.width + "×" + s.height })),
                                    { id: "region", label: "Region", sub: "pick an area" }]
    readonly property var audios: [{ id: "system", label: "System" }, { id: "mic", label: "Mic" }, { id: "both", label: "Both" }, { id: "none", label: "None" }]
    readonly property var rates: [{ id: "120", label: "120 fps" }, { id: "60", label: "60 fps" }, { id: "30", label: "30 fps" }]
    readonly property var presets: [
        { id: "share", label: "Share", sub: "H.264" },
        { id: "sharp", label: "Sharp", sub: "HEVC" },
        { id: "showcase", label: "Showcase", sub: "AV1 4:4:4" },
        { id: "hdr", label: "HDR", sub: "10-bit" }
    ]
    property string source: Screens.focusedName || (sources.length ? sources[0].id : "region")
    property string audio: "system"
    property string fps: "60"
    property string preset: "sharp"

    function record() { Clipboard.startRecording(source, audio, Number(fps), preset); }
    function step(list, cur, d) { const i = list.findIndex(x => x.id === cur); return list[(i + d + list.length) % list.length].id; }

    Keys.onPressed: event => {
        const k = event.key;
        if (k === Qt.Key_Return || k === Qt.Key_Enter) record();
        else if (k === Qt.Key_Escape) Clipboard.recordSetup = false;
        else if (k === Qt.Key_Right) source = step(sources, source, 1);
        else if (k === Qt.Key_Left) source = step(sources, source, -1);
        else if (k === Qt.Key_A) audio = step(audios, audio, 1);
        else if (k === Qt.Key_F) fps = step(rates, fps, 1);
        else if (k === Qt.Key_P) preset = step(presets, preset, 1);
        else return;
        event.accepted = true;
    }

    Row {
        id: title
        x: Theme.s5; y: Theme.s5
        spacing: Theme.s2 + Theme.s1 / 2
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Theme.sp(10); height: width; radius: width / 2; color: Theme.red }
        Label { anchors.verticalCenter: parent.verticalCenter; text: "Screen Recording"; size: Theme.tTitle3; weight: Theme.wSemibold }
    }
    Rectangle {
        anchors { right: parent.right; rightMargin: Theme.s4; verticalCenter: title.verticalCenter }
        width: Theme.sp(28); height: width; radius: width / 2
        color: closeArea.containsMouse ? Theme.redFill : Theme.pill
        Icon { anchors.centerIn: parent; name: "x"; style: "bold"; size: Theme.sp(Theme.tFootnote); color: closeArea.containsMouse ? Theme.contrastInk(Theme.redFill) : Theme.textSecondary }
        MouseArea { id: closeArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Clipboard.recordSetup = false }
        Accessible.role: Accessible.Button
        Accessible.name: "Close"
        Accessible.onPressAction: Clipboard.recordSetup = false
    }

    Column {
        anchors { left: parent.left; leftMargin: Theme.s5; right: parent.right; rightMargin: Theme.s5; top: title.bottom; topMargin: Theme.s4 + Theme.s1 / 2 }
        spacing: Theme.s3
        Repeater {
            model: [
                { label: "Source", key: "source", items: setup.sources, hint: "← →" },
                { label: "Audio", key: "audio", items: setup.audios, hint: "A" },
                { label: "Quality", key: "fps", items: setup.rates, hint: "F" },
                { label: "Preset", key: "preset", items: setup.presets, hint: "P" }
            ]
            Row {
                id: line
                required property var modelData
                spacing: Theme.s2
                Label { width: Theme.sp(70); anchors.verticalCenter: parent.verticalCenter; text: line.modelData.label; size: Theme.tBody; color: Theme.textSecondary }
                Repeater {
                    model: line.modelData.items
                    Rectangle {
                        id: chip
                        required property var modelData
                        readonly property bool on: setup[line.modelData.key] === modelData.id
                        height: Theme.sp(30); radius: height / 2
                        width: chipRow.implicitWidth + Theme.s5 + Theme.s1
                        color: on ? Theme.textPrimary : chipArea.containsMouse ? Theme.pillHover : Theme.pill
                        scale: chipArea.pressed ? Theme.pressScaleSmall : 1
                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                        Behavior on scale { NumberAnimation { duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        Row {
                            id: chipRow
                            anchors.centerIn: parent
                            spacing: Theme.s1 + Theme.s1 / 2
                            Label { anchors.verticalCenter: parent.verticalCenter; text: chip.modelData.label; size: Theme.tSub; weight: chip.on ? Theme.wSemibold : Theme.wMedium; color: chip.on ? Theme.inkOnLight : Theme.textPrimary }
                            Label { visible: !!chip.modelData.sub; anchors.verticalCenter: parent.verticalCenter; text: chip.modelData.sub || ""; size: Theme.tFootnote; color: chip.on ? Qt.alpha(Theme.inkOnLight, 0.7) : Theme.textTertiary }
                        }
                        MouseArea { id: chipArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: setup[line.modelData.key] = chip.modelData.id }
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: line.modelData.label + ": " + chip.modelData.label + (chip.modelData.sub ? ", " + chip.modelData.sub : "")
                        Accessible.description: "Key " + line.modelData.hint
                        Accessible.checkable: true
                        Accessible.checked: chip.on
                        Accessible.onPressAction: setup[line.modelData.key] = chip.modelData.id
                    }
                }
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: line.modelData.hint }
            }
        }
    }

    Rectangle {
        id: rec
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: Theme.s4 + Theme.s1 / 2; bottomMargin: Theme.s4 + Theme.s1 / 2 }
        height: Theme.sp(40); radius: height / 2
        width: recRow.implicitWidth + Theme.s5 + Theme.s2
        color: recArea.containsMouse ? Qt.lighter(Theme.redFill, 1.1) : Theme.redFill
        scale: recArea.pressed ? Theme.pressScaleSmall : 1
        Behavior on scale { NumberAnimation { duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Row {
            id: recRow
            anchors.centerIn: parent
            spacing: Theme.s2
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Theme.sp(10); height: width; radius: width / 2; color: Theme.contrastInk(Theme.redFill) }
            Label { anchors.verticalCenter: parent.verticalCenter; text: "Record"; size: Theme.tCallout; weight: Theme.wSemibold; color: Theme.contrastInk(Theme.redFill) }
            KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "↵" }
        }
        MouseArea { id: recArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: setup.record() }
        Accessible.role: Accessible.Button
        Accessible.name: "Record"
        Accessible.description: "Return. Saved to the Videos Recordings folder"
        Accessible.onPressAction: setup.record()
    }
    Label {
        anchors { left: parent.left; leftMargin: Theme.s5; right: rec.left; rightMargin: Theme.s3; verticalCenter: rec.verticalCenter }
        elide: Text.ElideRight
        text: "Saved to Videos · encoded on the GPU"
        size: Theme.tFootnote
        color: Theme.textTertiary
    }
}
