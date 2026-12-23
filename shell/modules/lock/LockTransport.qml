import QtQuick
import qs.config
import qs.components
import "lockKeys.mjs" as LockKeys

Row {
    id: transport
    property var player: null
    property color ink: "white"
    property real keySize: 34
    spacing: 2
    property bool keyed: false
    property int last: 1
    readonly property var able: { const p = transport.player; return [!!p && p.canGoPrevious, !!p && p.canTogglePlaying, !!p && p.canGoNext]; }
    readonly property int stop: LockKeys.stop(last, able, 1)
    function focusAt(i) { const b = buttons.itemAt(i); if (b) b.forceActiveFocus(Qt.TabFocusReason); }
    Keys.forwardTo: [presses]
    PressKeys {
        id: presses
        command: e => {
            const to = LockKeys.across(e.key, transport.last, transport.able);
            if (to >= 0) transport.focusAt(to);
            return to >= 0;
        }
    }
    Repeater {
        id: buttons
        model: ["previous", "toggle", "next"]
        Rectangle {
            id: b
            required property int index
            required property string modelData
            readonly property bool big: modelData === "toggle"
            readonly property string g: modelData === "previous" ? "skip-back" : modelData === "next" ? "skip-forward" : transport.player && transport.player.isPlaying ? "pause" : "play"
            readonly property bool ok: !!transport.player && (modelData === "previous" ? transport.player.canGoPrevious : modelData === "next" ? transport.player.canGoNext : transport.player.canTogglePlaying)
            function press() {
                const p = transport.player;
                if (!p || !ok) return;
                if (modelData === "previous") p.previous();
                else if (modelData === "next") p.next();
                else p.togglePlaying();
            }
            width: Theme.sp(transport.keySize); height: width; radius: width / 2
            opacity: b.ok ? 1 : 0.35
            color: bArea.containsMouse ? Theme.wash(4) : "transparent"
            scale: bArea.pressed ? Theme.pressScaleSmall : 1
            Behavior on scale { NumberAnimation { duration: bArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Icon { anchors.centerIn: parent; color: transport.ink; name: b.g; style: "fill"; size: Theme.sp(transport.keySize * (b.big ? 0.65 : 0.5)) }
            MouseArea { id: bArea; anchors.fill: parent; enabled: b.ok; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.press() }
            activeFocusOnTab: activeFocus || b.ok && b.index === transport.stop
            onActiveFocusChanged: { transport.keyed = activeFocus; if (activeFocus) transport.last = index; }
            onOkChanged: if (!ok && activeFocus) transport.focusAt(transport.stop)
            FocusRing {}
            Accessible.role: Accessible.Button
            Accessible.name: b.big ? (transport.player && transport.player.isPlaying ? "Pause" : "Play") : b.modelData === "previous" ? "Previous track" : "Next track"
            Accessible.onPressAction: b.press()
        }
    }
}
