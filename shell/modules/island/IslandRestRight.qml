import QtQuick
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.services

Row {
    id: rightGroup
    Keys.forwardTo: [presses]
    PressKeys { id: presses }
    required property var rest
    readonly property alias meetAside: meetAside
    readonly property alias privacyRow: privacyRow
    readonly property alias statusRow: statusRow
    readonly property alias momentTrail: momentTrail
    readonly property alias trailingBox: trailingBox
    readonly property alias restMediaWave: restMediaWave
    readonly property alias statusControl: statusControl
    readonly property alias agents: agents
    readonly property alias trailSys: trailSys
    readonly property alias t3mark: t3mark
    readonly property alias caffeineIcon: caffeineIcon
    readonly property bool hovered: agents.hovered || agents.open || trailSys.hovered || t3mark.hovered || missedHover.hovered || deskMark.hovered || micHover.hovered || camHover.hovered || meetAsideHover.hovered || warmHover.hovered
    onXChanged: rest.placeMomentGhosts()
    opacity: rest.chromeReveal
    visible: !rest.helloFocus || rest.chromeReveal > 0.01
    anchors.verticalCenter: parent.verticalCenter
    x: rest.mini ? (rest.soonLabel.visible ? rest.soonLabel.x + rest.soonLabel.width : rest.clockItem.x + rest.clockItem.width) + 12
       : rest.width - rest.rightW
    spacing: 10
    MeetingMark {
        id: meetAside
        visible: Meeting.active && rest.activity !== "meet" && rest.shows("meet")
        anchors.verticalCenter: parent.verticalCenter
        lead: true
        moving: rest.onScreen
        now: rest.meetNow
        HoverHandler { id: meetAsideHover; margin: Theme.s2; cursorShape: Qt.PointingHandCursor }
        TapHandler { margin: Theme.s2; onTapped: Meeting.openOn(rest.bar.screenName) }
        Tip { text: (Meeting.paused ? "Meeting paused · " : "Recording a meeting · ") + Meeting.clock(rest.meetNow) + " · click for the transcript"; shown: meetAsideHover.hovered; below: true }
        Accessible.role: Accessible.Button
        Accessible.name: (Meeting.paused ? "Meeting paused, " : "Recording a meeting, ") + Meeting.clock(rest.meetNow)
        Accessible.onPressAction: Meeting.openOn(rest.bar.screenName)
    }
    Row {
        id: privacyRow
        visible: Activities.micInUse || Activities.camInUse || (Notifs.shareKnown && Notifs.dndMute) || (!Settings.onlyNeeded && DictationLive.warm && !Activities.micInUse) || (rest.recDot && rest.activity !== "rec")
        spacing: 7
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
            visible: rest.recDot && rest.activity !== "rec"
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: height / 2
            color: Theme.red
            HoverHandler { id: recAsideHover; margin: Math.ceil((Theme.s5 - width) / 2); cursorShape: Qt.PointingHandCursor }
            TapHandler { margin: Math.ceil((Theme.s5 - width) / 2); onTapped: Clipboard.recordKey() }
            Tip { text: rest.recWhat + " · click to stop"; shown: recAsideHover.hovered; below: true }
            Accessible.role: Accessible.Button
            Accessible.name: "Stop recording"
            Accessible.onPressAction: Clipboard.recordKey()
        }
        Rectangle {
            visible: Activities.micInUse
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: height / 2
            color: Theme.orange
            HoverHandler { id: micHover; margin: 6 }
            Tip { text: "Microphone in use" + (Activities.micUseSummary ? " · " + Activities.micUseSummary : Activities.micName ? " · " + Activities.micName : ""); shown: micHover.hovered; below: true }
        }
        Rectangle {
            visible: !Settings.onlyNeeded && DictationLive.warm && !Activities.micInUse
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: height / 2
            readonly property bool wordless: true
            color: "transparent"
            border.width: 1; border.color: Theme.textTertiary
            HoverHandler { id: warmHover; margin: 6 }
            Tip { text: "Dictation keeps the microphone ready for a few seconds after a take"; shown: warmHover.hovered; below: true }
        }
        Rectangle {
            visible: Activities.camInUse
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: height / 2
            color: Theme.green
            HoverHandler { id: camHover; margin: 6 }
            Tip { text: "Camera in use" + (Activities.camUsers.length ? " · " + Activities.camUsers.join(", ") : ""); shown: camHover.hovered; below: true }
        }
        Rectangle {
            visible: Notifs.shareKnown && Notifs.dndMute
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: height / 2
            color: Theme.purple
            HoverHandler { id: shareHover; margin: 6 }
            Tip { text: "Your screen is being shared · notifications are held"; shown: shareHover.hovered; below: true }
        }
    }
    readonly property bool statusAny: Settings.restStatus && (
        (rest.activitiesHere && (T3Code.total > 0 || Agents.t3FailedCount > 0) && !rest.stageTaken && !rest.splitHere && rest.shows("t3"))
        || (rest.activitiesHere && Notifs.missed.length > 0 && rest.shows("missed"))
        || (rest.activitiesHere && (agents.list.length > 0 || Agents.finished > 0) && !rest.stageTaken && !rest.splitHere)
        || (rest.activitiesHere && !rest.mini && trailSys.any && !rest.splitHere && !(rest.compact && rest.activity === "moment"))
        || (!!Display.hdrOn[rest.bar.screenName] && rest.shows("hdr"))
        || caffeineIcon.wanted
        || deskMark.wanted
        || rest.miniHeld.length > 0
        || !rest.compact
    )
    Row {
        id: statusRow
        visible: rightGroup.statusAny
        opacity: rest.detail
        spacing: 7
        anchors.verticalCenter: parent.verticalCenter
        RestMark {
            id: t3mark
            visible: !Settings.onlyNeeded && rest.activitiesHere && (T3Code.total > 0 || Agents.t3FailedCount > 0) && !rest.stageTaken && !rest.splitHere && rest.shows("t3") && !rest.t3word.visible
                && (!Settings.onlyNeeded || T3Code.waiting > 0 || Agents.t3FailedCount > 0)
            anchors.verticalCenter: parent.verticalCenter
            wordmark: "T3"
            tone: T3Code.waiting > 0 ? Theme.orange : Agents.t3FailedCount > 0 && T3Code.running === 0 ? Theme.red : Theme.cyan
            previews: true
            onPreviewRequested: if (Island.panel === "") Island.preview("t3", rest.bar.screenName)
            onClicked: T3Code.openBest()
        }
        Rectangle {
            id: missedDot
            visible: Notifs.missed.length > 0 && rest.shows("missed")
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: height / 2
            color: Notifs.missed.some(i => i.severity === "critical") ? Theme.critical : Theme.textPrimary
            HoverHandler { id: missedHover; margin: Math.ceil((Theme.s5 - width) / 2); cursorShape: Qt.PointingHandCursor }
            TapHandler { acceptedButtons: Qt.LeftButton; margin: Math.ceil((Theme.s5 - width) / 2); onTapped: Notifs.toggleCenter("notifications", "pointer", rest.bar.screenName) }
            Tip {
                text: (Notifs.missed.length === 1 ? "Missed: " + (Notifs.missed[0].title || Notifs.missed[0].app)
                    : Notifs.missed.length + " missed · " + Notifs.missed.slice(0, 2).map(i => i.title || i.app).join(", "))
                    + " · click for notifications"
                shown: missedHover.hovered; below: true
            }
            Accessible.role: Accessible.Button
            Accessible.name: Notifs.missed.length === 1 ? "Missed notification: " + (Notifs.missed[0].title || Notifs.missed[0].app) : Notifs.missed.length + " missed notifications"
            Accessible.description: "Opens notifications"
            Accessible.onPressAction: Notifs.toggleCenter("notifications", "pointer", rest.bar.screenName)
        }
        RestMark {
            visible: rest.activitiesHere && !rest.stageTaken && !rest.splitHere && Agents.finished > 0
            anchors.verticalCenter: parent.verticalCenter
            wordmark: String(Agents.finished)
            tip: Agents.finished + " finished"
            tone: Theme.textSecondary
            onClicked: Island.open("agents", rest.bar.screenName, "pointer")
        }
        AgentStack {
            id: agents
            waitingOnly: Settings.onlyNeeded
            visible: Island.panel !== "agents" && rest.activitiesHere && list.length > 0 && !rest.stageTaken && !rest.splitHere
            anchors.verticalCenter: parent.verticalCenter
            bar: rest.bar
        }
        SysMarks { id: trailSys; bar: rest.bar; quiet: rest.stageTaken; updateOffStage: Updates.running && rest.activity !== "update"; visible: rest.activitiesHere && !rest.mini && any && !rest.splitHere && !(rest.compact && rest.activity === "moment"); anchors.verticalCenter: parent.verticalCenter }
        Label {
            id: hdrLabel
            visible: !!Display.hdrOn[rest.bar.screenName] && rest.shows("hdr")
            anchors.verticalCenter: parent.verticalCenter
            text: "HDR"
            size: Theme.tCaption; compact: true; weight: Theme.wSemibold
            color: Theme.yellow
            HoverHandler { id: hdrHover; margin: 6 }
            Tip {
                readonly property var w: Display.hdrWire[rest.bar.screenName]
                text: w && w.hdr ? "HDR on the wire: " + w.eotf + (w.maxNits ? ", mastered at " + w.maxNits + " nits" : "") + "\nThe output carries HDR metadata"
                                 : "HDR is enabled for this display"
                shown: hdrHover.hovered; below: true
            }
        }
        Icon {
            id: caffeineIcon
            readonly property bool wanted: rest.activitiesHere && Caffeine.on && !rest.splitHere
                && (rest.mini ? rest.shows("caffeine") : Caffeine.holdsUnlocked || !rest.compact || Caffeine.news)
            visible: wanted
            anchors.verticalCenter: parent.verticalCenter
            name: Caffeine.icon; size: Theme.sp(Theme.tSub)
            active: true
            color: Caffeine.holdsUnlocked ? Theme.yellow : Qt.alpha(Theme.yellow, 0.85)
            HoverHandler { id: cupHover; margin: Theme.s2 }
            Tip { text: Caffeine.markText; shown: cupHover.hovered; below: true }
            Accessible.role: Accessible.StaticText
            Accessible.name: Caffeine.markText
        }
        RestMark {
            id: deskMark
            readonly property bool wanted: rest.activitiesHere && AgentDesktops.count > 0 && (rest.mini ? rest.shows("desk") : !rest.compact)
            visible: wanted
            anchors.verticalCenter: parent.verticalCenter
            glyph: "monitor-play"
            tip: AgentDesktops.markText
            onClicked: AgentDesktops.open(rest.bar.screenName, "pointer", "island")
        }
        Item {
            id: moreDot
            visible: rest.miniHeld.length > 0
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.s3; height: Theme.s5
            Rectangle {
                anchors.centerIn: parent
                width: Theme.sp(4); height: width; radius: width / 2
                color: Qt.alpha(Theme.textSecondary, 0.75)
            }
            MouseArea {
                id: moreHit
                anchors.centerIn: parent
                width: Theme.s5; height: Theme.s5
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { rest.bar.full = true; rest.bar.grown = true; }
                Accessible.ignored: true
            }
            readonly property alias hovered: moreHit.containsMouse
            Tip { text: rest.miniHeld.length === 1 ? "One more thing to see · click" : rest.miniHeld.length + " more things to see · click"; shown: moreHit.containsMouse; below: true }
            Accessible.role: Accessible.Button
            Accessible.name: rest.miniHeld.length + " more"
            Accessible.onPressAction: { rest.bar.full = true; rest.bar.grown = true; }
        }
        IslandStatus { id: statusControl; visible: !rest.compact; anchors.verticalCenter: parent.verticalCenter; bar: rest.bar; batteryAside: rest.activity === "moment" && !!Moments.now && (Moments.now.kind === "power" || Moments.now.kind === "battery") }
        HoverHandler { enabled: !rest.compact; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: parent.width > 0 && !rest.compact; margin: Math.max(Theme.s1, Math.ceil((Theme.s5 - Math.min(parent.width, parent.height)) / 2)); onTapped: if (!agents.hovered && !moreHit.containsMouse && !missedHover.hovered && !deskMark.hovered && !t3mark.hovered && !trailSys.hovered && !rest.agentMoment) Notifs.toggleCenter("controls", "pointer", rest.bar.screenName) }
        Accessible.role: Accessible.Button
        Accessible.name: "Status, open Control Center"
        Accessible.onPressAction: Notifs.toggleCenter("controls", "pointer", rest.bar.screenName)
    }

    Row {
        id: momentTrail
        onXChanged: rest.placeMomentGhosts()
        visible: rest.activity === "moment" && !rest.momentUnified
                 && !(rest.momentJoined && m.kind !== "device" && m.kind !== "power" && m.kind !== "battery")
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        readonly property var m: Moments.now || rest.lastMoment
        Label {
            visible: (parent.m.ring === undefined || parent.m.ring < 0 || parent.m.kind !== "device")
                     && !rest.inlineMoment(parent.m.kind) && parent.m.kind !== "power" && parent.m.kind !== "battery"
            anchors.verticalCenter: parent.verticalCenter
            text: parent.m.value || ""
            size: Theme.tBody; weight: Theme.wSemibold; rounded: true
            color: Theme.legible(parent.m.valueTone || parent.m.tone || Theme.textPrimary)
            tabular: true
        }
        StatRing {
            readonly property bool limit: String(parent.m.kind || "").indexOf("limit:") === 0
            visible: (parent.m.kind === "device" || limit) && parent.m.ring >= 0
            anchors.verticalCenter: parent.verticalCenter
            size: Theme.markRingSize; stroke: 2.5
            value: rest.activity === "moment" && visible ? Math.max(0, parent.m.ring || 0) : 0
            color: Theme.legible(parent.m.tone || Theme.green)
            text: ""; label: ""
        }
        PowerMoment {
            visible: parent.m.kind === "power"
            anchors.verticalCenter: parent.verticalCenter
            m: parent.m
            onSettled: rest.placeMomentGhosts()
        }
        BatteryIcon {
            visible: parent.m.kind === "battery"
            anchors.verticalCenter: parent.verticalCenter
            bodyH: Theme.sp(Theme.batteryMomentH)
            pct: Battery.present ? Battery.pct : 0
            tone: Theme.legible(parent.m.tone || Theme.caution)
            glides: false
        }
    }
    Item {
        id: trailingBox
        visible: (rest.activity !== "" && rest.activity !== "moment" && rest.activity !== "rec" && !rest.joined)
                 || (rest.restMusic && !Media.playing && rest.activity === "")
        opacity: rest.chromeReveal * Math.max(0, Math.min(1, rest.actReveal * 1.25 - 0.25))
        scale: 0.97 + 0.03 * rest.actReveal
        width: trailing.implicitWidth
        height: 20
        anchors.verticalCenter: parent.verticalCenter
        Row {
            id: trailing
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Label {
                visible: rest.activity === "timer" || rest.activity === "phone"
                anchors.verticalCenter: parent.verticalCenter
                text: rest.activity === "phone" ? PhoneTransfer.label : rest.timerLeft
                size: Theme.tBody; weight: Theme.wSemibold; rounded: true
                color: rest.activity === "phone" ? Theme.textPrimary : Timers.next && Timers.next.pomo ? (Timers.next.pomo.phase === "work" ? Theme.red : Theme.green) : Theme.orange
                tabular: true
            }
            Row {
                visible: rest.activity === "timer" && !!Timers.next && !!Timers.next.pomo
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Repeater {
                    model: 4
                    Rectangle {
                        id: pomoDot
                        required property int index
                        readonly property var p: Timers.next && Timers.next.pomo ? Timers.next.pomo : null
                        readonly property bool done: !!p && (index + 1 < p.round || (index + 1 === p.round && p.phase !== "work"))
                        readonly property bool now: !!p && index + 1 === p.round && p.phase === "work"
                        width: 5; height: 5; radius: 2.5
                        color: done ? Theme.red : now ? Qt.alpha(Theme.red, 0.55) : Theme.platter
                    }
                }
            }
            Label {
                visible: rest.activity === "alert" && text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: Alerts.active.length ? ((Alerts.active[0].title.match(/\d+\s*[%°]/) || [""])[0]).replace(/\s+/g, "") : ""
                size: Theme.tBody; weight: Theme.wSemibold; rounded: true
                color: Alerts.active.length && Alerts.active[0].level === "crit" ? Theme.red : Theme.orange
                tabular: true
            }
            MeetingMark {
                visible: rest.activity === "meet"
                anchors.verticalCenter: parent.verticalCenter
                lead: false
                line: true
                bars: Meeting.live && rest.onScreen && !Theme.reduceMotion
                moving: rest.onScreen
                now: rest.meetNow
            }
            DictationMark {
                visible: rest.activity === "vox"
                anchors.verticalCenter: parent.verticalCenter
                lead: false
                moving: rest.onScreen
                room: Theme.sp(200)
            }
            Icon {
                visible: rest.activity === "auth" && Island.authScreen !== rest.bar.screenName
                anchors.verticalCenter: parent.verticalCenter
                name: "arrow-square-in"
                size: Theme.sp(Theme.glyphS)
                color: Theme.textSecondary
            }
            Label {
                visible: rest.activity === "update"
                anchors.verticalCenter: parent.verticalCenter
                text: Updates.app.change ? Updates.app.stage : Math.round(Updates.progress * 100) + "%"
                size: Theme.tBody; weight: Theme.wSemibold; rounded: true
                color: Theme.accent
                tabular: true
            }
            Loader {
                active: rest.activity === "shazam" && Activities.shazamListening && !Activities.shazamFound && rest.onScreen && !Theme.reduceMotion
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: SongBars {}
            }
            Label {
                visible: rest.activity === "shazam" && (!!Activities.shazamFound || Theme.reduceMotion)
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 170)
                elide: Text.ElideRight
                text: Activities.shazamFound ? Activities.shazamFound.title + " · " + Activities.shazamFound.artist : "Listening"
                size: Theme.tSub; weight: Theme.wMedium
            }
            Item {
                id: restMediaWave
                visible: rest.activity === "media" || (rest.restMusic && !Media.playing)
                anchors.verticalCenter: parent.verticalCenter
                width: Media.playing ? musicBars.implicitWidth : pauseMark.implicitWidth
                height: 16
                Row {
                    id: pauseMark
                    visible: !Media.playing
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Repeater {
                        model: 2
                        Rectangle { width: 3; height: 11; radius: 1.5; color: Theme.textSecondary }
                    }
                }
                MusicTap { rest: rightGroup.rest }
                PwObjectTracker { objects: restPeak.enabled && PwState.defaultSink ? [PwState.defaultSink] : [] }
                PwNodePeakMonitor { id: restPeak; node: PwState.defaultSink; enabled: restMediaWave.visible && !Settings.onlyNeeded && (rest.activity === "media" || rest.restMusic) && Media.playing && !Saver.showing && !Saver.locked && !Saver.screensOff && rest.visible && !Theme.reduceMotion && (!rest.bar || (rest.bar.screenName === Screens.focusedName && !rest.bar.screenFullscreen)) }
                readonly property real level: restPeak.enabled ? (restPeak.peaks && restPeak.peaks.length ? Math.max(...restPeak.peaks) : (restPeak.peak || 0)) : 0
                property real shown: 0
                property var jitter: [1, 1, 1, 1, 1]
                property int tick: 0
                Timer {
                    running: restPeak.enabled; interval: Theme.meterFrameMs; repeat: true
                    onTriggered: {
                        restMediaWave.tick++;
                        const next = restMediaWave.level;
                        const moved = Math.abs(next - restMediaWave.shown) > 0.005;
                        if (!Theme.reduceMotion && restMediaWave.tick % 3 === 0 && (next > 0.005 || moved))
                            restMediaWave.jitter = restMediaWave.jitter.map(() => 0.7 + Math.random() * 0.5);
                        if (moved) restMediaWave.shown = next;
                    }
                }
                Row {
                    id: musicBars
                    visible: Media.playing
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Repeater {
                        model: 5
                        Rectangle {
                            required property int index
                            readonly property real shape: [0.5, 0.85, 1, 0.75, 0.55][index]
                            readonly property real jitter: restMediaWave.jitter[index]
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3; radius: 1.5
                            readonly property real liveH: Math.round(Math.max(3, 3 + 12 * Math.min(1, Math.sqrt(restMediaWave.shown) * shape * jitter * 0.95)))
                            readonly property real pauseH: Math.max(4, 13 * shape * 0.48)
                            height: Media.playing && !Settings.onlyNeeded ? liveH : pauseH
                            color: Media.artAt(index / 4)
                            opacity: Media.playing ? 1 : 0.55
                            Behavior on height { enabled: !Media.playing; NumberAnimation { duration: Theme.waveSettleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                            Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                            Behavior on color { ColorAnimation { duration: Theme.artMs } }
                        }
                    }
                }
            }
        }
    }
}
