import QtQuick
import qs.config
import qs.components

Rectangle {
    id: p
    property string text
    property string tone: "plain"
    property bool light: false
    property real maxWidth: 0
    signal clicked()

    readonly property color fill: tone === "stop" ? Theme.redFill
        : tone === "go" ? (Qt.colorEqual(Theme.accent, Theme.blue) ? Theme.blueFill : Theme.accentFill)
        : light ? Theme.fill
        : Theme.pill
    readonly property color ink: tone === "plain" && !light ? Theme.textPrimary : Theme.contrastInk(fill)
    height: Theme.sp(28)
    implicitWidth: maxWidth > 0 ? Math.min(maxWidth, word.implicitWidth + Theme.sp(26)) : word.implicitWidth + Theme.sp(26)
    width: implicitWidth
    radius: height / 2
    color: area.containsMouse ? (tone === "plain" && !light ? Theme.pillHover : Qt.lighter(fill, 1.07)) : fill
    scale: area.pressed ? Theme.pressScale : 1
    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    Behavior on scale { NumberAnimation { duration: area.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Label {
        id: word
        anchors.centerIn: parent
        width: p.maxWidth > 0 ? Math.min(implicitWidth, Math.max(0, p.width - Theme.sp(26))) : implicitWidth
        elide: Text.ElideRight
        text: p.text
        size: Theme.tFootnote
        weight: Theme.wSemibold
        color: p.ink
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: p.clicked()
    }
    activeFocusOnTab: true
    Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (!e.isAutoRepeat) p.clicked(); e.accepted = true; } }
    FocusRing {}
    Accessible.role: Accessible.Button
    Accessible.name: p.text
    Accessible.onPressAction: p.clicked()
}
