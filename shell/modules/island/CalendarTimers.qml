import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Column {
    id: page
    property real now: Date.now()
    property int length: 300
    readonly property var plainTimers: Timers.timers.filter(t => !t.pomo)
    spacing: Theme.s3

    function take(reason) { wheel.take(reason); }
    function startTimer() {
        if (!(length > 0)) return;
        Timers.start(length, nameField.text.trim());
        nameField.clear();
    }
    function startPreset(secs) {
        wheel.show(secs);
        length = secs;
        Timers.start(secs, nameField.text.trim());
        nameField.clear();
    }

    DurationWheel {
        id: wheel
        rows: Theme.textScale >= 1.15 ? 3 : 5
        width: Math.min(parent.width, Theme.sp(320))
        anchors.horizontalCenter: parent.horizontalCenter
        seconds: page.length
        onEdited: secs => page.length = secs
        onAccepted: page.startTimer()
    }

    Row {
        spacing: Theme.s2
        Repeater {
            model: Timers.presets
            Rectangle {
                id: preset
                required property var modelData
                readonly property bool chosen: page.length === modelData
                width: (page.width - Theme.s2 * (Timers.presets.length - 1)) / Timers.presets.length
                height: Theme.sp(32)
                radius: height / 2
                color: presetArea.pressed ? Theme.wash(4) : presetArea.containsMouse ? Theme.wash(3) : chosen ? Theme.wash(2) : Theme.wash(1)
                border.width: 1
                border.color: chosen ? Theme.edge(3) : Theme.edge(1)
                scale: presetArea.pressed ? Theme.pressScale : 1
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                Behavior on scale { NumberAnimation { duration: presetArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Label {
                    anchors.centerIn: parent
                    text: Timers.label(preset.modelData)
                    size: Theme.tSub
                    weight: Theme.wMedium
                    tabular: true
                }
                MouseArea { id: presetArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.startPreset(preset.modelData) }
                activeFocusOnTab: true
                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (!e.isAutoRepeat) page.startPreset(preset.modelData); e.accepted = true; } }
                FocusRing { cornerRadius: parent.radius }
                Accessible.role: Accessible.Button
                Accessible.name: "Start a " + Timers.label(preset.modelData) + " timer"
                Accessible.onPressAction: page.startPreset(preset.modelData)
            }
        }
    }

    Row {
        spacing: Theme.s2
        Ui.Field {
            id: nameField
            width: page.width - timerGo.width - Theme.s2
            placeholder: "Label (optional)"
            name: "Timer label"
            onAccepted: page.startTimer()
            takesEscape: true
            onEscaped: { if (text !== "") clear(); else Island.back(); }
        }
        Ui.Button {
            id: timerGo
            primary: true
            text: page.length > 0 ? "Start " + Timers.label(page.length) : "Start"
            enabled: page.length > 0
            onClicked: page.startTimer()
        }
    }

    Rectangle {
        width: page.width
        height: Math.max(Theme.sp(56), pomoText.implicitHeight + Theme.s3 * 2)
        radius: Theme.r3
        color: Timers.pomo ? Theme.tint(Theme.accent, Theme.tintChip) : Theme.wash(1)
        border.width: 1
        border.color: Theme.edge(1)
        Icon {
            id: pomoIcon
            x: Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            name: "timer"
            style: Timers.pomo ? "fill" : "auto"
            size: Theme.sp(Theme.glyphM)
            color: Timers.pomo ? Theme.accent : Theme.textSecondary
        }
        Column {
            id: pomoText
            anchors { left: pomoIcon.right; leftMargin: Theme.s3; right: pomoBtns.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
            Label {
                width: parent.width
                elide: Text.ElideRight
                text: Timers.pomo ? Timers.phaseName(Timers.pomo.pomo) + " · round " + Timers.pomo.pomo.round + " of " + Timers.pomoRounds : "Pomodoro"
                size: Theme.tBody
                weight: Theme.wMedium
            }
            Label {
                width: parent.width
                elide: Text.ElideRight
                text: Timers.pomo ? Timers.clock(Timers.remaining(Timers.pomo)) + (Timers.pomo.pausedAt ? " · paused" : " left") : "25 min focus · 5 min break × 4"
                size: Theme.tFootnote
                color: Theme.textTertiary
                tabular: true
            }
        }
        Row {
            id: pomoBtns
            anchors { right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
            spacing: Theme.s1
            Ui.Button {
                visible: !!Timers.pomo
                kind: "quiet"
                icon: "skip-forward"
                label: "Next phase"
                onClicked: Timers.nextPhase()
            }
            Ui.Button {
                text: Timers.pomo ? "Stop" : "Start"
                onClicked: { if (Timers.pomo) Timers.stopPomo(); else Timers.startPomo(); }
            }
        }
    }

    Label {
        visible: page.plainTimers.length === 0
        width: page.width
        horizontalAlignment: Text.AlignHCenter
        text: "No timers running"
        size: Theme.tFootnote
        color: Theme.textTertiary
    }
    Repeater {
        model: page.plainTimers
        Item {
            id: timerRow
            required property var modelData
            readonly property bool paused: !!modelData.pausedAt
            width: page.width
            height: Math.max(Theme.sp(44), rowText.implicitHeight + Theme.s2)
            Column {
                id: rowText
                anchors { left: parent.left; right: timerLeft.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                spacing: Theme.s1
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: timerRow.modelData.label + (timerRow.paused ? " · paused" : "")
                    size: Theme.tBody
                    weight: Theme.wMedium
                }
                Rectangle {
                    width: parent.width
                    height: 3
                    radius: 1.5
                    color: Theme.wash(2)
                    Rectangle {
                        width: parent.width * Timers.fraction(timerRow.modelData)
                        height: parent.height
                        radius: parent.radius
                        color: timerRow.paused ? Theme.textTertiary : Theme.accent
                    }
                }
            }
            Label {
                id: timerLeft
                anchors { right: timerBtns.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                text: Timers.clock(Timers.remaining(timerRow.modelData))
                size: Theme.tTitle3
                weight: Theme.wMedium
                tabular: true
                color: timerRow.paused ? Theme.textSecondary : Theme.textPrimary
            }
            Row {
                id: timerBtns
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                Ui.Button {
                    kind: "quiet"
                    icon: timerRow.paused ? "play" : "pause"
                    label: (timerRow.paused ? "Resume " : "Pause ") + timerRow.modelData.label
                    onClicked: Timers.toggle(timerRow.modelData.id)
                }
                Ui.Button {
                    kind: "quiet"
                    icon: "x"
                    label: "Cancel " + timerRow.modelData.label
                    onClicked: Timers.cancel(timerRow.modelData.id)
                }
            }
        }
    }
}
