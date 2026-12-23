// One setting: its name (and a line of detail) on the left, its control on
// the right; a hairline above every row but the first in its group.
//
//   SettingsRow { label: "24-hour time"; Toggle { … } }
import QtQuick
import QtQuick.Layouts
import qs.config
import "../services/change.mjs" as Change
import "../services/controlsRegistry.mjs" as ControlRegistry
import "../services/keynav.mjs" as Nav

Item {
    id: row
    property string label
    property string detail
    // The setting this row changes (config/Settings): a ↺ beside the control
    // when it isn't the default, to put the default back.
    property string key: ""
    property var keys: []
    property bool altered: false
    readonly property var owned: keys.length ? keys : key !== "" ? [key] : []
    readonly property bool changed: altered || owned.some(k => !Settings.isDefault(k))
    signal restored()
    property string agentRef: ""
    property string agentPanel: ""
    property string agentGroup: ""
    property string agentConfirm: ""
    property bool agentSecret: false
    property bool agentHidden: false
    property bool agentUntrusted: false
    property string _regId: ""
    property Component lead: null
    property bool first: row.Positioner.isFirstItem
    readonly property real leadRoom: lead ? leadBox.width + Theme.s3 : 0
    signal changeRequested(var value, var details)

    function requestReset(reason, source) {
        if (row.altered) { row.restored(); return true; }
        if (row.keys && row.keys.length) { Settings.resetAll(row.keys.filter(k => !Settings.isDefault(k))); return true; }
        if (!row.key || Settings.isDefault(row.key)) return false;
        const details = Change.details(reason || "program", source || "person");
        row.changeRequested(Settings.defaultOf(row.key), details);
        if (details.cancelled) return false;
        Settings.reset(row.key);
        return true;
    }

    Component.onCompleted: {
        if (!row.key) return;
        row._regId = ControlRegistry.registerControl(row, {
            role: "button",
            name: () => "Reset " + row.label + " to the default",
            enabled: () => resetMark.changed,
            actions: ["reset"],
            request: (v, r, s) => row.requestReset(r, s),
            invokeAction: (act, args, src) => row.requestReset("program", src),
        });
    }
    Component.onDestruction: ControlRegistry.unregisterControl(row._regId)
    // For a screen reader only: sighted, the ↺ beside the control says it.
    readonly property string provenance: changed ? "Changed from the default" : ""
    Accessible.role: Accessible.Grouping
    Accessible.name: label
    Accessible.description: detail + (provenance ? ". " + provenance : "")
    default property alias control: slot.data
    width: parent ? parent.width : 480
    // Full help wraps. Constrained controls move below it without conflicting anchors.
    readonly property bool stacked: slot.implicitWidth > width * 0.48
    height: Math.max(Theme.sp(detail ? 60 : Theme.rowMin), stacked ? text.implicitHeight + slot.implicitHeight + 32 : Math.max(text.implicitHeight, slot.implicitHeight) + 24)

    // Found by the Settings search (SettingsPanel.markFound): a soft accent
    // wash while the search points here, and one pulse when you go to it
    // (it says "this one" where the page scrolled to). Inset 4 px in the
    // group's 12 px corners, so 8 px: concentric.
    property bool found: false
    property real pulseK: 0
    function firstStop(it) {
        for (const c of it.children) {
            if (!c.visible || c.enabled === false) continue;
            if (c.activeFocusOnTab) return c;
            const d = row.firstStop(c);
            if (d) return d;
        }
        return null;
    }
    function optionFor(it, id) {
        for (const c of it.children) {
            const list = c.options;
            if (list && typeof list.length === "number") {
                for (let i = 0; i < list.length; i++) if (list[i] && String(list[i].id) === id) return list[i];
            }
            const d = row.optionFor(c, id);
            if (d) return d;
        }
        return null;
    }
    function defaultText() {
        const d = Settings.defaultOf(row.key);
        if (typeof d === "boolean") return d ? "On" : "Off";
        if (d === undefined || d === null || typeof d === "object") return "";
        const o = row.optionFor(slot, String(d));
        return o && o.label ? String(o.label) : "";
    }
    function pulse() { if (!Theme.reduceMotion) pulseIn.restart(); }
    NumberAnimation { id: pulseIn; target: row; property: "pulseK"; from: 1; to: 0; duration: Theme.breathOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    Rectangle {
        anchors { fill: parent; margins: 4 }
        radius: Theme.r1
        color: Theme.tint(Theme.accent, 0.14)
        opacity: row.found ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Theme.colorMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    }
    Rectangle {
        anchors { fill: parent; margins: 4 }
        radius: Theme.r1
        color: Theme.tint(Theme.accent, 0.24)
        opacity: row.pulseK
        visible: opacity > 0.01
    }

    Rectangle {
        visible: !row.first
        x: 14 + row.leadRoom; width: parent.width - x; height: 1 / Theme.pixelRatio(this)
        color: Theme.wash(1)
    }
    Loader {
        id: leadBox
        active: !!row.lead
        sourceComponent: row.lead
        x: 14
        y: row.stacked ? text.y : (row.height - height) / 2
    }
    Column {
        id: text
        height: implicitHeight
        x: 14 + row.leadRoom
        width: Math.max(0, row.stacked ? row.width - row.leadRoom - (resetMark.visible ? 54 : 28) : (resetMark.visible ? resetMark.x : slot.x) - x - 16)
        y: row.stacked ? 12 : (row.height - height) / 2
        spacing: 2
        Label { width: parent.width; wrapMode: Text.Wrap; text: row.label; size: Theme.tBody }
        Label { visible: row.detail !== ""; width: parent.width; wrapMode: Text.Wrap; text: row.detail; size: Theme.tFootnote; color: Theme.textTertiary }
    }
    Icon {
        id: resetMark
        readonly property bool changed: row.changed
        readonly property string defaultLabel: changed && row.key !== "" ? row.defaultText() : ""
        visible: changed
        x: row.stacked ? row.width - width - 14 : slot.x - width - 10
        y: row.stacked ? text.y : (row.height - height) / 2
        name: "arrow-counter-clockwise"
        size: Theme.sp(15)
        color: resetArea.containsMouse ? Theme.textPrimary : Theme.textTertiary
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        MouseArea {
            id: resetArea
            anchors.fill: parent; anchors.margins: -6
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: row.requestReset("press", "person")
        }
        Tip { text: resetMark.defaultLabel ? "Back to the default (" + resetMark.defaultLabel + ")" : "Back to the default"; shown: resetArea.containsMouse; below: true }
        Accessible.role: Accessible.Button
        Accessible.name: "Reset " + row.label + " to the default"
        activeFocusOnTab: changed
        Accessible.onPressAction: row.requestReset("program", "person")
        Keys.onPressed: e => {
            Nav.press(e, () => {
                const next = row.firstStop(slot);
                if (row.requestReset("key", "person") && next) next.forceActiveFocus(Qt.TabFocusReason);
            });
        }
        FocusRing { cornerRadius: Theme.r1 }
    }
    RowLayout {
        id: slot
        x: row.width - width - 14
        y: row.stacked ? text.y + text.height + 8 : (row.height - height) / 2
        width: Math.min(implicitWidth, Math.max(0, row.width - 28))
        height: implicitHeight
    }
}
