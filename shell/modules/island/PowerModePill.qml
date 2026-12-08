import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/keynav.mjs" as Nav
import "../../services/power.mjs" as Power

Rectangle {
    id: pill
    property bool tipBelow: true
    readonly property bool switchable: PowerMode.available && !PowerMode.pinned && Power.PROFILES.includes(PowerMode.profile)
    readonly property string nextProfile: Power.PROFILES[(Power.PROFILES.indexOf(PowerMode.profile) + 1) % Power.PROFILES.length]
    function step(by) {
        if (!switchable) { Island.openSettings("power"); return; }
        const n = Power.PROFILES.length;
        PowerMode.set(Power.PROFILES[(Power.PROFILES.indexOf(PowerMode.profile) + by + n) % n]);
    }

    visible: PowerMode.label !== ""
    height: Theme.sp(24)
    width: powerRow.implicitWidth + Theme.s3 * 2
    radius: height / 2
    color: powerArea.containsMouse ? Theme.wash(3) : Theme.wash(1)
    border.width: 1
    border.color: Theme.edge(1)
    scale: powerArea.pressed ? Theme.pressScaleSmall : 1
    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    Behavior on scale { NumberAnimation { duration: powerArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: "Power mode: " + PowerMode.label
    Accessible.description: pill.switchable ? "Switches to " + Power.LABELS[pill.nextProfile] : "Opens Power & Idle settings"
    Accessible.onPressAction: pill.step(1)
    Keys.onPressed: e => {
        Island.noteKey();
        if (Nav.activates(e.key) && !(e.modifiers & Qt.ShiftModifier)) { pill.step(1); e.accepted = true; }
        else if (Nav.activates(e.key)) { Island.openSettings("power"); e.accepted = true; }
        else if (pill.switchable && (e.key === Qt.Key_Right || e.key === Qt.Key_Left)) { pill.step(e.key === Qt.Key_Right ? 1 : -1); e.accepted = true; }
    }
    Row {
        id: powerRow
        anchors.centerIn: parent
        spacing: Theme.s1
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            name: PowerMode.profile === "performance" ? "lightning" : PowerMode.profile === "power-saver" ? "leaf" : "gauge"
            size: Theme.sp(Theme.glyphS)
            color: PowerMode.kind === "performance" ? Theme.orange : PowerMode.kind === "power-saver" ? Theme.green : Theme.textSecondary
        }
        Label { anchors.verticalCenter: parent.verticalCenter; text: PowerMode.label; size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary }
    }
    MouseArea {
        id: powerArea
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        Accessible.ignored: true
        onClicked: m => { if (m.button === Qt.RightButton) Island.openSettings("power"); else pill.step(1); }
    }
    Tip { text: pill.switchable ? "Switch to " + Power.LABELS[pill.nextProfile] : "Power & Idle settings"; shown: powerArea.containsMouse; below: pill.tipBelow }
    FocusRing {}
}
