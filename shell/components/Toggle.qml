// An on/off switch, Apple's: a 42×26 track that turns green, a white knob
// that slides on the fast spring and stretches a little while pressed.
// The parent applies `toggled()`; `on` is only shown.
//
//   Toggle { on: Settings.clock24; onToggled: Settings.set("clock24", !Settings.clock24) }
import QtQuick
import qs.config
import "../services/change.mjs" as Change
import "../services/controlsRegistry.mjs" as ControlRegistry

Item {
    id: t
    property bool on: false
    property bool enabled: true
    property string label: ""         // what it switches, for screen readers
    property string agentRef: ""
    property string agentPanel: ""
    property string agentGroup: ""
    property string agentConfirm: ""
    property bool agentSecret: false
    property bool agentHidden: false
    property bool agentUntrusted: false
    property string _regId: ""
    signal toggled()
    signal changeRequested(var value, var details)

    function request(value, reason, source) {
        if (!t.enabled) return false;
        const next = value === undefined ? !t.on : !!value;
        const details = Change.details(reason || "program", source || "person");
        t.changeRequested(next, details);
        if (details.cancelled) return false;
        if (next !== t.on) t.toggled();
        return true;
    }

    Component.onCompleted: {
        t._regId = ControlRegistry.registerControl(t, {
            role: "switch",
            name: () => t.Accessible.name,
            value: () => t.on,
            enabled: () => t.enabled,
            actions: ["toggle", "set"],
            request: (v, r, s) => t.request(v, r, s),
            invokeAction: (act, args, src) => act === "set" && args && args.value !== undefined
                ? t.request(!!args.value, "program", src)
                : t.request(!t.on, "program", src),
        });
    }
    Component.onDestruction: ControlRegistry.unregisterControl(t._regId)

    implicitWidth: 42
    implicitHeight: Math.max(26, Theme.controlMin)
    opacity: enabled ? 1 : 0.4

    Spring { id: k; tier: Theme.springFast; target: t.on ? 1 : 0; Component.onCompleted: settle() }

    Rectangle {
        anchors.centerIn: parent
        width: parent.width; height: 26
        radius: height / 2
        color: Qt.tint(Theme.wash(3), Qt.alpha(Theme.lively(Theme.green), Math.max(0, Math.min(1, k.value))))
    }
    // The knob: Apple's pressed stretch is 19/16 of its width (22 → 26 px),
    // with a soft shadow under it so it sits on the track rather than in it.
    Rectangle {
        x: knob.x; y: knob.y + 1
        width: knob.width; height: knob.height
        radius: knob.radius
        color: Theme.shadow(0.22)
    }
    Rectangle {
        id: knob
        property real stretch: area.pressed && !Theme.reduceMotion ? 22 * (19 / 16 - 1) : 0
        Behavior on stretch { NumberAnimation { duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        width: 22 + stretch
        height: 22
        radius: 11
        y: (t.height - height) / 2
        x: 2 + (t.width - 4 - width) * k.value
        color: Theme.white
    }
    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: Settings.largerTargets ? 0 : -4
        enabled: t.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: t.request(!t.on, "press", "person")
    }

    // Keyboard and screen readers: a switch; Space/Enter flips it.
    activeFocusOnTab: t.enabled
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: t.on
    // Named by its own label, else the SettingsRow it sits in.
    Accessible.name: {
        if (t.label) return t.label;
        for (let p = t.parent, k = 0; p && k < 4; p = p.parent, k++)
            if (typeof p.label === "string" && p.label) return p.label;
        return "";
    }
    Accessible.onToggleAction: if (t.enabled) t.request(!t.on, "program", "person")
    Accessible.onPressAction: if (t.enabled) t.request(!t.on, "program", "person")
    Keys.onPressed: e => { if (t.enabled && (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) { t.request(!t.on, "key", "person"); e.accepted = true; } }
    FocusRing { cornerRadius: 13 }
}
