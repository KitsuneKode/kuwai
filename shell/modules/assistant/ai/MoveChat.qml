import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

FocusScope {
    id: root
    property var row: null
    property bool open: false
    property real radius: 0
    readonly property string to: row ? OllamaService.modelLabel("", row.agent) : ""
    signal closed()

    visible: fade.value > 0.002 || open
    z: 60
    function ask(chosen) {
        row = chosen;
        open = true;
        fresh.forceActiveFocus(Qt.TabFocusReason);
    }
    function done(move) {
        if (!open) return;
        open = false;
        if (move === "along") OllamaService.choose(row.agent, row.id);
        else if (move === "fresh") OllamaService.chooseInNewChat(row.agent, row.id);
        closed();
    }
    Shortcut { sequence: "Escape"; enabled: root.open; onActivated: root.done("") }
    Spring { id: fade; tier: Theme.springModerate; epsilon: 0.002; target: root.open ? 1 : 0 }

    Rectangle { anchors.fill: parent; radius: root.radius; color: Theme.scrim(0.45 * Math.min(1, fade.value)) }
    MouseArea { anchors.fill: parent; enabled: root.open; hoverEnabled: true; onClicked: root.done(""); Accessible.ignored: true }

    Item {
        id: card
        readonly property bool floats: true
        anchors.centerIn: parent
        width: Math.min(Theme.sp(380), parent.width - Theme.s4 * 2)
        height: words.implicitHeight + Theme.s5 * 2
        opacity: Math.min(1, fade.value)
        scale: Theme.reduceMotion ? 1 : 0.96 + 0.04 * fade.value
        Accessible.role: Accessible.Dialog
        Accessible.name: title.text
        Accessible.description: about.text

        GlassCard { anchors.fill: parent; level: "menu"; tint: Qt.alpha(spec.tint, 1); radius: Theme.r4; edgeColor: Theme.menuEdge }
        MouseArea { anchors.fill: parent }
        Column {
            id: words
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s5 }
            spacing: Theme.s1
            Label { id: title; width: parent.width; text: "Send this chat to " + root.to + "?"; size: Theme.tHeadline; weight: Theme.wSemibold; wrapMode: Text.Wrap }
            Label {
                id: about
                width: parent.width
                text: "What's written here goes along with your next message. " + (root.row ? AssistantAgents.goesLine(root.row.agent, root.row.id) : "")
                size: Theme.tSub
                color: Theme.textSecondary
                wrapMode: Text.Wrap
            }
            Item { width: 1; height: Theme.s3 }
            Flow {
                width: parent.width
                layoutDirection: Qt.RightToLeft
                spacing: Theme.s2
                Ui.Button { id: fresh; kind: "primary"; text: "New chat"; onClicked: root.done("fresh"); KeyNavigation.backtab: along; KeyNavigation.tab: cancel }
                Ui.Button { id: along; text: "Send it along"; onClicked: root.done("along"); KeyNavigation.tab: fresh; KeyNavigation.backtab: cancel }
                Ui.Button { id: cancel; kind: "quiet"; text: "Cancel"; onClicked: root.done(""); KeyNavigation.tab: along; KeyNavigation.backtab: fresh }
            }
        }
    }
}
