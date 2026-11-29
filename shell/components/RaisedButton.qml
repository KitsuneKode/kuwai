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
    property int size: Theme.tBody
    signal clicked()

    implicitHeight: 34
    implicitWidth: Math.max(88, row.implicitWidth + 30)
    readonly property real radius: height / 2

    readonly property bool pressed: area.pressed && enabled
    readonly property bool lit: area.containsMouse && enabled
    readonly property string resolvedIcon: b.icon !== "" ? b.icon : (b.glyph !== "" ? Icons.phosphorForNerd(b.glyph.codePointAt(0)) : "")
    readonly property color fill: !enabled ? Theme.wash(2)
        : kind === "danger" ? Theme.redFill
        : kind === "secondary" ? Theme.wash(2)
        : Qt.colorEqual(Theme.accent, Theme.blue) ? Theme.blueFill : Theme.accent
    readonly property bool solid: enabled && kind !== "secondary"
    readonly property color ink: !enabled ? Theme.textTertiary
        : kind === "secondary" ? Theme.textPrimary
        : Theme.contrastInk(fill)

    // The plate (everything that moves on press).
    Item {
        id: plate
        anchors.fill: parent
        scale: b.pressed && !Theme.reduceMotion ? Theme.pressScale : 1
        Behavior on scale { NumberAnimation { duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

        // One tight drop under the plate. It thins while the plate is pressed.
        Rectangle {
            y: 1
            width: plate.width
            height: plate.height
            radius: height / 2
            visible: b.enabled
            color: Qt.rgba(0, 0, 0, b.pressed ? 0.2 : 0.5)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
        // Fill plus one outline, the same colour all round. No lit top edge.
        Rectangle {
            id: face
            anchors.fill: parent
            radius: height / 2
            color: b.lit && b.solid ? Qt.lighter(b.fill, 1.07) : b.lit ? Theme.wash(4) : b.fill
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            border.width: 1
            border.color: b.solid ? Qt.darker(b.fill, 1.2) : Theme.edge(4)
        }
    }

    // The label: does not move.
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Icon {
            id: phicon
            visible: b.resolvedIcon !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: b.resolvedIcon
            style: b.iconStyle
            size: b.size
            color: b.ink
        }
        Text {
            id: glyphText
            textFormat: Text.PlainText
            visible: b.resolvedIcon === "" && b.glyph !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: b.glyph
            font.family: Theme.fontGlyph; font.pixelSize: b.size
            color: b.ink
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: b.text
            width: b.elideText ? Math.min(implicitWidth, Math.max(0, b.width - 2 * Theme.s3 - (phicon.visible || glyphText.visible ? (phicon.visible ? phicon.width : glyphText.width) + row.spacing : 0))) : implicitWidth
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
    Accessible.name: b.text
    Accessible.onPressAction: if (b.enabled) b.clicked()
    Keys.onPressed: e => { if (b.enabled && (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) { b.clicked(); e.accepted = true; } }
    FocusRing { cornerRadius: b.radius }
}
