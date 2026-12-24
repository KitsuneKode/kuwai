import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import "islandGestures.mjs" as IslandGestures
import "panelSwipe.mjs" as PanelSwipe
import "notchWheel.mjs" as NotchWheel

Item {
    id: rest
    readonly property bool onScreen: visible && opacity > 0.01 && !Saver.locked && !Saver.screensOff && !Saver.showing
    required property var bar
    readonly property alias soonLabel: soonLabel
    readonly property alias t3word: t3word
    readonly property Item meetAside: rightGroup.meetAside
    readonly property Item privacyRow: rightGroup.privacyRow
    readonly property Item statusRow: rightGroup.statusRow
    readonly property Item momentTrail: rightGroup.momentTrail
    readonly property Item trailingBox: rightGroup.trailingBox
    readonly property Item restMediaWave: rightGroup.restMediaWave
    readonly property Item statusControl: rightGroup.statusControl
    readonly property Item agents: rightGroup.agents
    readonly property Item trailSys: rightGroup.trailSys
    readonly property Item t3mark: rightGroup.t3mark
    readonly property Item caffeineIcon: rightGroup.caffeineIcon
    readonly property bool leftAny: leadSys.visible || t3word.visible || momentLead.visible || actChip.visible || (pills.visible && pills.implicitWidth > 0)
    readonly property real leftW: leftAny ? leftGroup.implicitWidth : 0
    readonly property bool rightAny: meetAside.visible || privacyRow.visible || statusRow.visible || momentTrail.visible || trailingBox.visible
    readonly property real rightW: rightAny ? rightGroup.implicitWidth : 0
    readonly property real side: Math.max(leftW, rightW)
    readonly property bool balanced: Math.abs(leftW - rightW) < 10
    readonly property bool pillsHovered: pills.hovered
    property int musicHovers: 0
    function overItem(it, x, y) {
        if (!it || !it.visible) return false;
        const p = it.mapFromItem(rest, x, y);
        return p.x >= -Theme.s1 && p.x <= it.width + Theme.s1 && p.y >= -Theme.s1 && p.y <= it.height + Theme.s1;
    }
    function pullDown(x, y) {
        if (overItem(soonLabel, x, y)) { Island.open("calendar", rest.bar.screenName, "pointer", "island"); return true; }
        if (overItem(caffeineIcon, x, y)) { Notifs.openControls("", "pointer", rest.bar.screenName); return true; }
        if (overItem(meetAside, x, y)) { Meeting.openOn(rest.bar.screenName); return true; }
        if (rest.musicSides && rest.overMusic(x, y)) { Island.open("media", rest.bar.screenName, "pointer", "island"); return true; }
        const onAct = rest.compact || overItem(actChip, x, y) || overItem(trailingBox, x, y);
        if (onAct) {
            if (rest.activity === "auth") { Island.summonAuth(rest.bar.screenName); return true; }
            if (rest.activity === "timer") { Island.open("timer", rest.bar.screenName, "pointer", "island"); return true; }
            if (rest.activity === "meet") { Meeting.openOn(rest.bar.screenName); return true; }
            if (rest.activity === "rec") { Clipboard.recordKey(); return true; }
            if (rest.activity === "vox") {
                if (DictationLive.phase === "recovered") DictationLive.bringBack();
                else DictationLive.open(rest.bar.screenName);
                return true;
            }
            if (rest.activity === "update") { Island.open("updates", rest.bar.screenName, "pointer", "island"); return true; }
            if (rest.activity === "shazam") { Activities.shazamOpen(rest.bar.screenName); return true; }
            if (rest.activity === "media") { Island.open("media", rest.bar.screenName, "pointer", "island"); return true; }
        }
        if (!Notifs.centerOpen) {
            Notifs.toggleCenter(x > rest.width * 0.62 ? "controls" : "notifications", "pointer", rest.bar.screenName);
            return true;
        }
        return false;
    }
    function overMusic(x, y) {
        for (const it of [restArtBox, restMediaWave]) {
            if (!it.visible) continue;
            const p = it.mapFromItem(rest, x, y);
            if (p.x >= -Theme.s1 && p.x <= it.width + Theme.s1 && p.y >= -Theme.s1 && p.y <= it.height + Theme.s1) return true;
        }
        return false;
    }
    readonly property bool musicHovered: musicHovers > 0
    readonly property string liveKind: ({ media: "music", update: "updates", moment: "" })[activity] ?? activity
    readonly property bool takeover: ["auth", "update", "vox", "meet", "rec", "timer", "shazam", "moment"].indexOf(activity) >= 0
    readonly property string restMode: bar && bar.restMode !== undefined ? bar.restMode : Settings.islandRest
    readonly property bool tuckedHere: bar && bar.tucked !== undefined ? bar.tucked : Settings.islandTucked
    readonly property bool splitHere: bar && bar.splitOn !== undefined ? bar.splitOn : Settings.islandSplit
    readonly property bool activitiesHere: bar && bar.activitiesShown !== undefined ? bar.activitiesShown : true
    readonly property bool urgentActivity: activity === "auth" || activity === "vox" || activity === "rec"
    readonly property bool stageTaken: compact && !mini
    readonly property bool wantCompact: (restMode === "minimal" || tuckedHere || (restMode === "auto" && takeover))
                                    && !Island.peek && !bar.recHold && (bar.returning || bar.pushed || (!bar.near && (!bar.hovered || bar.holdCompact)))
    property bool compact: wantCompact
    property real detail: 1
    onWantCompactChanged: {
        detailOut.stop();
        detailIn.stop();
        if (Theme.reduceMotion || !onScreen || bar.returning) { compact = wantCompact; detail = 1; return; }
        if (wantCompact) { if (!compact) detailOut.start(); return; }
        if (compact) detail = 0;
        compact = false;
        detailIn.start();
    }
    SequentialAnimation {
        id: detailOut
        NumberAnimation { target: rest; property: "detail"; to: 0; duration: Theme.durExit; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        ScriptAction { script: { rest.compact = true; detailIn.start(); } }
    }
    SequentialAnimation {
        id: detailIn
        PauseAnimation { duration: Theme.handoffMs * 3 }
        NumberAnimation { target: rest; property: "detail"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    readonly property bool marksHovered: rightGroup.hovered || leadSys.hovered || t3centre.hovered || t3word.hovered || (actHover.hovered && !rest.compact && rest.activity !== "" && rest.activity !== "media")
    readonly property bool mini: compact && activity === ""
    readonly property int markBudget: 2
    readonly property bool privacyOn: Activities.micInUse || Activities.camInUse || (Notifs.shareKnown && Notifs.dndMute) || (DictationLive.warm && !Activities.micInUse)
    readonly property var miniMarks: {
        if (!mini || helloFocus) return [];
        const want = [];
        if (privacyOn) want.push("privacy");
        if (activitiesHere && Caffeine.holdsUnlocked && !splitHere) want.push("caffeine");
        if (activitiesHere && AgentDesktops.count > 0) want.push("desk");
        if (activitiesHere) {
            const t3 = T3Code.total > 0 && !musicSides && !splitHere;
            if (t3 && T3Code.waiting > 0) want.push("t3");
            if (leadSys.any && !splitHere) want.push("sys");
            if (t3 && T3Code.waiting === 0) want.push("t3");
            if (Meeting.active) want.push("meet");
            if (soonText !== "") want.push("soon");
            if (Notifs.missed.length > 0) want.push("missed");
        }
        if (!!Display.hdrOn[bar.screenName]) want.push("hdr");
        if (activitiesHere && Caffeine.on && Caffeine.news && !splitHere && !Caffeine.holdsUnlocked) want.push("caffeine");
        return want;
    }
    readonly property var miniShown: miniMarks.slice(0, markBudget)
    readonly property var miniHeld: miniMarks.slice(markBudget)
    function shows(mark) { return !mini || miniShown.indexOf(mark) >= 0; }
    readonly property real clockW: compact && !mini ? 0 : clock.width
    readonly property real gaps: mini ? (rightW > 0 ? 12 : 0)
                               : compact ? (leftW > 0 && rightW > 0 ? gap : 0) : gap * 2
    readonly property real miniLead: mini ? leftW : 0
    readonly property real miniL: miniLead > 0 ? miniLead + 12 : 0
    readonly property real miniR: rightW > 0 ? rightW + 12 : 0
    readonly property bool miniBoth: (miniL > 0 && miniR > 0 || splitHere && (miniL > 0 || miniR > 0)) && !musicSides
    readonly property real miniLeft: miniBoth ? Math.max(miniL, miniR) : miniL
    readonly property real miniRight: miniBoth ? Math.max(miniL, miniR) : miniR
    readonly property real miniCore: clock.width + (soonText ? soonLabel.implicitWidth + 12 : 0)
    readonly property real miniContent: miniCore + miniLeft + miniRight
    readonly property real miniPad: Math.max(miniLeft, (56 - miniContent) / 2 + miniLeft)
    readonly property bool momentBare: activity === "moment" && !!Moments.now && !Moments.now.value
        && Moments.now.kind !== "battery" && Moments.now.kind !== "device" && String(Moments.now.kind || "").indexOf("limit:") !== 0
    readonly property bool momentUnified: activity === "moment" && !!Moments.now && (inlineMoment(Moments.now.kind) || momentBare)
    function inlineMoment(kind) { return kind === "hello" || kind === "focus" || kind === "caffeine" || kind === "note"; }
    readonly property bool momentJoined: !compact && activity === "moment" && !helloFocus
    readonly property bool helloFocus: activity === "moment" && Moments.now && Moments.now.kind === "hello"
    property real chromeReveal: 1
    NumberAnimation {
        id: chromeRevealAnim
        target: rest
        property: "chromeReveal"
        to: 1
        duration: Theme.enterMs + 120
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.easeOut
    }
    Component.onCompleted: { if (helloFocus) chromeReveal = 0; if (Moments.now) lastMoment = Moments.now; }
    Connections {
        target: Moments
        function onNowChanged() {
            if (Moments.now && Moments.now.kind === "hello" && rest.activity === "moment") {
                chromeRevealAnim.stop();
                rest.chromeReveal = 0;
            } else if (rest.chromeReveal < 0.99 && !chromeAfterMoment.running) {
                chromeRevealAnim.from = rest.chromeReveal;
                chromeRevealAnim.restart();
            }
        }
    }
    implicitWidth: helloFocus ? Math.max(120, momentLead.implicitWidth + 28)
                 : mini ? Math.max(56, miniContent)
                 : compact ? ((momentUnified && !rightAny) || recSolo ? Math.max(56, leftW + gaps)
                              : Math.max(activity === "moment" ? 220 : 78, leftW + rightW + gaps
                                         + (t3centre.visible ? t3centre.implicitWidth + gap : 0)))
                 : balanced ? side * 2 + clockW + gaps
                            : leftW + rightW + clockW + gaps
    implicitHeight: 32
    readonly property int gap: 22
    readonly property bool joined: !compact && ["update", "meet", "auth", "timer"].indexOf(activity) >= 0
    readonly property bool musicInPill: splitHere && (!!bar.mediaAside || ["vox", "meet", "rec", "timer", "update", "shazam"].indexOf(activity) >= 0)
    readonly property bool restMusic: activitiesHere && bar.player && Settings.restMedia && !!Media.active && !Media.dismissed && !musicInPill

    readonly property bool musicSides: activity === "media" || (restMusic && !Media.playing && activity === "")
    readonly property string timerLeft: Timers.next ? Timers.clock(Timers.remaining(Timers.next)) : ""
    readonly property var soonEvent: {
        const t = bar.now.getTime();
        return Calendar.events.find(e => !e.allDay && e.start > t && e.start - t <= 30 * 60000) || null;
    }
    readonly property string soonText: soonEvent ? soonEvent.title + " · " + Math.max(1, Math.round((soonEvent.start - bar.now.getTime()) / 60000)) + "m" : ""
    readonly property bool recDot: Clipboard.recSince > 0 && bar.recShow === "dot"
    readonly property bool recSolo: compact && activity === "rec" && !rightAny
    readonly property string recWhat: (Clipboard.recPaused ? (Clipboard.recLockPaused ? "Recording paused while locked" : "Recording paused") : "Recording") + (Clipboard.recKnown ? " " + Clipboard.recordedOn.join(" and ") : "")
    readonly property string activityDetail: {
        const line = s => { s = String(s || "").trim(); return s.length > 70 ? s.slice(0, 69) + "…" : s; };
        if (activity === "update" && Updates.app.change) return Updates.app.doing + " · click for details";
        if (activity === "update") return [Updates.phaseLabel || "Updating", line(Updates.currentLine)].filter(x => x).join(" · ") + " · click for details";
        if (activity === "vox") return DictationLive.phase === "recovered" ? "Kept because the window changed · click to bring it back"
            : DictationLive.commanding ? "A command" + (!DictationLive.hidden && DictationLive.app ? " for " + DictationLive.app : "") + " · right-click to cancel"
            : DictationLive.phase === "do-ask" ? DictationLive.said + " · click to answer · right-click to leave it"
            : DictationLive.live || DictationLive.writing ? "Dictating" + (DictationLive.app ? " into " + DictationLive.app : "") + " · click for more · right-click to cancel"
            : DictationLive.said;
        if (activity === "meet") return (Meeting.paused ? "Meeting paused · right-click to resume" : "Recording a meeting · right-click to pause") + " · click for the transcript";
        if (activity === "auth") return Island.authScreen === bar.screenName ? "Password needed" : "Password needed · click to bring it here";
        if (activity === "rec") return Clipboard.recStopping ? "Saving the recording…" : recWhat + " · " + Clipboard.recClock(Clipboard.recElapsed) + " · click to stop";
        if (activity === "timer" && Timers.next) return Timers.next.label + " · " + timerLeft + " left" + (Timers.timers.length > 1 ? " · " + (Timers.timers.length - 1) + " more" : "") + " · click for controls, right-click to pause";
        if (activity === "shazam") return Activities.shazamFound ? "Found: " + Activities.shazamFound.title + " · click for Cider / YT Music" : "Listening for a song… · right-click to stop";
        if (activity === "media") return Media.playing ? "Now playing · click for controls" : "Click for controls";
        if (restMusic && !Media.playing && activity === "") return "Paused · click for controls · right-click to play";
        return "";
    }

    Accessible.role: Accessible.Button
    Accessible.name: activity === "moment" && Moments.now ? (Moments.now.spoken || [Moments.now.label, Moments.now.value].filter(x => x).join(", "))
        : activity === "auth" ? "A password is needed"
        : activity === "vox" ? (DictationLive.commanding || DictationLive.phase.startsWith("do-") || DictationLive.phase === "did" ? "Command, " : "Dictation, ") + (DictationLive.writing ? "writing" : DictationLive.said || "listening")
        : activity === "meet" ? (Meeting.paused ? "Meeting paused, " : "Recording a meeting, ") + Meeting.clock(rest.meetNow)
        : activity === "rec" ? (Clipboard.recPaused ? (Clipboard.recLockPaused ? "Screen recording paused while locked, " : "Screen recording paused, ") : "Screen recording, ") + Clipboard.recClock(Clipboard.recElapsed)
        : activity === "timer" && Timers.next ? Timers.next.label + ", " + timerLeft + " left"
        : activity === "update" ? "Updating"
        : activity === "shazam" ? "Shazam"
        : activity === "media" && bar.player ? "Now playing: " + (Media.title(bar.player) || "Unknown")
        : musicSides && bar.player ? "Paused: " + (Media.title(bar.player) || "Unknown")
        : Dates.clock(bar.now) + (soonText ? ", " + soonText : "")
    Accessible.description: activityDetail
    Accessible.onPressAction: rest.press()
    function press() {
        if (agentMoment) { const m = Moments.now; Moments.dismissNow(); if (m && m.go) m.go(); return; }
        if (activity === "auth") { Island.summonAuth(bar.screenName); return; }
        if (activity === "update") { Island.open("updates", bar.screenName, "pointer", "island"); return; }
        if (activity === "rec") { Clipboard.recordKey(); return; }
        if (activity === "vox") { if (DictationLive.phase === "recovered") DictationLive.bringBack(); else DictationLive.open(bar.screenName); return; }
        if (activity === "meet") { Meeting.openOn(bar.screenName); return; }
        if (activity === "shazam") { Activities.shazamOpen(bar.screenName); return; }
        if (musicSides) { Island.open("media", bar.screenName, "pointer", "island"); return; }
        bar.full = true; bar.grown = true;
    }

    readonly property string activity: DictationLive.hosts && DictationLive.phase === "do-ask" ? "vox"
        : Island.authPending ? "auth"
        : DictationLive.inIsland && !(!!Moments.now && Moments.now === DictationLive.keptMoment) ? "vox"
        : recDot ? "rec"
        : !activitiesHere ? ""
        : Moments.now ? "moment"
        : Meeting.active ? "meet"
        : Timers.next ? "timer"
        : (Activities.shazamListening || Activities.shazamFound) ? "shazam"
        : bar.player && bar.player.isPlaying && Settings.restMedia && !bar.mediaAside ? "media"
        : !splitHere && Updates.running ? "update"
        : ""

    property real actReveal: 1
    property string lastActivity: ""
    onActivityChanged: {
        if (lastActivity === "moment" && activity !== "moment") {
            if (onScreen && !Theme.reduceMotion) {
                momentGhost.show = momentGhost.width > 0 ? 1 : 0;
                trailGhost.show = trailGhost.width > 0 ? 1 : 0;
                momentOut.restart();
                chromeRevealAnim.stop();
                chromeReveal = 0;
                chromeAfterMoment.restart();
            } else {
                momentHeld = false;
            }
        }
        if (activity !== "moment" && chromeReveal < 0.99 && !chromeAfterMoment.running) { chromeRevealAnim.from = chromeReveal; chromeRevealAnim.restart(); }
        if (lastActivity !== "" && lastActivity !== "moment" && activity !== lastActivity && !Theme.reduceMotion && actGhost.width > 0) {
            const at = actChip.mapToItem(rest, 0, 0);
            actOut.stop();
            actGhost.x = at.x;
            actGhost.y = at.y;
            actGhost.show = 1;
            actOut.restart();
        }
        if (activity !== "" && activity !== "moment" && !Theme.reduceMotion) { actReveal = 0; actIn.restart(); }
        if (activity === "moment") { Qt.callLater(placeMomentGhosts); momentSettled.restart(); }
        lastActivity = activity;
    }
    function placeMomentGhosts() {
        if (activity !== "moment" || !onScreen || Theme.reduceMotion) return;
        for (const g of [momentGhost, trailGhost]) {
            const at = g.sourceItem.mapToItem(rest, 0, 0);
            g.x = at.x;
            g.y = at.y;
            g.width = g.sourceItem.visible ? g.sourceItem.width : 0;
            g.height = g.sourceItem.height;
            g.scheduleUpdate();
        }
        momentHeld = true;
    }
    Timer { id: momentSettled; interval: Theme.settleMs * 3; onTriggered: rest.placeMomentGhosts() }
    Connections {
        target: Moments
        function onNowChanged() { if (rest.activity === "moment") { Qt.callLater(rest.placeMomentGhosts); momentSettled.restart(); } }
    }
    ShaderEffectSource {
        id: momentGhost
        sourceItem: momentLead
        live: false
        hideSource: false
        property real show: 0
        opacity: Math.max(0.002, show)
        visible: rest.momentHeld
    }
    ShaderEffectSource {
        id: trailGhost
        sourceItem: momentTrail
        live: false
        hideSource: false
        property real show: 0
        opacity: Math.max(0.002, show)
        visible: rest.momentHeld
    }
    property bool momentHeld: false
    Timer { id: chromeAfterMoment; interval: Theme.handoffMs; onTriggered: { chromeRevealAnim.from = rest.chromeReveal; chromeRevealAnim.restart(); } }
    property var lastMoment: ({})
    Connections { target: Moments; function onNowChanged() { if (Moments.now) rest.lastMoment = Moments.now; } }
    ParallelAnimation {
        id: momentOut
        onFinished: if (rest.activity !== "moment") rest.momentHeld = false
        NumberAnimation { target: momentGhost; property: "show"; to: 0; duration: Theme.durExit; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: trailGhost; property: "show"; to: 0; duration: Theme.durExit; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    ShaderEffectSource {
        id: actGhost
        sourceItem: actChip
        live: false
        hideSource: false
        width: actChip.width
        height: actChip.height
        property real show: 0
        opacity: Math.max(0.002, show)
        visible: actChip.visible || show > 0
        NumberAnimation on show { id: actOut; running: false; to: 0; duration: Theme.quickMs - 10; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    NumberAnimation {
        id: actIn
        target: rest; property: "actReveal"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
        onFinished: if (rest.onScreen && actChip.visible && !Theme.reduceMotion) actGhost.scheduleUpdate()
    }

    property real meetNow: Date.now()
    TickListener {
        every: "second"
        running: Meeting.active && rest.onScreen
        triggeredOnStart: true
        onTriggered: rest.meetNow = Date.now()
    }

    Row {
      id: leftGroup
      onXChanged: rest.placeMomentGhosts()
      anchors.verticalCenter: parent.verticalCenter
      x: helloFocus || (rest.compact && momentUnified) || recSolo ? Math.round((rest.width - leftW) / 2)
         : mini ? clock.x - 12 - leftW
         : 0
      spacing: 10
    SysMarks { id: leadSys; opacity: rest.detail; bar: rest.bar; updateOffStage: Updates.running && rest.activity !== "update"; visible: rest.mini && any && !rest.helloFocus && rest.activitiesHere && !rest.splitHere && rest.shows("sys"); anchors.verticalCenter: parent.verticalCenter }
    RestMark {
        id: t3word
        opacity: rest.detail
        visible: rest.mini && T3Code.total > 0 && !rest.helloFocus && !rest.musicSides && rest.activitiesHere && !rest.splitHere && rest.shows("t3")
        anchors.verticalCenter: parent.verticalCenter
        wordmark: "T3"
        tone: T3Code.waiting > 0 ? Theme.orange : Theme.cyan
        previews: true
        onPreviewRequested: if (Island.panel === "") Island.preview("t3", rest.bar.screenName)
        onClicked: T3Code.openBest()
    }
    Row {
        id: momentLead
        onXChanged: rest.placeMomentGhosts()
        visible: rest.activity === "moment"
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        readonly property var m: Moments.now || rest.lastMoment
        Item {
            visible: !!parent.m.glyph || !!parent.m.image
            width: 22; height: 22
            anchors.verticalCenter: parent.verticalCenter
            ClippingRectangle {
                anchors.fill: parent
                radius: momentLead.m.round ? width / 2 : 0
                color: "transparent"
                visible: momentPic.status === Image.Ready
                Image { id: momentPic; onStatusChanged: if (status === Image.Ready) Qt.callLater(rest.placeMomentGhosts); anchors.fill: parent; source: Theme.mark(momentLead.m.image); sourceSize: Qt.size(44, 44); fillMode: momentLead.m.round ? Image.PreserveAspectCrop : Image.PreserveAspectFit; asynchronous: true; mipmap: true }
            }
            Rectangle {
                visible: !!momentLead.m.t3Badge && momentPic.status === Image.Ready && momentT3Badge.status === Image.Ready
                anchors { right: parent.right; bottom: parent.bottom; rightMargin: -2; bottomMargin: -2 }
                width: Math.round(parent.width * 0.5); height: width; radius: Math.round(width / 3)
                color: Theme.cutout
                Image {
                    id: momentT3Badge
                    anchors.centerIn: parent
                    width: parent.width - 2; height: width
                    sourceSize: Qt.size(20, 20)
                    source: momentLead.m.t3Badge || ""
                    asynchronous: true; smooth: true; mipmap: true
                }
            }
            Icon { visible: !momentPic.visible && momentLead.m.kind !== "command"; anchors.centerIn: parent; nerd: momentLead.m.glyph || ""; size: Theme.glyphM; color: momentLead.m.kind !== "device" && momentLead.m.kind !== "power" && momentLead.m.tone ? Theme.legible(momentLead.m.tone) : Theme.textPrimary }
            CommandMark { visible: momentLead.m.kind === "command"; anchors.centerIn: parent; m: momentLead.m; onSettled: rest.placeMomentGhosts() }
        }
        Label {
            visible: !!parent.m.label && parent.m.kind !== "device"
            anchors.verticalCenter: parent.verticalCenter
            text: parent.m.label || ""
            size: Theme.tBody; weight: Theme.wSemibold
            color: Theme.textPrimary
        }
        Label {
            visible: !!parent.m.value && (rest.inlineMoment(parent.m.kind)
                     || (rest.momentJoined && parent.m.kind !== "device" && parent.m.kind !== "power" && parent.m.kind !== "battery"))
            anchors.verticalCenter: parent.verticalCenter
            text: parent.m.value ? " · " + parent.m.value : ""
            size: Theme.tBody; weight: Theme.wMedium; rounded: true
            color: Theme.legible(parent.m.valueTone || parent.m.tone || Theme.textSecondary)
            tabular: true
        }
    }
    readonly property bool videoArt: (activity === "media" || (restMusic && !Media.playing)) && restArt.wide
    Row {
        id: actChip
        visible: ((rest.activity !== "" && rest.activity !== "moment")
                 || (rest.restMusic && !Media.playing && rest.activity === "")) && !rest.helloFocus
        opacity: rest.chromeReveal * rest.actReveal
        scale: 0.97 + 0.03 * rest.actReveal
        layer.enabled: rest.actReveal < 0.999
        layer.smooth: true
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 12; blur: (1 - rest.actReveal) * 0.25; autoPaddingEnabled: true }
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        Item {
            readonly property int artPx: Theme.sp(Theme.s5 - Theme.s1)
            width: rest.activity === "vox" ? voxLead.implicitWidth : rest.videoArt ? 32 : artPx; height: artPx
            anchors.verticalCenter: parent.verticalCenter

            Icon {
                visible: rest.activity === "auth"
                anchors.centerIn: parent
                name: "lock-key"; size: Theme.sp(Theme.glyphS)
                active: true
                color: Theme.orange
                SequentialAnimation on opacity {
                    running: rest.onScreen && rest.activity === "auth" && !Theme.reduceMotion
                    loops: 1
                    NumberAnimation { to: 0.55; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                    NumberAnimation { to: 1; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                }
            }
        RecordMark {
            objectName: "recordDot"
            visible: rest.activity === "rec"
            paused: Clipboard.recPaused
            saving: Clipboard.recStopping
            anchors.centerIn: parent
        }
        StatRing {
            visible: rest.activity === "timer"
            anchors.centerIn: parent
            size: Theme.sp(Theme.glyphM)
            stroke: 2.5
            value: Timers.next ? Timers.fraction(Timers.next) : 0
            color: Timers.next && Timers.next.pomo ? (Timers.next.pomo.phase === "work" ? Theme.red : Theme.green) : Theme.orange
            text: ""
            label: ""
        }
            StatRing {
                visible: rest.activity === "update"
                anchors.centerIn: parent
                size: Theme.sp(updateApp.shown ? Theme.glyphL : Theme.glyphM)
                stroke: updateApp.shown ? 2 : 2.5
                value: Updates.progress
                color: Theme.accent
                text: ""
                label: ""
                IconImage {
                    id: updateApp
                    readonly property bool shown: Updates.app.icon !== "" && status !== Image.Error
                    visible: shown
                    anchors.centerIn: parent
                    implicitSize: Theme.sp(Theme.tBody)
                    source: Updates.app.change ? Updates.app.icon : ""
                    asynchronous: true
                    mipmap: true
                }
            }
            DictationMark {
                id: voxLead
                visible: rest.activity === "vox"
                anchors.centerIn: parent
                lead: true
                moving: rest.onScreen && (DictationLive.screen === "" || DictationLive.screen === rest.bar.screenName)
            }
            MeetingMark {
                visible: rest.activity === "meet"
                anchors.centerIn: parent
                lead: true
                moving: rest.onScreen
                time: false
            }
            Text {
                textFormat: Text.PlainText
                visible: rest.activity === "alert"
                anchors.centerIn: parent
                text: Alerts.active.length ? Alerts.active[0].glyph : ""
                font.family: Theme.fontGlyph
                font.pixelSize: 15
                color: Alerts.active.length && Alerts.active[0].level === "crit" ? Theme.red : Theme.orange
                HoverHandler { id: alertHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: Island.open("system", rest.bar.screenName, "pointer", "island") }
                Tip { text: Alerts.active.length ? Alerts.active.map(a => a.title).join(" · ") : ""; shown: alertHover.hovered; below: true }
                Accessible.role: Accessible.Button
                Accessible.name: Alerts.active.length ? Alerts.active.map(a => a.title).join(", ") : "Warning"
                Accessible.description: "Opens System"
                Accessible.onPressAction: Island.open("system", rest.bar.screenName, "pointer", "island")
            }
            Item {
                visible: rest.activity === "shazam"
                anchors.centerIn: parent
                width: Theme.sp(22); height: Theme.sp(22)
                ClippingRectangle {
                    visible: !!Activities.shazamFound && !!Activities.shazamFound.coverArt
                    anchors.centerIn: parent
                    width: Theme.sp(20); height: Theme.sp(20); radius: Theme.r1 - 3
                    color: Theme.pill
                    ArtImage { anchors.fill: parent; source: Activities.shazamFound ? (Activities.shazamFound.coverArt || "") : ""; px: 40 }
                }
                ShazamMark {
                    visible: !Activities.shazamFound || !Activities.shazamFound.coverArt
                    anchors.centerIn: parent
                    size: Theme.sp(Theme.glyphS)
                }
            }
            ClippingRectangle {
                id: restArtBox
                visible: rest.activity === "media" || (rest.restMusic && !Media.playing)
                opacity: Media.playing ? 1 : 0.55
                Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                anchors.centerIn: parent
                width: rest.videoArt ? 32 : parent.artPx; height: rest.videoArt ? 18 : parent.artPx; radius: rest.videoArt ? 4 : 5
                color: Theme.pill
                ArtImage { id: restArt; anchors.fill: parent; source: rest.bar.player ? Media.cover : ""; px: 40; player: rest.bar.player; frame: MediaFrame }
                ImageEdge { visible: restArt.ready || restArt.framed; radius: rest.videoArt ? 4 : 5 }
            }
            MusicTap { visible: restArtBox.visible; rest: rest }
        }
        Label {
            visible: rest.joined && text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: rest.activity === "update" ? Updates.app.change ? Updates.app.stage : Math.round(Updates.progress * 100) + "%"
                : rest.activity === "meet" ? Meeting.clock(rest.meetNow)
                : rest.activity === "auth" ? "Password"
                : rest.activity === "timer" ? rest.timerLeft : ""
            size: Theme.tBody; weight: Theme.wSemibold; rounded: true
            color: Theme.textPrimary
            tabular: true
        }
        HoverHandler { id: actHover; cursorShape: rest.activity !== "" && rest.activity !== "media" ? Qt.PointingHandCursor : Qt.ArrowCursor }
        Tip { text: rest.activityDetail; shown: actHover.hovered; below: true }
    }

    Capsules { id: pills; bar: rest.bar; tips: false; visible: Settings.restWorkspaces && !rest.compact && !rest.helloFocus; opacity: rest.chromeReveal * rest.detail; anchors.verticalCenter: parent.verticalCenter }
    }

    readonly property var hint: pills.hint
    property var shownHint: null
    onHintChanged: { if (hint) { shownHint = hint; hintOut.stop(); } else hintOut.restart(); }
    Timer { id: hintOut; interval: 120; onTriggered: rest.shownHint = null }
    readonly property real hintOn: shownHint && !compact ? 1 : 0
    property real hintFade: hintOn
    Behavior on hintFade { NumberAnimation { duration: rest.hintOn ? Theme.hoverMs : Theme.colorMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Item {
        id: hintBox
        visible: opacity > 0.01
        opacity: rest.hintFade * rest.chromeReveal
        x: clock.x + clock.width / 2 - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: hintRow.implicitWidth
        height: 20
        readonly property var apps: rest.shownHint ? pills.entries(rest.shownHint.id) : []
        Row {
            id: hintRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Icon {
                visible: !!rest.shownHint && rest.shownHint.screen !== ""
                anchors.verticalCenter: parent.verticalCenter
                name: rest.shownHint && rest.shownHint.screen === "Laptop" ? "laptop" : "monitor"
                size: Theme.sp(Theme.tSub)
                color: Theme.textTertiary
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: rest.shownHint ? pills.num(rest.shownHint.id) : ""
                size: Theme.tHeadline; weight: Theme.wSemibold; rounded: true
                color: Theme.accent
                tabular: true
            }
            Repeater {
                model: hintBox.apps.slice(0, 2)
                Item {
                    required property var modelData
                    width: Theme.sp(16); height: width
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property string path: NotifAdapters.iconSource(modelData.icon)
                    IconImage { anchors.fill: parent; visible: parent.path !== ""; source: parent.path; asynchronous: true }
                    Icon { visible: parent.path === ""; anchors.centerIn: parent; name: "app-window"; size: Theme.sp(Theme.tSub); color: Theme.textSecondary }
                }
            }
            Label {
                visible: hintBox.apps.length === 0
                anchors.verticalCenter: parent.verticalCenter
                text: "empty"
                size: Theme.tBody; weight: Theme.wMedium
                color: Theme.textTertiary
            }
        }
    }

    RestMark {
        id: t3centre
        opacity: rest.detail
        visible: rest.stageTaken && T3Code.total > 0 && !rest.momentUnified && !rest.helloFocus && rest.activity !== "moment" && rest.activitiesHere && !rest.splitHere
        x: Math.round(t3x.value)
        Spring { id: t3x; tier: t3x.target >= t3x.value ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.3; target: (rest.width - t3centre.width) / 2; Component.onCompleted: settle() }
        anchors.verticalCenter: parent.verticalCenter
        wordmark: "T3"
        tone: T3Code.waiting > 0 ? Theme.orange : Theme.cyan
        previews: true
        onPreviewRequested: if (Island.panel === "") Island.preview("t3", rest.bar.screenName)
        onClicked: T3Code.openBest()
    }

    readonly property Item clockItem: clock
    readonly property bool clockShown: (!rest.compact || rest.mini) && !rest.helloFocus && rest.chromeReveal > 0.01
    property bool clockHidden: false
    IslandClock {
        id: clock
        visible: rest.clockShown && !rest.clockHidden
        opacity: (1 - rest.hintFade) * rest.chromeReveal * (rest.activity === "" ? 1 : rest.detail)
        onVisibleChanged: if (visible && clockX.alive && typeof clockX.settle === "function") clockX.settle()
        now: rest.bar.now; size: Theme.tHeadline
        rounded: false
        weight: Theme.wMedium
        color: Theme.clockInk
        x: Math.round(clockX.value)
        Spring { id: clockX; tier: clockX.target >= clockX.value ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.3; target: rest.mini ? rest.miniPad : (rest.balanced ? rest.side : rest.leftW) + rest.gap; Component.onCompleted: settle() }
        anchors.verticalCenter: parent.verticalCenter
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { margin: Theme.s2; onTapped: { rest.bar.full = true; rest.bar.grown = true; } }
        Accessible.role: Accessible.Button
        Accessible.name: Dates.clock(rest.bar.now)
        Accessible.description: "Opens the island"
        Accessible.onPressAction: { rest.bar.full = true; rest.bar.grown = true; }
    }
    Label {
        id: soonLabel
        visible: rest.mini && rest.soonText !== "" && !rest.helloFocus && rest.shows("soon")
        opacity: rest.chromeReveal * rest.detail
        x: clock.x + clock.width + 12
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, 220)
        elide: Text.ElideRight
        text: rest.soonText
        size: Theme.tBody; weight: Theme.wMedium
        color: Theme.textSecondary
    }

    IslandRestRight {
        id: rightGroup
        rest: rest
    }

    readonly property bool agentMoment: activity === "moment" && !!Moments.now && !!Moments.now.go
    Spring { id: pull; tier: Theme.springFast; epsilon: 0.3 }
    Spring { id: nudgeX; tier: Theme.springFast; epsilon: 0.3 }
    Fling { id: pullFling }
    transform: Translate { x: nudgeX.value; y: pull.value }
    HoverHandler { enabled: rest.agentMoment && rest.compact; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        enabled: rest.agentMoment
        onTapped: point => {
            if (!rest.compact) {
                const l = momentLead.mapFromItem(rest, point.position.x, point.position.y);
                const overLead = momentLead.visible && l.x >= -Theme.s1 && l.x <= momentLead.width + Theme.s1 && l.y >= -Theme.s1 && l.y <= momentLead.height + Theme.s1;
                const t = momentTrail.mapFromItem(rest, point.position.x, point.position.y);
                const overTrail = momentTrail.visible && t.x >= -Theme.s1 && t.x <= momentTrail.width + Theme.s1 && t.y >= -Theme.s1 && t.y <= momentTrail.height + Theme.s1;
                if (!overLead && !overTrail) return;
            }
            const m = Moments.now; Moments.dismissNow(); if (m && m.go) m.go();
        }
    }
    Item {
        anchors.fill: parent
        z: -1
        DragHandler {
            target: null
            dragThreshold: 4
            grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
            property string axis: ""
            property bool canceled: false
            onCanceled: canceled = true
            onActiveChanged: {
                if (active) {
                    canceled = false;
                    axis = "";
                    pullFling.reset();
                    pullFling.add(0, 0);
                    pull.snap(pull.value);
                    nudgeX.snap(nudgeX.value);
                    return;
                }
                if (canceled) {
                    pull.target = 0;
                    nudgeX.target = 0;
                    return;
                }
                const usedAxis = axis || IslandGestures.lockAxis(translation.x, translation.y, "", 4);
                const vx = pullFling.vx() * 1000, vy = pullFling.vy();
                if (usedAxis === "x") {
                    rest.bar.sideSwipe(translation.x, vx);
                    nudgeX.velocity = Theme.reduceMotion ? 0 : vx;
                    nudgeX.target = 0;
                    pull.target = 0;
                    return;
                }
                const m = rest.agentMoment ? Moments.now : null, d = translation.y;
                const down = d > 28 || vy > Theme.swipeFlick, up = d < -22 || vy < -Theme.swipeFlick;
                if (m && down) { Moments.dismissNow(); if (m.list) m.list(rest.bar.screenName); }
                else if (m && up) { if (m.dismiss) m.dismiss(); Moments.dismissNow(); }
                else if (!m && up && rest.musicSides && !Media.playing) Media.dismiss();
                else if (!m && down && rest.musicSides && rest.overMusic(centroid.pressPosition.x, centroid.pressPosition.y)) Island.open("media", rest.bar.screenName, "pointer", "island");
                else if (!m && down) rest.pullDown(centroid.pressPosition.x, centroid.pressPosition.y);
                pull.velocity = Theme.reduceMotion ? 0 : vy * 1000;
                pull.target = 0;
                nudgeX.target = 0;
            }
            onTranslationChanged: {
                if (!active) return;
                pullFling.add(translation.x, translation.y);
                axis = IslandGestures.lockAxis(translation.x, translation.y, axis, 6);
                if (axis === "x") nudgeX.snap(Theme.swipeDamp(translation.x) * 0.65);
                else if (axis === "y") pull.snap(Theme.swipeDamp(translation.y));
            }
        }
    }

    TapHandler {
        enabled: !rest.agentMoment && rest.activity !== "timer" && rest.activity !== "meet" && rest.activity !== "vox"
            && !(rest.activity === "shazam" && Activities.shazamListening)
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => {
            if (rest.musicHovered) return;
            const s = statusControl.mapFromItem(rest, eventPoint.position.x, eventPoint.position.y);
            if (statusControl.visible && s.x >= 0 && s.x <= statusControl.width && s.y >= 0 && s.y <= statusControl.height) return;
            rest.bar.toggleNotchMenu();
        }
    }
    Timer { id: wheelXReset; interval: 160; onTriggered: { restWheel.sum = 0; restWheel.sumX = 0; restWheel.volAcc = 0; restWheel.axis = ""; restWheel.fired = false; } }
    LiveWheel {
        anchors.fill: parent
        z: 41
        enabled: !rest.agentMoment
        upright: false
        except: pills
        volume: Settings.notchWheelVolume
        kind: rest.liveKind
        screenName: rest.bar.screenName
    }
    MouseArea {
        id: restWheel
        anchors.fill: parent
        z: 40
        enabled: !rest.agentMoment
        acceptedButtons: Qt.NoButton
        hoverEnabled: false
        property real sum: 0
        property real sumX: 0
        property real volAcc: 0
        property string axis: ""
        property bool fired: false
        onEnabledChanged: if (!enabled) { sum = 0; sumX = 0; volAcc = 0; axis = ""; fired = false; wheelXReset.stop(); }
        onWheel: wheel => {
            const devType = wheel.device ? wheel.device.type : 0;
            const touch = PanelSwipe.isTouchpadWheel(devType, wheel.pixelDelta.y, wheel.pixelDelta.x, wheel.phase, wheel.angleDelta.y, wheel.angleDelta.x);
            if (!touch) {
                if (!Settings.notchWheelVolume || rest.pillsHovered || rest.overItem(pills, wheel.x, wheel.y)) {
                    wheel.accepted = false;
                    return;
                }
                const res = NotchWheel.wheelVolumeStep(volAcc, wheel.angleDelta.y, SessionState.mouseNatural);
                volAcc = res.acc;
                wheelXReset.restart();
                wheel.accepted = true;
                if (res.steps !== 0) {
                    const sink = PwState.defaultSink;
                    if (sink && sink.audio) {
                        if (res.steps > 0) sink.audio.muted = false;
                        sink.audio.volume = NotchWheel.nextVolume(sink.audio.volume, res.steps);
                    } else {
                        const pct = Math.abs(res.steps) * 5;
                        Quickshell.execDetached(["wpctl", "set-volume", "-l", "1.5", "@DEFAULT_AUDIO_SINK@", pct + "%" + (res.steps > 0 ? "+" : "-")]);
                    }
                }
                return;
            }
            const phased = wheel.phase !== Qt.NoScrollPhase;
            if (wheel.phase === Qt.ScrollBegin) { sum = 0; sumX = 0; axis = ""; fired = false; }
            if (wheel.phase === Qt.ScrollEnd) { sum = 0; sumX = 0; axis = ""; fired = false; wheelXReset.stop(); wheel.accepted = false; return; }
            if (wheel.phase === Qt.ScrollMomentum) { wheel.accepted = false; return; }
            if (fired) { wheel.accepted = true; return; }
            const dx = -PanelSwipe.wheelUpDelta(wheel.pixelDelta.x, wheel.angleDelta.x, wheel.inverted, SessionState.trackpadNatural, phased, true);
            const dy = -PanelSwipe.wheelUpDelta(wheel.pixelDelta.y, wheel.angleDelta.y, wheel.inverted, SessionState.trackpadNatural, phased, true);
            if (axis === "" && (dx !== 0 || dy !== 0)) axis = Math.abs(dx) > Math.abs(dy) ? "x" : "y";
            wheelXReset.restart();
            if (axis === "x") {
                if (dx === 0) { wheel.accepted = true; return; }
                sumX += dx;
                wheel.accepted = true;
                if (Math.abs(sumX) >= Theme.swipeThreshold) {
                    const dir = sumX;
                    sumX = 0;
                    sum = 0;
                    fired = true;
                    rest.bar.sideSwipe(dir, 0);
                }
                return;
            }
            if (dy === 0) { wheel.accepted = sum > 0; return; }
            sum = dy > 0 ? sum + dy : 0;
            wheel.accepted = sum > 0;
            if (sum < 60) return;
            sum = 0;
            sumX = 0;
            fired = true;
            rest.pullDown(wheel.x, wheel.y);
        }
    }

    TapHandler {
        enabled: rest.activity === "auth" || rest.activity === "vox" || rest.activity === "meet" || rest.activity === "update" || rest.activity === "rec" || rest.activity === "timer" || rest.activity === "shazam"
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onTapped: (point, button) => {
            if (!rest.compact) {
                const a = actChip.mapFromItem(rest, point.position.x, point.position.y);
                const overAct = actChip.visible && a.x >= -Theme.s1 && a.x <= actChip.width + Theme.s1 && a.y >= -Theme.s1 && a.y <= actChip.height + Theme.s1;
                const t = trailingBox.mapFromItem(rest, point.position.x, point.position.y);
                const overTrail = trailingBox.visible && t.x >= -Theme.s1 && t.x <= trailingBox.width + Theme.s1 && t.y >= -Theme.s1 && t.y <= trailingBox.height + Theme.s1;
                if (!overAct && !overTrail) return;
            }
            if (button === Qt.RightButton && rest.activity === "shazam") { Live.actOn("shazam", null); return; }
            if (button === Qt.RightButton && rest.activity !== "timer" && rest.activity !== "meet" && rest.activity !== "vox") return;
            if (rest.activity === "auth") { Island.summonAuth(rest.bar.screenName); return; }
            if (rest.activity === "update") { Island.open("updates", rest.bar.screenName, "pointer", "island"); return; }
            if (rest.activity === "rec") { Clipboard.recordKey(); return; }
            if (rest.activity === "timer") { if (button === Qt.RightButton) { Live.actOn("timer", null); } else Island.open("timer", rest.bar.screenName, "pointer", "island"); return; }
            if (rest.activity === "meet") { if (button === Qt.RightButton) Live.actOn("meet", null); else Meeting.openOn(rest.bar.screenName); return; }
            if (rest.activity === "vox") {
                if (button === Qt.RightButton) { if (DictationLive.phase === "do-ask") DictationLive.dismiss(); else if (Activities.voxActive || DictationLive.waking) DictationLive.cancel(); }
                else if (DictationLive.phase === "recovered") DictationLive.bringBack();
                else DictationLive.open(rest.bar.screenName);
            }
            else if (rest.activity === "shazam") Activities.shazamOpen(rest.bar.screenName);
        }
    }

}
