import QtQuick
import qs.config

Item {
    id: b
    property bool elideText: false
    property string text
    property string glyph: ""
    property string icon: ""
    property string iconStyle: "bold"
    property string kind: "primary"
    property bool enabled: true
    property string label: ""
    property int size: Theme.tBody
    property bool held: false
    property bool hot: false
    property bool ringed: false
    signal clicked()

    implicitHeight: Theme.sp(34)
    implicitWidth: Math.max(88, row.implicitWidth + Theme.s4 + Theme.s3)
    readonly property real radius: Math.min(height / 2, Theme.r3)

    readonly property bool pressed: (area.pressed || held) && enabled
    readonly property bool lit: (area.containsMouse || hot) && enabled
    readonly property color fill: !enabled ? Theme.wash(2)
        : kind === "danger" ? Theme.redFill
        : kind === "secondary" ? Theme.wash(2)
        : Qt.colorEqual(Theme.accent, Theme.blue) ? Theme.blueFill : Theme.accentFill
    readonly property bool solid: enabled && kind !== "secondary"
    readonly property color ink: !enabled ? Theme.textTertiary
        : kind === "secondary" ? Theme.textPrimary
        : Theme.contrastInk(fill)
    readonly property real depth: b.enabled ? 2 : 0
    readonly property real sink: b.pressed && !Theme.reduceMotion ? b.depth : 0

    Rectangle {
        y: b.depth + (b.pressed ? 0 : 1)
        width: b.width
        height: b.height
        radius: b.radius
        visible: b.enabled
        color: Qt.rgba(0, 0, 0, b.pressed ? 0.18 : 0.34)
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        Behavior on y { NumberAnimation { duration: b.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    }
    Rectangle {
        y: b.depth
        width: b.width
        height: b.height
        radius: b.radius
        visible: b.enabled
        color: b.solid ? Qt.darker(b.fill, 1.55) : Qt.rgba(0, 0, 0, 0.42)
    }

    Item {
        id: plate
        width: b.width
        height: b.height
        y: b.sink
        scale: b.pressed ? Theme.pressScale : 1
        Behavior on y { NumberAnimation { duration: b.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Behavior on scale { NumberAnimation { duration: b.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

        Rectangle {
            id: face
            readonly property color base: b.pressed && b.solid ? Qt.darker(b.fill, 1.08)
                : b.lit && !b.solid ? Theme.wash(4)
                : b.fill
            anchors.fill: parent
            radius: b.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: b.enabled && !b.solid ? Qt.lighter(face.base, 1.18) : face.base }
                GradientStop { position: 1.0; color: b.enabled && b.solid ? Qt.darker(face.base, b.lit ? 1.04 : 1.16) : face.base }
            }
            border.width: 1
            border.color: b.solid ? Qt.darker(b.fill, 1.25) : b.lit ? Theme.edge(4) : Theme.edge(3)
            Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
        }
        Rectangle {
            visible: b.enabled
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, b.radius - 1)
            gradient: Gradient {
                GradientStop { position: 0.0; color: b.pressed ? Theme.wash(0) : Theme.wash(b.lit ? 2 : 1) }
                GradientStop { position: 0.42; color: "transparent" }
            }
        }
        Rectangle {
            visible: b.enabled
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Math.max(Theme.s1, b.radius * 0.6); rightMargin: Math.max(Theme.s1, b.radius * 0.6); topMargin: 1 }
            height: 1
            opacity: b.pressed ? 0.4 : 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: b.lit ? Theme.edge(5) : Theme.edge(b.solid ? 4 : 3) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.s1 + Theme.s1 / 2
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
                transformed: plate.scale !== 1
                text: b.text
                width: b.elideText ? Math.min(implicitWidth, Math.max(0, b.width - 2 * Theme.s3 - (glyphIcon.visible ? glyphIcon.width + row.spacing : 0))) : implicitWidth
                elide: b.elideText ? Text.ElideRight : Text.ElideNone
                size: b.size
                weight: b.kind === "secondary" ? Theme.wMedium : Theme.wSemibold
                color: b.ink
            }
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
    Accessible.name: b.label || b.text
    Accessible.onPressAction: if (b.enabled) b.clicked()
    Keys.onPressed: e => { if (b.enabled && (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) { b.clicked(); e.accepted = true; } }
    FocusRing { cornerRadius: b.radius; cursor: b.ringed }
}
