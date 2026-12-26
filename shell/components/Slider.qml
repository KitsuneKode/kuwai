// Fluid Functionalism's "scrubber" slider, horizontal or vertical (a fader).
//
//   ┌──────────────────────────┃─────────────┐
//   │ ☀ Brightness  ▓▓▓▓▓▓▓▓▓▓ ┃        30 % │   36px track, fill to the value,
//   └──────────────────────────┃─────────────┘   a 2px handle line at its edge
//
// Craft, from the FF spec: the fill is glued to the pointer while dragging
// (no spring: direct manipulation); a press on the track springs it to the
// pointer at once (moderate spring); outside changes glide there too. The handle line
// grows 2px taller and brightens 45% → 70% → 100% across rest / hover / drag;
// at the minimum a zero offset keeps it visible. The value brightens on
// hover. The hit area runs 8px past each edge. Wheel and two-finger scroll
// step it. `value` is 0..1 (or from..to); the parent applies `moved(v)`.
import QtQuick
import qs.config
import "../services/change.mjs" as Change
import "../services/controlsRegistry.mjs" as ControlRegistry

FocusScope {
    id: s

    property real value: 0
    property real from: 0
    property real to: 1
    property real stepSize: 0.01
    property bool vertical: false
    property string label
    property string glyph
    property string icon: ""
    property string name: label
    readonly property int percent: Math.round(norm(value) * 100)
    property string valueText: percent + "%"
    property color fillColor: Theme.wash(3)
    property bool dim: false                  // muted: the fill goes quiet
    property string agentRef: ""
    property string agentPanel: ""
    property string agentGroup: ""
    property string agentConfirm: ""
    property bool agentSecret: false
    property bool agentHidden: false
    property bool agentUntrusted: false
    property string _regId: ""
    signal moved(real value)
    signal changeRequested(var value, var details)
    // Right-click: a secondary action on the whole track (audio: mute), as
    // in Omarchy's PanelSlider. Dragging stays on the left button.
    signal rightClicked()

    function request(v, reason, source) {
        if (!s.enabled) return false;
        const lo = Math.min(s.from, s.to), hi = Math.max(s.from, s.to);
        const clamped = Math.max(lo, Math.min(hi, Number(v)));
        if (!Number.isFinite(clamped)) return false;
        const details = Change.details(reason || "program", source || "person");
        s.changeRequested(clamped, details);
        if (details.cancelled) return false;
        s.moved(clamped);
        return true;
    }

    Component.onCompleted: {
        s._regId = ControlRegistry.registerControl(s, {
            role: "slider",
            name: () => s.name,
            value: () => s.value,
            enabled: () => s.enabled,
            actions: ["set", "increase", "decrease"],
            request: (v, r, src) => s.request(v, r, src),
            invokeAction: (act, args, src) => {
                if (act === "increase") return s.nudge(1, "program", src);
                if (act === "decrease") return s.nudge(-1, "program", src);
                if (args && args.value !== undefined) return s.request(args.value, "program", src);
                return false;
            },
        });
    }
    Component.onDestruction: ControlRegistry.unregisterControl(s._regId)

    readonly property bool active: area.pressed
    readonly property bool hot: area.containsMouse || area.pressed

    implicitWidth: vertical ? 44 : 240
    implicitHeight: vertical ? 180 : Math.max(Theme.controlMin, 36)

    function norm(v) { return to === from ? 0 : Math.max(0, Math.min(1, (v - from) / (to - from))); }
    function denorm(f) {
        let v = from + f * (to - from);
        if (stepSize > 0) v = Math.round(v / stepSize) * stepSize;
        return Math.max(Math.min(from, to), Math.min(Math.max(from, to), v));
    }

    // Shown fraction: glued while dragging, sprung otherwise.
    Spring { id: shown; tier: Theme.springModerate; epsilon: 0.001; Component.onCompleted: snap(s.norm(s.value)) }
    onValueChanged: if (!area.pressed) shown.target = norm(value)

    readonly property real length: vertical ? height : width
    readonly property real zeroOffset: 17
    readonly property real fillLen: Math.max(zeroOffset, zeroOffset + (length - zeroOffset) * shown.value)

    Rectangle {
        id: track
        anchors.fill: parent
        radius: s.vertical ? 14 : Theme.r3
        color: Theme.ink(s.hot ? 0.08 : 0.065)
        border.width: 1
        border.color: Theme.edge(0)
        clip: true
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }

        Rectangle {
            x: 0
            y: s.vertical ? parent.height - height : 0
            width: s.vertical ? parent.width : s.fillLen
            height: s.vertical ? s.fillLen : parent.height
            radius: track.radius
            color: s.fillColor
            visible: shown.value > 0.002
            opacity: s.dim ? 0.45 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
        }

        // The handle: a 2px line at the fill's edge.
        Rectangle {
            readonly property real inset: s.hot ? 7 : 8
            visible: s.enabled || shown.value > 0.002
            x: s.vertical ? inset : s.fillLen - 7
            y: s.vertical ? parent.height - s.fillLen + 5 : inset
            width: s.vertical ? parent.width - inset * 2 : 2
            height: s.vertical ? 2 : parent.height - inset * 2
            radius: 1
            color: Theme.ink(s.active ? 1 : s.hot ? 0.7 : 0.45)
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        }

        // Horizontal: label (and glyph) on the left, value on the right.
        Row {
            visible: !s.vertical
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 7
            Icon {
                visible: s.glyph !== "" || s.icon !== ""
                anchors.verticalCenter: parent.verticalCenter
                name: s.icon
                nerd: s.glyph
                size: Theme.sp(14)
                color: Theme.textPrimary
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: s.label
                size: Theme.tBody
                weight: Theme.wMedium
            }
        }
        Label {
            visible: !s.vertical
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: s.valueText
            size: Theme.tBody
            rounded: true
            weight: Theme.wMedium
            tabular: true
            color: s.hot ? Theme.textPrimary : Theme.textSecondary
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        }
    }

    MouseArea {
        id: area
        Accessible.ignored: true
        anchors.fill: parent
        anchors.margins: -8                      // hit area 8px past each edge
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property bool dragged: false
        property bool caught: false
        property real downAt: 0
        property real downValue: 0

        function fractionAt(mx, my) {
            const p = s.vertical ? (s.height + 8 - my) : (mx - 8);
            return Math.max(0, Math.min(1, (p - s.zeroOffset) / Math.max(1, s.length - s.zeroOffset)));
        }
        onPressed: mouse => {
            dragged = caught = false;
            if (mouse.button === Qt.RightButton) { s.rightClicked(); return; }
            const f = fractionAt(mouse.x, mouse.y);
            downAt = s.vertical ? mouse.y : mouse.x;
            downValue = s.value;
            shown.target = f;
            s.request(s.denorm(f), "press", "person");
        }
        onPositionChanged: mouse => {
            if (!pressed || (pressedButtons & Qt.RightButton)) return;
            if (!dragged && Math.abs((s.vertical ? mouse.y : mouse.x) - downAt) < 2) return;
            dragged = true;
            const f = fractionAt(mouse.x, mouse.y);
            caught = caught || Math.abs(shown.value - f) * s.length < 8;
            if (caught) shown.snap(f);
            else shown.target = f;
            s.request(s.denorm(f), "drag", "person");
        }
        onReleased: mouse => {
            if (mouse.button !== Qt.RightButton && (dragged || s.value !== downValue)) shown.target = s.norm(s.value);
        }
        onCanceled: shown.target = s.norm(s.value)
        // Scrolling scrolls the page, not the slider under the pointer on its
        // way past (that set brightness to nothing while you scrolled
        // Controls): while a list it sits in is still moving, or the wheel
        // kept going to the page a moment ago, the wheel stays with the page.
        // Resting on the slider, the next notch moves it at once.
        onWheel: wheel => {
            const now = Date.now();
            if (s.pageMoving() || now - s.lastPassWheel < Theme.settleMs) {
                s.lastPassWheel = now;
                wheel.accepted = false;
                return;
            }
            const d = (wheel.angleDelta.y || -wheel.angleDelta.x) / 120;
            const f = Math.max(0, Math.min(1, s.norm(s.value) + d * Math.max(0.01, s.stepSize / Math.abs(s.to - s.from || 1)) * 5));
            s.request(s.denorm(f), "wheel", "person");
        }
    }
    property real lastPassWheel: 0
    function pageMoving() {
        for (let p = s.parent; p; p = p.parent)
            if (p.flicking !== undefined && p.moving) return true;
        return false;
    }

    // Keyboard and screen readers: ←→ (a fader: ↑↓) move it a twentieth, Shift a
    // fifth; Home/End to the ends. ↑↓ on a slider lying flat go to the next row.
    Item {
        id: stop
        readonly property var shownPercent: /^(\d{1,3})\s?%$/.exec(s.valueText)
        property int value: shownPercent ? Math.min(100, Number(shownPercent[1])) : s.percent
        property int minimumValue: 0
        property int maximumValue: 100
        anchors.fill: parent
        focus: true
        activeFocusOnTab: s.enabled
        Accessible.role: Accessible.Slider
        Accessible.name: s.name
        Accessible.onIncreaseAction: s.nudge(1)
        Accessible.onDecreaseAction: s.nudge(-1)
        Keys.forwardTo: [sliderKeys]
        Spoken { id: spoken; live: stop.activeFocus; text: stop.shownPercent ? "" : s.valueText; wait: Theme.settleMs }
        FocusRing { cornerRadius: track.radius }
    }
    function nudge(dir, reason, source) {
        const span = s.to - s.from, step = Math.max(Math.abs(s.stepSize), Math.abs(span) / 20) * (span < 0 ? -1 : 1);
        return s.request(s.value + dir * step, reason || "program", source || "person");
    }
    SliderKeys {
        id: sliderKeys
        readonly property real span: s.to - s.from
        vertical: s.vertical
        step: Math.max(Math.abs(s.stepSize), Math.abs(span) / 20) * (span < 0 ? -1 : 1)
        bigStep: Math.max(Math.abs(s.stepSize), Math.abs(span) / 5) * (span < 0 ? -1 : 1)
        onStepped: by => s.request(s.value + by, "key", "person")
        onEnded: last => s.request(last ? s.to : s.from, "key", "person")
    }
}
