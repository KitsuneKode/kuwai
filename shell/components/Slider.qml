// Fluid Functionalism's "scrubber" slider, horizontal or vertical (a fader).
//
//   ┌──────────────────────────┃─────────────┐
//   │ ☀ Brightness  ▓▓▓▓▓▓▓▓▓▓ ┃        30 % │   36px track, fill to the value,
//   └──────────────────────────┃─────────────┘   a 2px handle line at its edge
//
// Craft, from the FF spec: the fill is glued to the pointer while dragging
// (no spring: direct manipulation); a click on the track springs it to the
// click (moderate spring); outside changes glide there too. The handle line
// grows 2px taller and brightens 45% → 70% → 100% across rest / hover / drag;
// at the minimum a zero offset keeps it visible. The value brightens on
// hover. The hit area runs 8px past each edge. Wheel and two-finger scroll
// step it. `value` is 0..1 (or from..to); the parent applies `moved(v)`.
import QtQuick
import qs.config

Item {
    id: s

    property real value: 0
    property real from: 0
    property real to: 1
    property real stepSize: 0.01
    property bool vertical: false
    property string label
    property string glyph
    property string icon: ""
    property string valueText: Math.round(norm(value) * 100) + "%"
    property color fillColor: Theme.wash(3)
    property bool dim: false                  // muted: the fill goes quiet
    signal moved(real value)
    // Right-click: a secondary action on the whole track (audio: mute), as
    // in Omarchy's PanelSlider. Dragging stays on the left button.
    signal rightClicked()

    readonly property bool active: area.pressed
    readonly property bool hot: area.containsMouse || area.pressed

    implicitWidth: vertical ? 44 : 240
    implicitHeight: vertical ? 180 : 36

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
        color: Qt.rgba(1, 1, 1, s.hot ? 0.08 : 0.065)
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
            visible: shown.value > 0.002
            x: s.vertical ? inset : s.fillLen - 7
            y: s.vertical ? parent.height - s.fillLen + 5 : inset
            width: s.vertical ? parent.width - inset * 2 : 2
            height: s.vertical ? 2 : parent.height - inset * 2
            radius: 1
            color: Qt.rgba(1, 1, 1, s.active ? 1 : s.hot ? 0.7 : 0.45)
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
        anchors.fill: parent
        anchors.margins: -8                      // hit area 8px past each edge
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property bool dragged: false

        function fractionAt(mx, my) {
            const p = s.vertical ? (s.height + 8 - my) : (mx - 8);
            return Math.max(0, Math.min(1, (p - s.zeroOffset) / Math.max(1, s.length - s.zeroOffset)));
        }
        onPressed: mouse => {
            dragged = false;
            if (mouse.button === Qt.RightButton) s.rightClicked();
        }
        onPositionChanged: mouse => {
            if (!pressed || (pressedButtons & Qt.RightButton)) return;
            dragged = true;
            const f = fractionAt(mouse.x, mouse.y);
            shown.snap(f);                       // glued to the pointer
            s.moved(s.denorm(f));
        }
        onReleased: mouse => {
            if (mouse.button === Qt.RightButton) return;
            if (dragged) { shown.target = s.norm(s.value); return; }
            // A click: spring there.
            const f = fractionAt(mouse.x, mouse.y);
            shown.target = f;
            s.moved(s.denorm(f));
        }
        // Scrolling scrolls the page, not the slider under the pointer on its
        // way past (that set brightness to nothing while you scrolled
        // Controls). A slider takes the wheel only once the pointer has
        // rested on it (wheelArm) and the scroll began there, not as the tail
        // of a page scroll that swept across it.
        onContainsMouseChanged: { if (containsMouse) wheelArm.restart(); else { wheelArm.stop(); s.wheelReady = false; } }
        onWheel: wheel => {
            if (!s.wheelReady || Date.now() - s.lastPassWheel < 350) {
                s.lastPassWheel = Date.now();
                wheelArm.restart();          // keep scrolling the page: rest again to adjust
                wheel.accepted = false;
                return;
            }
            const d = (wheel.angleDelta.y || -wheel.angleDelta.x) / 120;
            const f = Math.max(0, Math.min(1, s.norm(s.value) + d * Math.max(0.01, s.stepSize / Math.abs(s.to - s.from || 1)) * 5));
            s.moved(s.denorm(f));
        }
    }
    property bool wheelReady: false
    property real lastPassWheel: 0
    Timer { id: wheelArm; interval: 450; onTriggered: s.wheelReady = true }

    // Keyboard and screen readers: ←→ (a fader: ↑↓) move it a twentieth, Shift a
    // fifth; Home/End to the ends. ↑↓ on a slider lying flat go to the next row.
    activeFocusOnTab: true
    Accessible.role: Accessible.Slider
    Accessible.name: s.label + (s.valueText ? ", " + s.valueText : "")
    Accessible.onIncreaseAction: s.nudge(1)
    Accessible.onDecreaseAction: s.nudge(-1)
    function nudge(dir) {
        const span = s.to - s.from, step = Math.max(Math.abs(s.stepSize), Math.abs(span) / 20) * (span < 0 ? -1 : 1);
        s.moved(Math.max(Math.min(s.from, s.to), Math.min(Math.max(s.from, s.to), s.value + dir * step)));
    }
    Keys.onPressed: e => {
        const span = s.to - s.from, big = (e.modifiers & Qt.ShiftModifier) || e.key === Qt.Key_PageUp || e.key === Qt.Key_PageDown;
        const step = Math.max(Math.abs(s.stepSize), Math.abs(span) / (big ? 5 : 20)) * (span < 0 ? -1 : 1);
        let v = null;
        const more = s.vertical ? Qt.Key_Up : Qt.Key_Right, less = s.vertical ? Qt.Key_Down : Qt.Key_Left;
        if (e.key === more || e.key === Qt.Key_PageUp) v = s.value + step;
        else if (e.key === less || e.key === Qt.Key_PageDown) v = s.value - step;
        else if (e.key === Qt.Key_Home) v = s.from;
        else if (e.key === Qt.Key_End) v = s.to;
        if (v === null) return;
        const lo = Math.min(s.from, s.to), hi = Math.max(s.from, s.to);
        s.moved(Math.max(lo, Math.min(hi, v)));
        e.accepted = true;
    }
    FocusRing { cornerRadius: track.radius }
}
