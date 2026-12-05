// A raised button. The plate is its own layer, so a press squeezes the plate
// to 97% while the words stay put. One outline and one 1px drop. No lit edge,
// no stacked blur. Plain rectangles only: it renders the same in the shell
// and in the password prompt's software renderer (shell-auth vendors this file).
//
//   RaisedButton { text: "Update 31"; onClicked: … }                  primary, the theme's accent
//   RaisedButton { text: "Terminal"; glyph: "\u{f018d}"; kind: "secondary" }
//   RaisedButton { text: "Remove"; kind: "danger"; enabled: … }
import QtQuick
import qs.config

Item {
    id: b
    property bool elideText: false
    property string text
    property string glyph: ""
    property string icon: ""
    property string iconStyle: "bold"
    property string kind: "primary"      // primary · secondary · danger
    property bool enabled: true
    property string label: ""
    property int size: Theme.tBody
    signal clicked()

    implicitHeight: 34
    implicitWidth: Math.max(88, row.implicitWidth + 30)
    readonly property real radius: Math.min(height / 2, Theme.r3)

    readonly property bool pressed: area.pressed && enabled
    readonly property bool lit: area.containsMouse && enabled
    readonly property color fill: !enabled ? Theme.wash(2)
        : kind === "danger" ? Theme.redFill
        : kind === "secondary" ? Theme.wash(2)
        : Qt.colorEqual(Theme.accent, Theme.blue) ? Theme.blueFill : Theme.accentFill
    readonly property bool solid: enabled && kind !== "secondary"
    readonly property color ink: !enabled ? Theme.textTertiary
        : kind === "secondary" ? Theme.textPrimary
        : Theme.contrastInk(fill)

    // The plate (everything that moves on press).
    Item {
        id: plate
        anchors.fill: parent
        scale: b.pressed ? Theme.pressScale : 1
        Behavior on scale { NumberAnimation { duration: b.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

        // Grounded contact drop under the sculpted squircle plate.
        Rectangle {
            y: b.pressed ? 1 : 2
            width: plate.width
            height: plate.height
            radius: b.radius
            visible: b.enabled
            color: Qt.rgba(0, 0, 0, b.pressed ? 0.22 : 0.45)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
        Rectangle {
            id: face
            readonly property color base: b.lit && b.solid ? Qt.lighter(b.fill, 1.07) : b.lit ? Theme.wash(4) : b.fill
            anchors.fill: parent
            radius: b.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: b.enabled ? (b.solid ? face.base : Qt.lighter(face.base, 1.16)) : face.base }
                GradientStop { position: 1.0; color: b.enabled && b.solid ? Qt.darker(face.base, 1.10) : face.base }
            }
            border.width: 1
            border.color: b.solid ? Qt.darker(b.fill, 1.18) : Theme.edge(3)
            Rectangle {
                visible: b.enabled
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Math.max(4, b.radius * 0.55); rightMargin: Math.max(4, b.radius * 0.55); topMargin: 1 }
                height: 1
                color: Theme.wash(b.solid ? 2 : 3)
            }
        }
    }

    // The label: does not move.
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Icon {
            id: glyphIcon
            visible: b.icon !== "" || b.glyph !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: b.icon
            nerd: b.glyph
            style: b.iconStyle
            size: Theme.sp(b.size)
            color: b.ink
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: b.text
            width: b.elideText ? Math.min(implicitWidth, Math.max(0, b.width - 2 * Theme.s3 - (glyphIcon.visible ? glyphIcon.width + row.spacing : 0))) : implicitWidth
            elide: b.elideText ? Text.ElideRight : Text.ElideNone
            size: b.size
            weight: b.kind === "secondary" ? Theme.wMedium : Theme.wSemibold
            color: b.ink
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: b.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (b.enabled) b.clicked()
    }

    // Keyboard and screen readers: Tab reaches it, Space/Enter presses it.
    activeFocusOnTab: b.enabled
    Accessible.role: Accessible.Button
    Accessible.name: b.label || b.text
    Accessible.onPressAction: if (b.enabled) b.clicked()
    Keys.onPressed: e => { if (b.enabled && (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) { b.clicked(); e.accepted = true; } }
    FocusRing { cornerRadius: b.radius }
}
