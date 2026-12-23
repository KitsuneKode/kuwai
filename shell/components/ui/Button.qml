// kuwai's one button. Primary (accent) · secondary · danger are the raised
// plate (components/RaisedButton); quiet is text on a hover wash, for the
// third action in a row ("Later", "Details").
//
//   Button { text: "Update 31"; onClicked: … }
//   Button { text: "Keep mine"; kind: "secondary" }
//   Button { text: "Details"; kind: "quiet" }
//   Button { primary: true; … }                  (the older API, same as kind: "primary")
//   Button { kind: "quiet"; glyph: "…"; label: "Check again"; busy: checking }
//                                                 an icon button (shadcn's size="icon"): square,
//                                                 `label` names it for screen readers and its tip
//   Button { kind: "quiet"; glyph: "…"; tone: Theme.orange; text: "Line 12" }
//                                                 a quiet action whose mark carries a state's colour
import QtQuick
import qs.config
import qs.components
import "../../services/change.mjs" as Change
import "../../services/controlsRegistry.mjs" as ControlRegistry

FocusScope {
    id: b
    property string text
    property string glyph: ""
    property string icon: ""
    property string iconStyle: "bold"
    property string kind: primary ? "primary" : "secondary"   // primary · secondary · danger · quiet
    property bool primary: false
    property bool enabled: true
    property bool elideText: false
    property int size: Theme.tBody
    property string label: ""               // what it does, when the face is only a glyph
    property color tone: Theme.textSecondary // quiet: the glyph's colour (a state's tone)
    property bool busy: false                // quiet: the glyph turns (a check running)
    property string agentRef: ""
    property string agentPanel: ""
    property string agentGroup: ""
    property string agentConfirm: ""
    property bool agentSecret: false
    property bool agentHidden: false
    property bool agentUntrusted: false
    property string _regId: ""
    readonly property bool iconOnly: text === "" && (glyph !== "" || icon !== "")
    readonly property bool hovered: !!face.item && face.item.lit
    signal clicked()
    signal changeRequested(var value, var details)

    function request(value, reason, source) {
        if (!b.enabled) return false;
        const details = Change.details(reason || "program", source || "person");
        b.changeRequested(true, details);
        if (details.cancelled) return false;
        b.clicked();
        return true;
    }

    Component.onCompleted: {
        b._regId = ControlRegistry.registerControl(b, {
            role: "button",
            name: () => b.label || b.text,
            enabled: () => b.enabled,
            actions: ["press"],
            request: (v, r, s) => b.request(v, r, s),
            invokeAction: (act, args, src) => b.request(true, "program", src),
        });
    }
    Component.onDestruction: ControlRegistry.unregisterControl(b._regId)

    implicitHeight: Math.max(Theme.controlMin, Theme.sp(34))
    implicitWidth: kind === "quiet" && iconOnly ? implicitHeight : face.implicitWidth

    Loader {
        id: face
        anchors.fill: parent
        focus: true
        sourceComponent: b.kind === "quiet" ? quietFace : raisedFace
    }
    Component {
        id: raisedFace
        RaisedButton {
            focus: true
            text: b.text; label: b.label; glyph: b.glyph; icon: b.icon; iconStyle: b.iconStyle; kind: b.kind; enabled: b.enabled; elideText: b.elideText; size: b.size
            onClicked: b.request(true, "press", "person")
        }
    }
    Component {
        id: quietFace
        Rectangle {
            focus: true
            readonly property bool lit: qArea.containsMouse
            Connections { target: b; function onBusyChanged() { if (!b.busy) qglyph.rotation = 0; } }
            implicitWidth: qrow.implicitWidth + 24
            radius: Math.min(height / 2, Theme.r3)
            color: qArea.containsMouse && b.enabled ? Theme.pill : "transparent"
            scale: qArea.pressed && b.enabled ? Theme.pressScale : 1
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            Behavior on scale { NumberAnimation { duration: (qArea.pressed && b.enabled) ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Row {
                id: qrow
                anchors.centerIn: parent
                spacing: 6
                Icon {
                    id: qglyph
                    visible: b.icon !== "" || b.glyph !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    name: b.icon
                    nerd: b.glyph
                    style: b.iconStyle
                    size: Theme.sp(b.iconOnly ? Math.max(b.size, Theme.glyphS) : b.size)
                    color: b.enabled ? b.tone : Theme.textTertiary
                    RotationAnimation on rotation { running: b.busy && !Theme.reduceMotion; loops: Animation.Infinite; from: 0; to: 360; duration: Theme.spinMs }
                }
                Label { visible: b.text !== ""; anchors.verticalCenter: parent.verticalCenter; text: b.text; size: b.size; weight: Theme.wMedium; color: b.enabled ? Theme.textSecondary : Theme.textTertiary }
            }
            MouseArea { id: qArea; anchors.fill: parent; hoverEnabled: true; enabled: b.enabled; cursorShape: Qt.PointingHandCursor; onClicked: b.request(true, "press", "person") }
            activeFocusOnTab: b.enabled
            Accessible.role: Accessible.Button
            Accessible.name: b.label || b.text
            Accessible.description: b.busy ? "busy" : ""
            Accessible.onPressAction: if (b.enabled) b.request(true, "program", "person")
            Keys.onPressed: e => { if (b.enabled && (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) { if (!e.isAutoRepeat) b.request(true, "key", "person"); e.accepted = true; } }
            FocusRing {}
        }
    }
    Tip { text: b.label; shown: b.kind === "quiet" && b.iconOnly && b.label !== "" && b.hovered; below: true }
}
