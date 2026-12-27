import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/keychord.mjs" as KC
import "../../services/shortcutMeta.mjs" as SM
import "../../services/readline.mjs" as Readline

Column {
    id: page
    spacing: 18

    property string filter: ""
    property string query: ""
    property string jumped: ""
    property Item returnTo: null
    property string returnAid: ""
    property Item typeTarget: field
    property RowWindow rows: RowWindow { scope: page; live: page.visible }
    function focusRow(test) {
        const row = page.rows.held.rows.find(test);
        return !!row && row.enter();
    }
    function settle() {
        if (page.returnAid) { const aid = page.returnAid; page.returnAid = ""; page.focusRow(r => r.entry.aid === aid); }
        else if (page.jumped && page.filter === page.jumped) page.focusRow(r => r.target);
    }
    Connections { target: KeyBinds; function onEntriesChanged() { Qt.callLater(page.settle); } }
    property bool captured: false
    property bool captureSeen: false
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "submap" || !page.captured) return;
            if (String(event.data || "") === "kuwai_capture") page.captureSeen = true;
            else if (page.captureSeen) { page.captured = false; page.captureSeen = false; page.stop(true); }
        }
    }
    readonly property var groups: KC.groupsOf(KeyBinds.entries, filter)

    Component.onCompleted: { KeyBinds.load(); take(); }
    Component.onDestruction: stop(false)
    onVisibleChanged: if (!visible) stop(false)
    onQueryChanged: take()
    function take() {
        if (!query) return;
        jumped = query;
        field.text = query;
        Qt.callLater(page.settle);
        Qt.callLater(() => { Island.shortcutsQuery = ""; });
    }

    function edit(e, from) {
        if (!e || e.fixed || KeyBinds.busy) return;
        returnTo = from || null;
        returnAid = from ? e.aid : "";
        KeyBinds.editing = e.aid;
        KeyBinds.pending = null;
        KeyBinds.error = "";
        captured = true;
        captureSeen = false;
        Hyprland.dispatch("hl.dsp.submap('kuwai_capture')");
        catcher.forceActiveFocus();
    }
    function release() {
        if (captured) Hyprland.dispatch("hl.dsp.submap('reset')");
        captured = false;
    }
    function stop(refocus) {
        release();
        returnAid = "";
        if (!KeyBinds.editing) return;
        KeyBinds.editing = "";
        KeyBinds.pending = null;
        if (refocus && returnTo) returnTo.forceActiveFocus();
    }
    function save() {
        if (!KeyBinds.canSave) return;
        release();
        KeyBinds.save();
        if (returnTo) returnTo.forceActiveFocus();
    }
    function none() {
        const e = KeyBinds.editEntry;
        if (!e || !e.keys || KeyBinds.busy) return;
        const keyed = !!returnTo;
        stop(true);
        if (keyed) returnAid = e.aid;
        KeyBinds.none(e);
    }
    function chordText(keys) { return KC.caps(keys).join("+"); }
    function rowDetail(e) {
        if (KeyBinds.editing === e.aid) {
            const p = KeyBinds.pending, c = KeyBinds.clash;
            if (!p) return "Press the new keys · esc cancels" + (e.keys && e.text !== "Lock" ? " · ⌫ leaves it without one" : "");
            if (p.why) return p.why;
            if (c && c.kind === "same") return "That's already its shortcut";
            if (c && c.kind === "kuwai") return "Now “" + c.text + "”: Replace leaves that one without a shortcut";
            if (c) return c.text ? "Taken by “" + c.text + "”, which can't be moved from here" : "Taken by a shortcut of your own";
            return "↵ saves · esc cancels";
        }
        const t = e.custom ? KeyBinds.takenBy(e) : null;
        return [e.sub, e.keys ? "" : "No shortcut",
                e.custom ? "Yours; default " + chordText(e.def) + (t ? " (now “" + t.text + "”)" : "") : "",
                e.fixed ? "Held, so it stays as it is" : ""].filter(x => x).join(" · ");
    }

    Item {
        id: catcher
        width: 0; height: 0
        Accessible.role: Accessible.EditableText
        Accessible.name: KeyBinds.editEntry ? "New shortcut for " + KeyBinds.editEntry.text : ""
        Accessible.description: KeyBinds.editEntry ? page.rowDetail(KeyBinds.editEntry) : ""
        onActiveFocusChanged: if (!activeFocus && KeyBinds.editing) lost.restart()
        Keys.onPressed: ev => {
            ev.accepted = true;
            const bare = !(ev.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier | Qt.ShiftModifier));
            if (bare && ev.key === Qt.Key_Escape) { page.stop(true); return; }
            if (bare && (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && KeyBinds.pending) { page.save(); return; }
            if (bare && (ev.key === Qt.Key_Backspace || ev.key === Qt.Key_Delete)) { if (KeyBinds.editEntry && KeyBinds.editEntry.text !== "Lock") page.none(); return; }
            if (ev.isAutoRepeat) return;
            const c = KC.chordOf(ev.key, ev.modifiers, ev.nativeScanCode);
            if (c) KeyBinds.pending = c;
        }
        Keys.onReleased: ev => { ev.accepted = true; }
    }
    Timer { id: lost; interval: 250; onTriggered: if (!catcher.activeFocus) page.stop(false) }

    SettingsGroup {
        SettingsRow {
            label: "Find a shortcut"
            detail: !KeyBinds.loaded ? "Reading your shortcuts…"
                : KeyBinds.failed || !KeyBinds.entries.length ? "Couldn't read your shortcuts"
                : KeyBinds.entries.length + " shortcuts" + (KeyBinds.changed ? ", " + KeyBinds.changed + " of them yours" : ", all as they came")
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredWidth: Theme.sp(180)
                Layout.maximumWidth: Theme.sp(180)
                implicitHeight: Theme.sp(30)
                radius: Theme.r1
                color: field.activeFocus ? Theme.wash(3) : Theme.wash(1)
                border.width: field.activeFocus ? Theme.focusRingW : 1
                border.color: field.activeFocus ? Theme.focusRing : Theme.edge(0)
                LineInput {
                    id: field
                    anchors { fill: parent; leftMargin: Theme.s3; rightMargin: Theme.s3 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.textPrimary
                    selectionColor: Qt.alpha(Theme.accent, 0.4)
                    font.family: Theme.fontText
                    font.pixelSize: Theme.sp(Theme.tSub)
                    activeFocusOnTab: true
                    onTextChanged: page.filter = text
                    Keys.onPressed: ev => {
                        if (field.inputMethodComposing) return;
                        if (ev.key === Qt.Key_Escape && text !== "") { text = ""; ev.accepted = true; }
                        else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_Down) ev.accepted = true;
                        else Readline.handleKey(field, ev);
                    }
                    Label {
                        visible: field.text === "" && !field.inputMethodComposing
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Name, app or keys"
                        size: Theme.tSub
                        color: Theme.textSecondary
                    }
                    Accessible.name: "Find a shortcut"
                }
            }
        }
        SettingsRow {
            visible: KeyBinds.changed > 0
            label: "Your shortcuts"
            detail: KeyBinds.changed === 1 ? "One changed by you" : KeyBinds.changed + " changed by you"
            Button { height: Theme.sp(30); size: Theme.tSub; kind: "secondary"; text: "Reset all"; enabled: !KeyBinds.busy; onClicked: KeyBinds.resetAll() }
        }
        SettingsRow {
            visible: KeyBinds.error !== ""
            label: KeyBinds.error
        }
    }

    SettingsGroup {
        visible: KeyBinds.replaced !== ""
        title: "Replaced by your own config"
        Repeater {
            model: KeyBinds.replaced ? KeyBinds.replaced.split("\n") : []
            SettingsRow {
                required property var modelData
                readonly property var parts: String(modelData).replace(/^[^:]*:\s*/, "").split(/\s*←\s*replaced by\s*/)
                readonly property string was: String(parts[0] || "").replace(/^\[[^\]]*\]\s*/, "")
                readonly property string now: String(parts[1] || "").replace(/^\[[^\]]*\]\s*/, "")
                label: now ? now + " · was “" + was + "”" : was
                detail: page.chordText(String(modelData).replace(/:.*$/, ""))
            }
        }
    }

    Label {
        visible: KeyBinds.loaded && page.groups.length === 0 && page.filter.trim() !== ""
        width: parent.width
        wrapMode: Text.Wrap
        text: "No shortcut matches “" + page.filter.trim() + "”"
        size: Theme.tSub
        color: Theme.textTertiary
    }

    Repeater {
        model: ScriptModel { values: page.groups; objectProp: "group" }
        SettingsGroup {
            id: grp
            required property var modelData
            title: modelData.group
            Repeater {
                model: ScriptModel { values: grp.modelData.items; objectProp: "aid" }
                LazyRow {
                    id: r
                    required property var modelData
                    readonly property var entry: modelData
                    readonly property bool on: KeyBinds.editing === modelData.aid
                    readonly property bool target: page.jumped !== "" && page.filter === page.jumped && String(modelData.text || "").toLowerCase() === page.jumped.toLowerCase()
                    window: page.rows
                    keep: on
                    stops: !modelData.fixed
                    name: modelData.text
                    description: page.rowDetail(modelData)
                    row: ShortcutRow {
                        entry: r.modelData
                        first: r.Positioner.isFirstItem
                        target: r.target
                        label: r.name
                        detail: r.description
                        Repeater {
                            model: r.on ? (KeyBinds.pending ? KC.caps(KeyBinds.pending.keys) : []) : KC.caps(r.modelData.keys)
                            KeyCap { required property var modelData; text: modelData }
                        }
                        Label {
                            visible: r.on && !KeyBinds.pending
                            text: "…"
                            size: Theme.tBody
                            color: Theme.textTertiary
                        }
                        Loader {
                            active: r.on
                            visible: active
                            sourceComponent: RowLayout {
                                spacing: Theme.s1
                                Button { height: Theme.sp(30); size: Theme.tSub; primary: true; enabled: KeyBinds.canSave; text: KeyBinds.clash && KeyBinds.clash.kind === "kuwai" ? "Replace" : "Save"; onClicked: page.save() }
                                Button { visible: !!r.modelData.keys && r.modelData.text !== "Lock"; height: Theme.sp(30); size: Theme.tSub; kind: "quiet"; text: "None"; onClicked: page.none() }
                                Button { height: Theme.sp(30); size: Theme.tSub; kind: "quiet"; text: "Cancel"; onClicked: page.stop(true) }
                            }
                        }
                        Loader {
                            active: !r.modelData.fixed
                            visible: active && !r.on
                            sourceComponent: RowLayout {
                                spacing: Theme.s1
                                Button {
                                    id: change
                                    height: Theme.sp(30); size: Theme.tSub; kind: "secondary"
                                    text: r.modelData.keys ? "Change" : "Set"
                                    label: (r.modelData.keys ? "Change the shortcut for " : "Set a shortcut for ") + r.modelData.text
                                    enabled: !KeyBinds.busy
                                    onClicked: page.edit(r.modelData, change)
                                }
                                Loader {
                                    active: !!r.modelData.custom
                                    visible: active
                                    sourceComponent: Button {
                                        height: Theme.sp(30); size: Theme.tSub; kind: "quiet"
                                        text: "Default"
                                        label: "Default shortcut for " + r.modelData.text
                                        enabled: !KeyBinds.busy
                                        onClicked: { page.returnAid = r.modelData.aid; KeyBinds.reset(r.modelData); }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component ShortcutRow: Item {
        id: sr
        property string label
        property string detail
        property var entry: null
        property bool first: false
        property bool found: false
        property bool target: false
        property real pulseK: 0
        function pulse() { if (!Theme.reduceMotion) pulseIn.restart(); }
        default property alias control: slot.data
        width: parent ? parent.width : 480
        readonly property bool stacked: slot.implicitWidth > width * 0.48
        height: Math.max(Theme.sp(detail ? 60 : Theme.rowMin), stacked ? txt.implicitHeight + slot.implicitHeight + 32 : Math.max(txt.implicitHeight, slot.implicitHeight) + 24)
        Accessible.role: Accessible.Grouping
        Accessible.name: label
        Accessible.description: detail
        NumberAnimation { id: pulseIn; target: sr; property: "pulseK"; from: 1; to: 0; duration: Theme.breathOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        Rectangle {
            anchors { fill: parent; margins: 4 }
            radius: Theme.r1
            color: Theme.tint(Theme.accent, 0.14 + 0.1 * sr.pulseK)
            opacity: sr.found || sr.target || sr.pulseK > 0 ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.colorMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        }
        Rectangle {
            visible: !sr.first
            x: txt.x; width: parent.width - x; height: 1
            color: Theme.wash(1)
        }
        ShortcutMark {
            id: srMark
            x: 14
            y: sr.stacked ? txt.y + (Theme.sp(20) - height) / 2 : (sr.height - height) / 2
            entry: sr.entry
        }
        Column {
            id: txt
            height: implicitHeight
            x: srMark.x + srMark.width + Theme.s3
            width: Math.max(0, sr.stacked ? sr.width - x - 14 : slot.x - x - 16)
            y: sr.stacked ? 12 : (sr.height - height) / 2
            spacing: 2
            Label { width: parent.width; wrapMode: Text.Wrap; text: sr.label; size: Theme.tBody; weight: Theme.wMedium }
            Label { visible: sr.detail !== ""; width: parent.width; wrapMode: Text.Wrap; text: sr.detail; size: Theme.tFootnote; color: Theme.textTertiary }
        }
        RowLayout {
            id: slot
            x: sr.width - width - 14
            y: sr.stacked ? txt.y + txt.height + 8 : (sr.height - height) / 2
            width: Math.min(implicitWidth, Math.max(0, sr.width - 28))
            height: implicitHeight
        }
    }
}
