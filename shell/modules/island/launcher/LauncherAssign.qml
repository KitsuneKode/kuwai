import QtQuick
import Quickshell.Hyprland
import qs.config
import "../../../services/readline.mjs" as Readline
import qs.components
import qs.components.ui
import qs.services
import "../../../services/keychord.mjs" as KC
import "launcherKeys.mjs" as LK

Item {
    id: assign
    required property var row
    required property string mode
    readonly property string target: LK.targetOf(row)
    readonly property bool keys: mode === "keys"
    readonly property var own: KeyBinds.ownFor(target)
    readonly property string alias: LK.aliasesOf(Settings.launcherAliases).find(a => a.target === target)?.alias || ""
    property var pending: null
    property bool captured: false
    property bool captureSeen: false
    property string refused: ""
    readonly property var holder: LK.aliasesOf(Settings.launcherAliases).find(a => a.alias === LK.cleanAlias(field.text) && a.target !== target) || null
    readonly property var clash: {
        const p = pending;
        if (!p || p.why || !p.canon) return null;
        const mine = KeyBinds.own.find(o => KC.canon(o.keys) === p.canon);
        if (mine) return { kind: mine.target === target ? "same" : "other", text: mine.text };
        return KC.conflict(p.canon, "", KeyBinds.entries, KeyBinds.live);
    }
    readonly property string fault: refused ? refused
        : !keys ? LK.aliasFault(field.text)
        : pending && pending.why ? pending.why
        : clash && clash.kind !== "same" ? (clash.text ? "Taken by “" + clash.text + "”" : "Taken by another shortcut") : ""
    readonly property string note: fault ? fault
        : keys ? (clash ? "That’s already its shortcut" : pending ? "Opens " + row.name + " from anywhere" : "Press the keys you want, with Super, Ctrl or Alt")
        : holder ? "“" + holder.alias + "” opens something else now, and will open this instead"
        : "Type it in the launcher to put " + row.name + " first"
    readonly property bool ready: keys ? !!pending && !fault && !KeyBinds.busy : !fault
    readonly property var hints: {
        const out = [["↵", "Save"]];
        if (keys && own) out.push(["⌫", "Remove"]);
        return out.concat([["esc", "Cancel"]]);
    }
    signal closed(string said)

    function begin() {
        if (!keys) { field.text = alias; field.selectAll(); field.forceActiveFocus(); return; }
        KeyBinds.load();
        captured = true;
        captureSeen = false;
        Hyprland.dispatch("hl.dsp.submap('kuwai_capture')");
        catcher.forceActiveFocus();
    }
    function release() {
        if (captured) Hyprland.dispatch("hl.dsp.submap('reset')");
        captured = false;
    }
    function leave(said) { release(); closed(said || ""); }
    function save() {
        if (!ready) return;
        if (keys) {
            if (!clash) KeyBinds.run(["give", pending.keys, target, row.name]);
            leave(clash ? "" : KC.caps(pending.keys).join("+") + " opens " + row.name);
            return;
        }
        const next = LK.withAlias(Settings.launcherAliases, target, field.text);
        if (!Settings.set("launcherAliases", next)) { refused = "Couldn’t save that"; return; }
        leave(LK.cleanAlias(field.text) ? "“" + LK.cleanAlias(field.text) + "” opens " + row.name : alias ? "Alias removed" : "");
    }
    function remove() {
        if (!own || KeyBinds.busy) return;
        KeyBinds.run(["take", target]);
        leave("Shortcut removed from " + row.name);
    }
    Component.onCompleted: begin()
    Component.onDestruction: release()
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "submap" || !assign.captured) return;
            if (String(event.data || "") === "kuwai_capture") assign.captureSeen = true;
            else if (assign.captureSeen) { assign.captured = false; assign.leave(""); }
        }
    }
    Item {
        id: catcher
        Accessible.role: Accessible.EditableText
        Accessible.name: assign.keys ? "New shortcut for " + (assign.row.name || "") : ""
        Accessible.description: assign.note
        Keys.onPressed: event => {
            event.accepted = true;
            const bare = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier | Qt.ShiftModifier));
            if (bare && event.key === Qt.Key_Escape) { assign.leave(""); return; }
            if (event.isAutoRepeat) return;
            if (bare && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) { assign.save(); return; }
            if (bare && (event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete)) { assign.remove(); return; }
            const chord = KC.chordOf(event.key, event.modifiers, event.nativeScanCode);
            if (chord) assign.pending = chord;
        }
        Keys.onReleased: event => { event.accepted = true; }
    }

    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.s5 * 2, Theme.sp(400))
        spacing: Theme.s4
        LauncherMark {
            anchors.horizontalCenter: parent.horizontalCenter
            readonly property real room: assign.height - title.height - plate.height - about.height - Theme.s4 * 4
            size: Math.max(0, Math.min(Theme.sp(Theme.assignMark), room))
            visible: size >= Theme.rowMark
            entry: assign.row
        }
        Label {
            id: title
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: (assign.keys ? "Shortcut for " : "Alias for ") + (assign.row.name || "")
            size: Theme.tTitle3
            weight: Theme.wSemibold
        }
        Rectangle {
            id: plate
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(Theme.sp(220), caps.implicitWidth + Theme.s5)
            height: Theme.sp(44)
            radius: Theme.r2
            color: Theme.wash(1)
            border.width: assign.fault ? 1 : Theme.focusRingW
            border.color: assign.fault ? Theme.redText : Theme.focusRing
            Row {
                id: caps
                visible: assign.keys
                anchors.centerIn: parent
                spacing: Theme.s1
                Repeater {
                    model: KC.caps(assign.pending ? assign.pending.keys : assign.own ? assign.own.keys : "")
                    KeyCap { required property string modelData; text: modelData; size: Theme.tBody }
                }
                Label { visible: !assign.pending && !assign.own; text: "Press keys"; size: Theme.tBody; color: Theme.textTertiary }
            }
            LineInput {
                id: field
                visible: !assign.keys
                anchors { left: parent.left; right: parent.right; leftMargin: Theme.s3; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                horizontalAlignment: TextInput.AlignHCenter
                color: Theme.textPrimary
                selectionColor: Qt.alpha(Theme.accent, 0.45)
                selectedTextColor: Theme.textPrimary
                font.family: Theme.fontText
                font.pixelSize: Theme.sp(Theme.tCallout)
                cursorDelegate: SpringCaret { color: Theme.accent }
                Accessible.name: "Alias for " + (assign.row.name || "")
                Accessible.description: assign.note
                onTextChanged: assign.refused = ""
                Keys.onPressed: event => {
                    if (field.inputMethodComposing || Readline.handleKey(field, event)) return;
                    if (event.key === Qt.Key_Escape) assign.leave("");
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { if (!event.isAutoRepeat) assign.save(); }
                    else if (event.key !== Qt.Key_Tab && event.key !== Qt.Key_Up && event.key !== Qt.Key_Down) return;
                    event.accepted = true;
                }
                Label { visible: field.text === "" && !field.inputMethodComposing; anchors.centerIn: parent; text: "A few letters"; size: Theme.tBody; color: Theme.textSecondary }
            }
        }
        Label {
            id: about
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: assign.note
            size: Theme.tSub
            color: assign.fault ? Theme.redText : Theme.textSecondary
        }
    }
}
