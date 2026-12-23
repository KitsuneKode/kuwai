import QtQuick
import QtQuick.Shapes
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

FocusScope {
    id: tp
    focus: true
    readonly property var t: Timers.find(Timers.chosen) || Timers.next
    Component.onDestruction: Timers.chosen = 0
    readonly property var pomo: t && t.pomo ? t.pomo : null
    readonly property bool paused: !!(t && t.pausedAt)
    readonly property real secsLeft: Timers.remaining(t)
    readonly property real frac: Timers.fraction(t)
    readonly property int others: Math.max(0, Timers.timers.length - 1)
    readonly property color tone: pomo ? (pomo.phase === "work" ? Theme.red : Theme.green) : Theme.orange
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("timer")
    Accessible.description: t ? (pomo ? Timers.phaseName(pomo) : t.label) + ", " + Timers.clock(secsLeft) + (paused ? " paused" : " left") + ". Space pauses, plus adds a minute, Delete cancels" : "No timer running"
    implicitWidth: Theme.textScale > 1.4 ? Theme.panelM : Theme.panelS
    implicitHeight: Math.min(Theme.panelMaxH, body.implicitHeight + Theme.s4 + Theme.s5)

    function act(what) {
        if (!t) return;
        if (what === "toggle") Timers.toggle(t.id);
        else if (what === "more") Timers.addMinute(t.id);
        else if (what === "next") Timers.nextPhase();
        else if (what === "cancel") { if (pomo) Timers.stopPomo(); else Timers.cancel(t.id); }
    }
    Keys.onPressed: e => {
        Island.noteKey();
        if (e.key !== Qt.Key_Delete && e.key !== Qt.Key_Backspace) return;
        if (!e.isAutoRepeat) act("cancel");
        e.accepted = true;
    }
    readonly property var keyMap: ({ act: t ? { label: paused ? "Resume" : "Pause", run: () => act("toggle") } : null,
        letters: !t ? [] : [{ k: "+", t: "One minute more", run: () => act("more") }].concat(pomo ? [{ k: "N", t: "Next", run: () => act("next") }] : []),
        more: t ? [{ k: ["⌫"], t: pomo ? "Stop" : "Cancel" }] : [] })

    Column {
        id: body
        x: Theme.s4
        y: Theme.s4
        width: tp.width - Theme.s4 * 2
        spacing: Theme.s4

        Row {
            visible: !!tp.t
            width: parent.width
            spacing: Theme.s4
            Item {
                id: ring
                width: Theme.sp(Theme.timerRing)
                height: width
                anchors.verticalCenter: parent.verticalCenter
                readonly property real stroke: Theme.sp(Theme.s2)
                readonly property real rad: width / 2 - stroke / 2
                property real shown: tp.frac
                Behavior on shown { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Theme.tint(tp.tone, Theme.tintChip); strokeWidth: ring.stroke; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                        PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.rad; radiusY: ring.rad; startAngle: -90; sweepAngle: 360 }
                    }
                    ShapePath {
                        strokeColor: tp.paused ? Theme.textTertiary : Theme.lively(tp.tone); strokeWidth: ring.stroke; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                        PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.rad; radiusY: ring.rad; startAngle: -90; sweepAngle: -360 * Math.max(0.003, Math.min(1, ring.shown)) }
                    }
                }
                Icon {
                    anchors.centerIn: parent
                    name: tp.paused ? "pause" : tp.pomo && tp.pomo.phase !== "work" ? "coffee" : "timer"
                    style: "fill"
                    size: Theme.sp(Theme.glyphXL)
                    color: tp.paused ? Theme.textSecondary : tp.tone
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - ring.width - Theme.s4
                spacing: Theme.s1
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: tp.pomo ? Timers.phaseName(tp.pomo) + " · round " + tp.pomo.round + " of " + Timers.pomoRounds : tp.t ? tp.t.label : ""
                    size: Theme.tCallout
                    weight: Theme.wMedium
                    color: Theme.textSecondary
                }
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: Timers.clock(tp.secsLeft)
                    size: Theme.tTimer
                    weight: Theme.wMedium
                    rounded: true
                    tabular: true
                    color: tp.paused ? Theme.textSecondary : Theme.textPrimary
                }
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: tp.paused ? "Paused" : tp.t ? "Ends at " + Dates.time(tp.t.end) : ""
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
            }
        }

        Flow {
            visible: !!tp.t
            width: parent.width
            spacing: Theme.s2
            Ui.Button {
                primary: true
                icon: tp.paused ? "play" : "pause"
                text: tp.paused ? "Resume" : "Pause"
                onClicked: tp.act("toggle")
            }
            Ui.Button {
                icon: "plus"
                text: "1 min"
                label: "Add a minute"
                onClicked: tp.act("more")
            }
            Ui.Button {
                visible: !!tp.pomo
                icon: "skip-forward"
                text: "Next phase"
                onClicked: tp.act("next")
            }
            Ui.Button {
                icon: "x"
                text: tp.pomo ? "Stop" : "Cancel"
                onClicked: tp.act("cancel")
            }
        }

        Ui.Button {
            visible: tp.others > 0
            kind: "quiet"
            size: Theme.tFootnote
            text: tp.others === 1 ? "1 more timer" : tp.others + " more timers"
            onClicked: Island.openCalendar("timers")
        }

        Ui.EmptyState {
            visible: !tp.t
            width: parent.width
            icon: "timer"
            title: "No timer running"
            body: "Start one from the clock's Timers tab."
            actionLabel: "Timers"
            onActionTriggered: Island.openCalendar("timers")
        }
    }
}
