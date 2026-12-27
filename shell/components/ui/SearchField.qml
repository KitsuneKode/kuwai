import QtQuick
import qs.config
import qs.components
import ".." as Base
import "../../services/change.mjs" as Change
import "../../services/controlsRegistry.mjs" as ControlRegistry
import "../../services/readline.mjs" as Readline

FocusScope {
    id: f
    property alias text: input.text
    readonly property alias input: input
    readonly property alias cursorPosition: input.cursorPosition
    property string placeholder: "Search"
    property string name: placeholder
    property string description: ""
    property bool tabbable: true
    property string agentRef: ""
    property string agentPanel: ""
    property string agentGroup: ""
    property string agentConfirm: ""
    property bool agentSecret: false
    property bool agentHidden: false
    property bool agentUntrusted: false
    property string _regId: ""
    readonly property bool typing: input.activeFocus
    signal keyPressed(var event)
    signal changeRequested(var value, var details)

    function request(value, reason, source) {
        if (!f.enabled) return false;
        const next = String(value === undefined || value === null ? "" : value);
        const details = Change.details(reason || "program", source || "person");
        f.changeRequested(next, details);
        if (details.cancelled) return false;
        input.text = next;
        return true;
    }

    function take(selectAll) {
        input.forceActiveFocus();
        if (selectAll) input.selectAll();
    }
    function clear() { f.request("", "program", "person"); }

    Component.onCompleted: {
        f._regId = ControlRegistry.registerControl(f, {
            role: "search",
            name: () => f.name || f.placeholder,
            value: () => input.text,
            enabled: () => f.enabled,
            actions: ["set", "clear"],
            request: (v, r, s) => f.request(v, r, s),
            invokeAction: (act, args, src) => act === "clear"
                ? f.request("", "program", src)
                : f.request(args && args.value !== undefined ? args.value : args, "program", src),
        });
    }
    Component.onDestruction: ControlRegistry.unregisterControl(f._regId)
    function insert(at, s) { input.insert(at, s); }
    function selectAll() { input.selectAll(); }
    function claims(event) {
        const mods = event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier);
        return (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier) && !(event.modifiers & (Qt.AltModifier | Qt.MetaModifier)))
            || (event.text === "/" && !mods);
    }
    function shortcut(event) {
        if (input.activeFocus || !claims(event)) return false;
        take(true);
        event.accepted = true;
        return true;
    }

    implicitWidth: Theme.sp(240)
    implicitHeight: Theme.sp(36)

    Rectangle {
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.wash(input.activeFocus ? 2 : 1)
        border.width: input.activeFocus ? Theme.focusRingW : 1
        border.color: input.activeFocus ? Theme.focusRing : Theme.edge(0)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
    }

    Icon {
        id: glyph
        anchors { left: parent.left; leftMargin: Theme.s3; verticalCenter: parent.verticalCenter }
        name: "magnifying-glass"
        size: Theme.sp(Theme.glyphS)
        color: input.activeFocus ? Theme.textSecondary : Theme.textTertiary
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    }

    Base.LineInput {
        id: input
        focus: true
        activeFocusOnTab: f.tabbable
        anchors { left: glyph.right; right: clearButton.left; leftMargin: Theme.s2; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
        height: Math.min(f.height, Theme.sp(36))
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.textPrimary
        selectionColor: Qt.alpha(Theme.accent, 0.45)
        selectedTextColor: Theme.textPrimary
        font.family: Theme.fontText
        readonly property int px: Theme.sp(Theme.tBody)
        font.pixelSize: px
        font.variableAxes: Theme.axesFor(px)
        font.letterSpacing: Theme.tracking(px, false)
        renderType: Text.NativeRendering
        cursorDelegate: SpringCaret {}

        Label {
            visible: input.text === "" && !input.inputMethodComposing
            width: parent.width
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
            text: f.placeholder
            size: Theme.tBody
            color: Theme.textSecondary
        }

        Keys.onPressed: event => {
            if (input.inputMethodComposing) return;
            f.keyPressed(event);
            if (event.accepted || Readline.handleKey(input, event)) return;
            if (event.key === Qt.Key_Escape && input.text !== "") {
                input.text = "";
                event.accepted = true;
            }
        }
        Accessible.name: f.name
        Spoken { id: choice; live: input.activeFocus; typed: input.text; text: f.description }
    }

    Rectangle {
        id: clearButton
        anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
        width: Theme.sp(20)
        height: width
        radius: height / 2
        opacity: input.text !== "" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
        color: clearArea.containsMouse ? Theme.pillHover : Theme.pill
        border.width: 1
        border.color: clearArea.containsMouse ? Theme.edge(2) : Theme.edge(1)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        Icon {
            anchors.centerIn: parent
            color: Theme.textPrimary
            name: "x"
            size: Theme.sp(Theme.tCaption)
        }
        MouseArea {
            id: clearArea
            anchors { fill: parent; margins: -Theme.s1 }
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { input.text = ""; input.forceActiveFocus(); }
        }
        Accessible.role: Accessible.Button
        Accessible.name: "Clear search"
        Accessible.onPressAction: { input.text = ""; input.forceActiveFocus(); }
    }
}
