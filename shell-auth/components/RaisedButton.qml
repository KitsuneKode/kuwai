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

    readonly property bool pressed: area.pressed && enabled
    readonly property bool lit: area.containsMouse && enabled
    readonly property color fill: !enabled ? Theme.wash(1)
        : kind === "danger" ? Theme.redFill
        : kind === "secondary" ? Theme.pill
        : Qt.colorEqual(Theme.accent, Theme.blue) ? Theme.blueFill : Theme.accentFill
    readonly property bool solid: enabled && kind !== "secondary"
    readonly property color ink: !enabled ? Theme.textTertiary
        : kind === "secondary" ? Theme.textPrimary
        : Theme.contrastInk(fill)

    Item {
        id: plate
        anchors.fill: parent
        scale: b.pressed ? Theme.pressScaleSmall : 1
        Behavior on scale { NumberAnimation { duration: b.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

        Repeater {
            model: b.solid ? 3 : 1
            Rectangle {
                required property int index
                readonly property real s: index * 2
                x: -s; y: -s + 1 + index * 2
                width: plate.width + s * 2; height: plate.height + s * 2
                radius: height / 2
                color: Qt.rgba(0, 0, 0, (b.pressed ? 0.04 : 0.12) / (index + 1))
                Behavior on color { ColorAnimation { duration: Theme.uiMs } }
            }
        }
        Rectangle {
            id: face
            anchors.fill: parent
            radius: height / 2
            color: b.lit && b.solid ? Qt.lighter(b.fill, 1.08) : b.lit ? Theme.wash(4) : b.fill
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            border.width: 1
            border.color: b.solid ? Qt.darker(b.fill, 1.45) : Theme.edge(1)
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: height / 2
            opacity: b.pressed ? 0.4 : 1
            gradient: Gradient {
                GradientStop { position: 0.0; color: b.solid ? Theme.glassRim0 : Theme.glassRim1 }
                GradientStop { position: 0.08; color: b.solid ? Theme.glassRim1 : Theme.wash(0) }
                GradientStop { position: 0.5; color: Theme.glassRim3 }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, b.solid ? 0.08 : 0.04) }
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
            font.family: Theme.fontGlyph; font.pixelSize: b.size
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
    Accessible.role: Accessible.Button
    Accessible.name: b.text
    Accessible.onPressAction: if (b.enabled) b.clicked()
}
