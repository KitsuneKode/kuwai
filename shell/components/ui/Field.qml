import QtQuick
import qs.config
import qs.components
import ".." as Base
import "../../services/change.mjs" as Change
import "../../services/controlsRegistry.mjs" as ControlRegistry
import "../../services/readline.mjs" as Readline

FocusScope {
    id: field
    property alias text: input.text
    property alias validator: input.validator
    property alias inputMethodHints: input.inputMethodHints
    property string placeholder: ""
    property string name: placeholder
    property bool secret: false
    property bool allowReveal: false
    property bool mono: false
    property bool bad: false
    property string errorText: bad ? "Check this value" : ""
    property bool inlineField: false
    readonly property bool revealed: !!tools.item?.revealed
    property bool readOnly: false
    property int maximumLength: 512
    property bool takesEscape: false
    property string agentRef: ""
    property string agentPanel: ""
    property string agentGroup: ""
    property string agentConfirm: ""
    property bool agentSecret: secret
    property bool agentHidden: false
    property bool agentUntrusted: false
    property string _regId: ""
    readonly property bool typing: input.activeFocus
    signal accepted()
    signal edited()
    signal escaped()
    signal changeRequested(var value, var details)

    function request(value, reason, source) {
        if (field.readOnly || !field.enabled) return false;
        const next = String(value === undefined || value === null ? "" : value);
        const details = Change.details(reason || "program", source || "person");
        field.changeRequested(next, details);
        if (details.cancelled) return false;
        input.text = next;
        return true;
    }

    function clear() { field.request("", "program", "person"); }
    function take() { input.forceActiveFocus(); }

    Component.onCompleted: {
        field._regId = ControlRegistry.registerControl(field, {
            role: "field",
            name: () => field.name || field.placeholder,
            value: () => input.text,
            enabled: () => field.enabled && !field.readOnly,
            secret: () => field.secret || field.agentSecret,
            actions: ["set", "clear"],
            request: (v, r, s) => field.request(v, r, s),
            invokeAction: (act, args, src) => act === "clear"
                ? field.request("", "program", src)
                : field.request(args && args.value !== undefined ? args.value : args, "program", src),
        });
    }
    Component.onDestruction: ControlRegistry.unregisterControl(field._regId)

    implicitWidth: Theme.sp(240)
    implicitHeight: Theme.sp(34)
    activeFocusOnTab: true
    onActiveFocusChanged: if (activeFocus) input.forceActiveFocus()

    Rectangle {
        id: plate
        visible: !field.inlineField
        anchors.fill: parent
        radius: Theme.r2
        color: input.activeFocus ? Theme.wash(3) : Theme.wash(2)
        border.width: input.activeFocus && !ring.shown ? Theme.focusRingW : 1
        border.color: field.bad ? Qt.alpha(Theme.red, 0.7) : input.activeFocus && !ring.shown ? Theme.focusRing : Theme.edge(1)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
    }
    Base.LineInput {
        id: input
        anchors { left: parent.left; right: tools.left; leftMargin: Theme.s3; rightMargin: Theme.s1; verticalCenter: parent.verticalCenter }
        focus: true
        readOnly: field.readOnly
        maximumLength: field.maximumLength
        echoMode: field.secret ? TextInput.NoEcho : TextInput.Normal
        Accessible.passwordEdit: field.secret
        feedback: [field.errorText, tools.item?.cue].filter(Boolean).join(". ")
        persistentSelection: field.secret
        color: Theme.textPrimary
        selectionColor: Qt.alpha(Theme.accent, 0.5)
        selectedTextColor: Theme.textPrimary
        font.family: field.mono ? Theme.fontMono : Theme.fontText
        font.pixelSize: Theme.sp(Theme.tBody)
        font.variableAxes: field.mono ? ({}) : Theme.axesFor(Theme.sp(Theme.tBody))
        font.letterSpacing: field.mono ? 0 : Theme.tracking(Theme.sp(Theme.tBody), false)
        renderType: Text.NativeRendering
        cursorDelegate: SpringCaret { visible: !field.secret }
        onTextChanged: field.edited()
        Keys.onPressed: e => { if (!Readline.handleKey(input, e)) e.accepted = e.key === Qt.Key_Up || e.key === Qt.Key_Down; }
        Keys.onReturnPressed: e => { if (!e.isAutoRepeat && !input.inputMethodComposing) field.accepted(); }
        Keys.onEnterPressed: e => { if (!e.isAutoRepeat && !input.inputMethodComposing) field.accepted(); }
        Keys.onEscapePressed: e => { field.escaped(); e.accepted = field.takesEscape; }
        prompt: field.name
        Accessible.name: prompt
        Accessible.labelledBy: placeholderLabel
        Row {
            visible: field.secret && input.text.length > 0 && !field.revealed
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s1 + 1
            Repeater {
                model: 5
                Rectangle { width: Theme.s2 - 1; height: width; radius: width / 2; color: input.selectionStart !== input.selectionEnd ? Theme.accentText : Theme.textSecondary }
            }
        }
        Label {
            visible: field.revealed
            text: visible ? input.text : ""
            textFormat: Text.PlainText
            Accessible.ignored: true
            anchors.verticalCenter: parent.verticalCenter
            x: Math.min(0, input.width - implicitWidth)
            size: Theme.tBody
        }
        Label {
            id: placeholderLabel
            visible: input.text === "" && !input.inputMethodComposing
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            elide: Text.ElideRight
            text: field.placeholder
            size: Theme.tBody
            color: Theme.textSecondary
        }
    }
    Loader {
        id: tools
        active: field.secret && field.visible
        anchors { right: parent.right; rightMargin: active ? Theme.s1 : Theme.s2; verticalCenter: parent.verticalCenter }
        sourceComponent: PasswordTools { editor: input; allowReveal: field.allowReveal }
    }
    FocusRing { id: ring; cornerRadius: Theme.r2; visible: shown && !field.inlineField }
}
