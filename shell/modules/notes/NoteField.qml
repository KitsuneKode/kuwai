import QtQuick
import qs.config
import qs.components
import "../../components" as Base
import "../../services/readline.mjs" as Readline

FocusScope {
    id: field
    property alias text: input.text
    property string placeholder: ""
    property string name: placeholder
    property string icon: ""
    property var handle: null
    readonly property bool typing: input.activeFocus
    signal accepted()
    signal escaped()

    function clear() { input.text = ""; }
    function take() { input.forceActiveFocus(); }

    implicitWidth: Theme.sp(200)
    implicitHeight: Theme.sp(32)
    activeFocusOnTab: true
    onActiveFocusChanged: if (activeFocus) input.forceActiveFocus()

    Rectangle {
        anchors.fill: parent
        radius: Theme.r2
        color: input.activeFocus ? Theme.wash(3) : Theme.wash(1)
        border.width: input.activeFocus ? Theme.focusRingW : 1
        border.color: input.activeFocus ? Theme.focusRing : Theme.edge(1)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
    }
    Icon {
        id: mark
        visible: field.icon !== ""
        x: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
        name: field.icon
        size: Theme.sp(Theme.glyphS)
        color: Theme.textTertiary
    }
    Base.LineInput {
        id: input
        anchors { left: mark.visible ? mark.right : parent.left; right: parent.right; leftMargin: mark.visible ? Theme.s2 : Theme.s3; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
        focus: true
        maximumLength: 200
        color: Theme.textPrimary
        selectionColor: Qt.alpha(Theme.accent, 0.5)
        selectedTextColor: Theme.textPrimary
        font.family: Theme.fontText
        font.pixelSize: Theme.sp(Theme.tSub)
        font.variableAxes: Theme.axesFor(Theme.sp(Theme.tSub))
        font.letterSpacing: Theme.tracking(Theme.sp(Theme.tSub), false)
        renderType: Text.NativeRendering
        cursorDelegate: SpringCaret {}
        Keys.onPressed: e => {
            if (input.inputMethodComposing) return;
            if (field.handle && field.handle(e)) { e.accepted = true; return; }
            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { field.accepted(); e.accepted = true; }
            else if (e.key === Qt.Key_Escape) { field.escaped(); e.accepted = true; }
            else Readline.handleKey(input, e);
        }
        Accessible.name: field.name
        Label {
            visible: input.text === "" && !input.inputMethodComposing
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            elide: Text.ElideRight
            text: field.placeholder
            size: Theme.tSub
            color: Theme.textSecondary
        }
    }
    FocusRing { cornerRadius: Theme.r2 }
}
