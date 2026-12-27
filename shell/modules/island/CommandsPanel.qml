import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/voiceCommands.mjs" as V
import "../../services/readline.mjs" as Readline

FocusScope {
    id: cmds
    focus: true
    implicitWidth: Theme.panelM
    implicitHeight: view === "loading" || view === "unavailable" ? Math.min(Theme.panelMaxH - Theme.s5, headH + Theme.sp(200) + footH) : Theme.panelMaxH - Theme.s5
    property string query: ""
    property int current: -1
    readonly property var rows: VoiceCommands.rows(query)
    readonly property int count: rows.filter(r => !r.header).length
    readonly property string view: V.view(VoiceCommands.state, VoiceCommands.groups, query, count)
    readonly property int pad: Theme.s4
    readonly property int searchH: Theme.sp(40)
    readonly property int headH: searchH + 2 * Theme.s3
    readonly property int footH: Theme.sp(46)
    onRowsChanged: { current = -1; list.positionViewAtBeginning(); }
    function move(d) {
        current = V.step(rows, current, d);
        if (current >= 0) list.positionViewAtIndex(current, ListView.Contain);
    }

    Component.onCompleted: VoiceCommands.load()

    Item {
        x: cmds.pad; y: Theme.s3
        width: parent.width - 2 * cmds.pad; height: cmds.searchH
        Icon { id: lens; anchors.verticalCenter: parent.verticalCenter; color: Theme.textTertiary; name: "microphone"; size: Theme.sp(Theme.glyphM) }
        FocusRing { focusOf: field }
        LineInput {
            id: field
            anchors { left: lens.right; leftMargin: Theme.s3; right: parent.right; verticalCenter: parent.verticalCenter }
            focus: true
            activeFocusOnTab: true
            font.family: Theme.fontText
            font.pixelSize: Theme.sp(Theme.tTitle3)
            font.letterSpacing: Theme.tracking(Theme.tTitle3, false)
            font.variableAxes: Theme.axesFor(Theme.tTitle3)
            color: Theme.textPrimary
            selectionColor: Qt.alpha(Theme.accent, 0.4)
            onTextChanged: cmds.query = text
            Accessible.name: "Search voice commands"
            Spoken {
                id: choice
                live: field.activeFocus
                typed: field.text
                readonly property var row: cmds.rows[cmds.current] || null
                text: row && !row.header ? [row.say, row.does].filter(Boolean).join(", ") : cmds.query ? "No results" : ""
            }
            Keys.onPressed: event => {
                Island.noteKey();
                if (field.inputMethodComposing) return;
                if (event.key === Qt.Key_Down) cmds.move(1);
                else if (event.key === Qt.Key_Up) cmds.move(-1);
                else if (event.key === Qt.Key_Escape) { if (text) text = ""; else Island.back(); }
                else if (!Readline.handleKey(field, event)) return;
                event.accepted = true;
            }
            Label {
                visible: !field.text && !field.inputMethodComposing
                width: parent.width
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
                text: VoiceCommands.total ? "Search " + VoiceCommands.total + " things you can say" : "Search what you can say"
                size: Theme.tTitle3; color: Theme.textSecondary
            }
        }
    }
    Rectangle { x: 0; y: cmds.headH - 1; width: parent.width; height: 1; color: Theme.wash(1) }

    ScrollFade { flickable: list }

    ScrollHint { flickable: list; inside: true }

    ListView {
        id: list
        visible: cmds.view === "list"
        x: Theme.s2; y: cmds.headH
        width: parent.width - 2 * Theme.s2
        height: parent.height - y - cmds.footH - 1
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: cmds.view === "list" ? cmds.rows : []
        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool header: !!modelData.header
            width: list.width
            height: header ? Theme.sp(32) : Math.max(Theme.sp(44), lines.implicitHeight + Theme.s3)

            Rectangle {
                anchors.fill: parent
                visible: row.index === cmds.current
                radius: Theme.r1
                color: Theme.wash(2)
            }
            Label {
                visible: row.header
                x: Theme.s2; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2
                width: parent.width - 2 * Theme.s2
                elide: Text.ElideRight
                text: row.modelData.header || ""
                size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textTertiary
            }
            Column {
                id: lines
                visible: !row.header
                anchors { left: parent.left; leftMargin: Theme.s2; right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                spacing: 1
                Label { width: parent.width; wrapMode: Text.Wrap; text: row.modelData.say || ""; size: Theme.tBody; weight: Theme.wMedium }
                Label { width: parent.width; wrapMode: Text.Wrap; text: row.modelData.does || ""; size: Theme.tFootnote; color: Theme.textTertiary }
            }
            Accessible.role: row.header ? Accessible.StaticText : Accessible.ListItem
            Accessible.name: row.header ? (row.modelData.header || "") : (row.modelData.say || "")
            Accessible.description: row.header ? "" : (row.modelData.does || "")
            Accessible.selected: row.index === cmds.current
        }
    }

    Item {
        x: 0; y: cmds.headH
        width: parent.width
        height: parent.height - y - cmds.footH - 1
        SkeletonRows {
            visible: cmds.view === "loading"
            x: Theme.s2
            width: parent.width - 2 * Theme.s2
            count: 3
            mark: 0
            inset: cmds.pad - Theme.s2
            lines: [Theme.sp(150), Theme.sp(230)]
        }
        Label {
            visible: cmds.view === "loading"
            anchors { left: parent.left; leftMargin: cmds.pad; bottom: parent.bottom; bottomMargin: Theme.s3 }
            text: "Reading what you can say…"
            size: Theme.tFootnote; color: Theme.textTertiary
        }
        Label {
            visible: cmds.view === "nomatch"
            anchors.centerIn: parent
            width: parent.width - 2 * cmds.pad
            horizontalAlignment: Text.AlignHCenter
            maximumLineCount: 2
            wrapMode: Text.Wrap
            elide: Text.ElideRight
            text: "Nothing matches “" + cmds.query.trim() + "”"
            size: Theme.tBody; color: Theme.textTertiary
        }
        Ui.EmptyState {
            visible: cmds.view === "unavailable"
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * cmds.pad, Theme.sp(300))
            icon: "microphone"
            title: VoiceCommands.problem
            body: VoiceCommands.state === "missing" ? "They come with dictation's voice setup; once it's installed, they show here." : "Nothing was changed. Try again in a moment."
            actionLabel: VoiceCommands.state === "missing" ? "" : "Load commands again"
            onActionTriggered: VoiceCommands.load()
        }
    }

    Rectangle { x: 0; y: parent.height - cmds.footH - 1; width: parent.width; height: 1; color: Theme.wash(1) }
    Row {
        id: foot
        anchors { left: parent.left; leftMargin: cmds.pad; verticalCenter: parent.bottom; verticalCenterOffset: -cmds.footH / 2 }
        spacing: Theme.s2
        KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "F10" }
        Label { anchors.verticalCenter: parent.verticalCenter; text: "Hold, say one, let go"; size: Theme.tFootnote; color: Theme.textTertiary }
    }
    Label {
        anchors { right: parent.right; rightMargin: cmds.pad; verticalCenter: parent.bottom; verticalCenterOffset: -cmds.footH / 2 }
        visible: cmds.width - cmds.pad - implicitWidth > foot.x + foot.width + Theme.s3
        text: cmds.query ? cmds.count + (cmds.count === 1 ? " match" : " matches") : "Esc closes"
        size: Theme.tSub; color: Theme.textTertiary
    }
}
