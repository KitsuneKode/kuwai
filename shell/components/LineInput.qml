import QtQuick
import qs.config

TextInput {
    id: line
    property string prompt: ""
    property string feedback: ""
    readonly property bool protectedText: echoMode !== TextInput.Normal
    Keys.priority: Keys.BeforeItem
    clip: true
    height: protectedText ? Math.max(implicitHeight, Theme.sp(28)) : implicitHeight
    verticalAlignment: TextInput.AlignVCenter
    selectByMouse: true
    passwordMaskDelay: 0
    inputMethodHints: protectedText ? Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase : Qt.ImhNone
    Accessible.role: Accessible.EditableText
    Accessible.name: prompt
    Accessible.onPressAction: forceActiveFocus()
    Accessible.readOnly: readOnly
    Accessible.passwordEdit: protectedText
    Accessible.description: protectedText ? [prompt, feedback].filter(Boolean).join(". ") : feedback
    onTextEdited: {
        if (inputMethodComposing || !/[\r\n\u2028\u2029]/.test(text)) return;
        const end = text.slice(0, cursorPosition).replace(/[\r\n\u2028\u2029]/g, "").length;
        text = text.replace(/[\r\n\u2028\u2029]/g, "");
        cursorPosition = end;
    }
    Timer { id: selected; interval: Qt.styleHints.mouseDoubleClickInterval }
    MouseArea {
        anchors.fill: parent
        enabled: line.echoMode === TextInput.NoEcho && !line.readOnly
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.IBeamCursor
        property real origin: 0
        onPressed: mouse => {
            origin = mouse.x;
            line.forceActiveFocus();
            if (selected.running) line.selectAll();
            else line.cursorPosition = line.length;
        }
        onPositionChanged: mouse => {
            if (pressed && Math.abs(mouse.x - origin) >= Qt.styleHints.startDragDistance) line.selectAll();
        }
        onDoubleClicked: { line.selectAll(); selected.restart(); }
    }
}
