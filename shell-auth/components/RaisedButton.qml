import QtQuick
import qs.config

Item {
    id: b
    property string text
    property string glyph: ""
    property string kind: "primary"
    property bool enabled: true
    property int size: Theme.tSub
    signal clicked()

    implicitHeight: Theme.sp(34)
    implicitWidth: Math.max(Theme.sp(88), row.implicitWidth + Theme.s6 + Theme.s1)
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

    Item {
        id: plate
        anchors.fill: parent
        scale: b.pressed ? Theme.pressScale : 1
        Behavior on scale { NumberAnimation { duration: b.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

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

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Text {
            textFormat: Text.PlainText
            visible: b.glyph !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: b.glyph
            font.family: Theme.fontGlyph; font.pixelSize: Theme.sp(b.size)
            color: b.ink
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: b.text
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
    activeFocusOnTab: b.enabled
    Accessible.role: Accessible.Button
    Accessible.name: b.text
    Accessible.onPressAction: if (b.enabled) b.clicked()
    FocusRing { cornerRadius: b.radius }
    Keys.onPressed: e => { if (b.enabled && (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) { b.clicked(); e.accepted = true; } }
}
