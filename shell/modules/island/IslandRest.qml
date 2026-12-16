// The island at rest: workspaces · clock · status, with a live activity on
// either side while something is happening (Apple's compact presentation:
// a leading and a trailing view around the island). One at a time, by
// priority: dictation (voxtype) > Shazam > music. The privacy dot (an app
// is using the microphone) is always shown when true.
//
//   ◉ mic  ● ▮ ● ●  23:29  ▂▄▆ ▭  0:07        dictating
//   ♫ art  ● ▮ ● ●  23:29  ▂▄▆ ▭  ▂▅▃▆        music playing
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.services
import "islandGestures.mjs" as IslandGestures
import "panelSwipe.mjs" as PanelSwipe

Item {
    id: rest
    readonly property bool onScreen: visible && !Saver.locked && !Saver.screensOff && !Saver.showing
    required property var bar
    // Left (activity + pills) and right (status + activity) take the same
    // width, so the time sits in the middle; the gap either side of it is
    // wider than the spacing inside each group (Apple's grouping).
    readonly property bool leftAny: leadSys.visible || t3word.visible || momentLead.visible || actChip.visible || (pills.visible && pills.implicitWidth > 0)
    readonly property real leftW: leftAny ? leftGroup.implicitWidth : 0
    readonly property bool rightAny: meetAside.visible || privacyRow.visible || statusRow.visible || momentTrail.visible || trailingBox.visible
    readonly property real rightW: rightAny ? rightGroup.implicitWidth : 0
    readonly property real side: Math.max(leftW, rightW)
    // Centred only when the two sides are within a few pixels anyway. Past
    // that, padding the lighter side reads as a hole next to the time (it was
    // 48 px: 9 pills vs signal + battery left ~30 px of nothing), so the groups
    // sit at equal gaps and the time is off-centre by half the difference.
    readonly property bool balanced: Math.abs(leftW - rightW) < 10
    readonly property bool pillsHovered: pills.hovered
    // On the music's art or waveform: Now Playing opens from there instead
    // of the whole island growing (IslandBar.overPills).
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
    // Minimal (Settings → Bar & Island): only what's alive; workspaces, time
    // and status come back while you near the island or press Super+Alt+I.
    // "auto" (default): as always, but a moment that matters (a password, an
    // update, dictation, Shazam) takes the stage and the details step back,
    // like a live activity. Music doesn't: it plays for hours beside them.
    // "minimal": only what's alive, always. Either way, nearing the top edge,
    // hovering or Super+Alt+I brings the details back.
    readonly property bool takeover: ["auth", "update", "vox", "meet", "rec", "timer", "shazam", "moment"].indexOf(activity) >= 0
    // A live activity has the stage: the other activities step aside (it sat
    // between a ring and its own value); privacy dots and warnings stay.
    readonly property string restMode: bar && bar.restMode !== undefined ? bar.restMode : Settings.islandRest
    readonly property bool tuckedHere: bar && bar.tucked !== undefined ? bar.tucked : Settings.islandTucked
    readonly property bool splitHere: bar && bar.splitOn !== undefined ? bar.splitOn : Settings.islandSplit
    readonly property bool activitiesHere: bar && bar.activitiesShown !== undefined ? bar.activitiesShown : true
    readonly property bool urgentActivity: activity === "auth" || activity === "vox" || activity === "rec"
    readonly property bool stageTaken: compact && !mini
    readonly property bool wantCompact: (restMode === "minimal" || tuckedHere || (restMode === "auto" && takeover))
                                    && !Island.peek && !bar.near && !bar.recHold && (!bar.hovered || bar.holdCompact)
    property bool compact: wantCompact
    property real detail: 1
    onWantCompactChanged: {
        detailOut.stop();
        detailIn.stop();
        if (Theme.reduceMotion || !onScreen) { compact = wantCompact; detail = 1; return; }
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
    // On the small marks (agents, the dots): their tips and clicks, not a grown island.
    // Each of these answers for itself (its own tip, preview or click), so the
    // island holds still over them. T3 in the middle (t3centre, while music
    // has the stage) and its mini wordmark were missing: resting on them
    // opened Now Playing.
    readonly property bool marksHovered: agents.hovered || agents.open || leadSys.hovered || trailSys.hovered || t3mark.hovered || t3centre.hovered || t3word.hovered || missedHover.hovered || micHover.hovered || camHover.hovered || meetAsideHover.hovered || warmHover.hovered || (actHover.hovered && !rest.compact && rest.activity !== "" && rest.activity !== "media")
    // The mini notch: compact with nothing alive shows the time, and only
    // the time (plus a privacy dot when one is lit). Anything alive (music,
    // a moment, a password, dictation, a recording) takes its place.
    readonly property bool mini: compact && activity === ""
    readonly property int markBudget: 2
    readonly property bool privacyOn: Activities.micInUse || Activities.camInUse || (Notifs.shareKnown && Notifs.dndMute) || (DictationLive.warm && !Activities.micInUse)
    readonly property var miniMarks: {
        if (!mini || helloFocus) return [];
        const want = [];
        if (privacyOn) want.push("privacy");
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
        if (activitiesHere && Caffeine.on && Caffeine.news && !splitHere) want.push("caffeine");
        return want;
    }
    readonly property var miniShown: miniMarks.slice(0, markBudget)
    readonly property var miniHeld: miniMarks.slice(markBudget)
    function shows(mark) { return !mini || miniShown.indexOf(mark) >= 0; }
    readonly property real clockW: compact && !mini ? 0 : clock.width
    readonly property real gaps: mini ? (rightW > 0 ? 12 : 0)
                               : compact ? (leftW > 0 && rightW > 0 ? gap : 0) : gap * 2
    // What the mini notch holds, and the room either side when it's
    // narrower than the notch's minimum: the time sits in the middle.
    // Balanced by content, not padding: system news leads (leadSys), who's
    // active trails.
    readonly property real miniLead: mini ? leftW : 0
    // Marks on both sides: they mirror (the wider reserves both) and the
    // time stays dead centre. Marks on one side only: no mirrored void, the
    // notch hugs "time · marks" (a reserved empty side read as uneven).
    readonly property real miniL: miniLead > 0 ? miniLead + 12 : 0
    readonly property real miniR: rightW > 0 ? rightW + 12 : 0
    // Paused music puts a small cover on the left and T3 plus the pause
    // mark on the right. Mirroring the wider side reserved that width as
    // empty black before the cover. The two sides keep their own widths.
    // Split island (capsules either side): the time is the centre the
    // capsules balance around, so a one-sided mark mirrors too (the "•" of
    // something missed pushed the time left of the screen's middle).
    readonly property bool miniBoth: (miniL > 0 && miniR > 0 || splitHere && (miniL > 0 || miniR > 0)) && !musicSides
    readonly property real miniLeft: miniBoth ? Math.max(miniL, miniR) : miniL
    readonly property real miniRight: miniBoth ? Math.max(miniL, miniR) : miniR
    readonly property real miniCore: clock.width + (soonText ? soonLabel.implicitWidth + 12 : 0)
    readonly property real miniContent: miniCore + miniLeft + miniRight
    readonly property real miniPad: Math.max(miniLeft, (56 - miniContent) / 2 + miniLeft)
    // One piece, centred and hugging it: the hello, Focus, Caffeine, and any
    // moment with nothing to trail ("Copied", "Reply sent"), which sat at the
    // left of a 220 px notch with an empty right half.
    readonly property bool momentBare: activity === "moment" && !!Moments.now && !Moments.now.value
        && Moments.now.kind !== "battery" && Moments.now.kind !== "device" && String(Moments.now.kind || "").indexOf("limit:") !== 0
    readonly property bool momentUnified: activity === "moment" && Moments.now && (Moments.now.kind === "hello" || Moments.now.kind === "focus" || Moments.now.kind === "caffeine" || momentBare)
    readonly property bool momentJoined: !compact && activity === "moment" && !helloFocus
    // Welcome / Good morning: only the hello row, then the rest of the notch eases back in.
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
    // A hello already on stage when this row is built (fresh login) starts hidden too.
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
                 : compact ? (momentUnified || recSolo ? Math.max(56, leftW + gaps)
                              : Math.max(activity === "moment" ? 220 : 78, leftW + rightW + gaps
                                         + (t3centre.visible ? t3centre.implicitWidth + gap : 0)))
                 : balanced ? side * 2 + clockW + gaps
                            : leftW + rightW + clockW + gaps
    implicitHeight: 32
    readonly property int gap: 22
    // Activities whose value sits beside their icon when the full row shows.
    readonly property bool joined: !compact && ["update", "meet", "auth", "timer"].indexOf(activity) >= 0
    // Paused, the music stays (dimmed) while its player is open: it leaves
    // when the player closes, or when you swipe it up or right-click it.
    readonly property bool musicInPill: splitHere && (!!bar.mediaAside || ["vox", "meet", "rec", "timer", "update", "shazam"].indexOf(activity) >= 0)
    readonly property bool restMusic: activitiesHere && bar.player && Settings.restMedia && !!Media.active && !Media.dismissed && !musicInPill

    // Music owns the two sides (art leading, waveform trailing). Then a
    // second activity doesn't split itself around the clock as well: T3
    // folds into one "T3" mark after the time. (Split, it read as
    // "T3 [art] 21:43 ② • ····", nothing in its place.)
    readonly property bool musicSides: activity === "media" || (restMusic && !Media.playing && activity === "")
    readonly property string timerLeft: Timers.next ? Timers.clock(Timers.remaining(Timers.next)) : ""
    // The next calendar event within half an hour: the mini notch says so.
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
        if (activity === "update") return [Updates.phaseLabel || "Updating", line(Updates.currentLine)].filter(x => x).join(" · ") + " · click for details";
        if (activity === "vox") return DictationLive.phase === "recovered" ? "Kept because the window changed · click to bring it back"
            : DictationLive.commanding ? "A command" + (!DictationLive.hidden && DictationLive.app ? " for " + DictationLive.app : "") + " · right-click to cancel"
            : DictationLive.phase === "do-ask" ? DictationLive.said + " · click to answer · right-click to leave it"
            : DictationLive.live || DictationLive.writing ? "Dictating" + (DictationLive.app ? " into " + DictationLive.app : "") + " · click for more · right-click to cancel"
            : DictationLive.said;
        if (activity === "meet") return (Meeting.paused ? "Meeting paused · right-click to resume" : "Recording a meeting · right-click to pause") + " · click for the transcript";
        if (activity === "auth") return Island.authScreen === bar.screenName ? "Password needed" : "Password needed · click to bring it here";
        if (activity === "rec") return Clipboard.recStopping ? "Saving the recording…" : recWhat + " · " + Clipboard.recClock(Clipboard.recElapsed) + " · click to stop";
        if (activity === "timer" && Timers.next) return Timers.next.label + " · " + timerLeft + " left" + (Timers.timers.length > 1 ? " · " + (Timers.timers.length - 1) + " more" : "") + " · click for controls, right-click to cancel";
        if (activity === "shazam") return Activities.shazamFound ? "Found: " + Activities.shazamFound.title + " · click for Cider / YT Music" : "Listening for a song… · right-click to stop";
        if (activity === "media") return Media.playing ? "Now playing · click for controls" : "Click for controls";
        if (restMusic && !Media.playing && activity === "") return "Paused · click for controls · right-click to hide";
        return "";
    }

    // Screen readers: the resting notch is one button. Its name is what it
    // shows; pressing it does what a click there does (the clock: open it all).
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

    // Which live activity, if any.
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
        // A warning never takes the stage: it's a mark with its value
        // (SysMarks, e.g. 🌡 96°) beside the time or the music. Alone on the
        // stage it left an icon at one end and a number at the other with
        // nothing between, and hid the clock.
        : ""

    // A live activity arriving (or changing: dictating → writing, a timer
    // taking over from a recording) arrives like the capsules' content: from
    // 0.97, a blur clearing, while the notch springs to its new width.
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
      // Placed by x, not by switching anchors (anchors toggled by bindings
      // kept stale edges: the right group stayed on the hidden clock and sat
      // on top of the middle mark). Mini notch: the marks hug the time
      // (12 px) and spare room goes outside; hello: centred; else the edge.
      x: helloFocus || (rest.compact && momentUnified) || recSolo ? Math.round((rest.width - leftW) / 2)
         : mini ? clock.x - 12 - leftW
         : 0
      spacing: 10
    SysMarks { id: leadSys; opacity: rest.detail; bar: rest.bar; updateOffStage: Updates.running && rest.activity !== "update"; visible: rest.mini && any && !rest.helloFocus && rest.activitiesHere && !rest.splitHere && rest.shows("sys"); anchors.verticalCenter: parent.verticalCenter }
    // Mini notch, T3 at work: its name leads the time in its state's colour;
    // which threads, and how many, is the hover's job (rule 1).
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
    // ── Leading ──────────────────────────────────────────────────────────
    // A moment (services/Moments): earbuds connecting, Focus, low battery.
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
            // A face is round (Moments' hello); a device's photo isn't cut.
            ClippingRectangle {
                anchors.fill: parent
                radius: momentLead.m.round ? width / 2 : 0
                color: "transparent"
                visible: momentPic.status === Image.Ready
                Image { id: momentPic; onStatusChanged: if (status === Image.Ready) Qt.callLater(rest.placeMomentGhosts); anchors.fill: parent; source: momentLead.m.image || ""; sourceSize: Qt.size(44, 44); fillMode: momentLead.m.round ? Image.PreserveAspectCrop : Image.PreserveAspectFit; asynchronous: true; mipmap: true }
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
            Icon { visible: !momentPic.visible && momentLead.m.kind !== "command"; anchors.centerIn: parent; nerd: momentLead.m.glyph || ""; size: Theme.glyphM; color: momentLead.m.kind !== "device" && momentLead.m.kind !== "power" && momentLead.m.tone ? momentLead.m.tone : Theme.textPrimary }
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
            visible: !!parent.m.value && (parent.m.kind === "hello" || parent.m.kind === "focus" || parent.m.kind === "caffeine"
                     || (rest.momentJoined && parent.m.kind !== "device" && parent.m.kind !== "power" && parent.m.kind !== "battery"))
            anchors.verticalCenter: parent.verticalCenter
            text: parent.m.value ? " · " + parent.m.value : ""
            size: Theme.tBody; weight: Theme.wMedium; rounded: true
            color: parent.m.valueTone || parent.m.tone || Theme.textSecondary
            tabular: true
        }
    }
    // The live activity, as one thing: its icon or ring and, with the full
    // row showing, its value beside it ("◔ 60%"), not split to the far
    // ends with the pills between. Compact, Apple's split returns (icon
    // leading, value trailing). Rest on it: what it's doing, in words.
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
        spacing: 7
        Item {
            width: rest.activity === "vox" ? voxLead.implicitWidth : rest.videoArt ? 32 : 20; height: 20
            anchors.verticalCenter: parent.verticalCenter

            // A password prompt is waiting: a lock (click: bring it here).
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
        // A timer: a ring that empties as it runs.
        StatRing {
            visible: rest.activity === "timer"
            anchors.centerIn: parent
            size: 18
            stroke: 2.5
            value: Timers.next ? Timers.fraction(Timers.next) : 0
            // A pomodoro: red while you focus, green on a break; else a timer's orange.
            color: Timers.next && Timers.next.pomo ? (Timers.next.pomo.phase === "work" ? Theme.red : Theme.green) : Theme.orange
            text: ""
            label: ""
        }
        // Updating: a ring that fills as it goes (click: the Updates panel).
            StatRing {
                visible: rest.activity === "update"
                anchors.centerIn: parent
                size: 18
                stroke: 2.5
                value: Updates.progress
                color: Theme.accent
                text: ""
                label: ""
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
            // A warning that hasn't cleared: its mark, in its colour.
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
            // Music: the album art, tiny.
            ClippingRectangle {
                id: restArtBox
                visible: rest.activity === "media" || (rest.restMusic && !Media.playing)
                opacity: Media.playing ? 1 : 0.55
                Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                anchors.centerIn: parent
                width: rest.videoArt ? 32 : 20; height: rest.videoArt ? 18 : 20; radius: rest.videoArt ? 4 : 5
                color: Theme.pill
                // No cover (a browser tab often sends none): a note, not an empty grey square.
                ArtImage { id: restArt; anchors.fill: parent; source: rest.bar.player ? Media.cover : ""; px: 40; player: rest.bar.player; frame: MediaFrame }
                ImageEdge { visible: restArt.ready || restArt.framed; radius: rest.videoArt ? 4 : 5 }
                MusicTap {}
            }
        }
        Label {
            visible: rest.joined && text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: rest.activity === "update" ? Math.round(Updates.progress * 100) + "%"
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

    // ── The time, centred ────────────────────────────────────────────────
    // Hovering a pill, the clock steps aside for what that pill is: its
    // number and the apps open there (in the clock's own room, so the island
    // doesn't resize and slide the pills out from under the pointer).
    readonly property var hint: pills.hint
    property var shownHint: null
    onHintChanged: { if (hint) { shownHint = hint; hintOut.stop(); } else hintOut.restart(); }
    Timer { id: hintOut; interval: 120; onTriggered: rest.shownHint = null }   // no flicker gliding pill to pill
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
            // Another screen's: a small mark of which one.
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

    // A live activity has the stage (dictation, a recording, a timer): it
    // keeps the two sides, and T3 takes the middle where the time was.
    RestMark {
        id: t3centre
        opacity: rest.detail
        // Not during a moment: its words run through the middle (they overlapped).
        // (Split island: T3 has its own pill beside the island instead.)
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

    // One clock, two places (IslandBar's flyer): the calendar opened from it
    // takes this clock up into its header, and closing brings it back here.
    readonly property Item clockItem: clock
    readonly property bool clockShown: (!rest.compact || rest.mini) && !rest.helloFocus && rest.chromeReveal > 0.01
    property bool clockHidden: false
    IslandClock {
        id: clock
        visible: rest.clockShown && !rest.clockHidden
        opacity: (1 - rest.hintFade) * rest.chromeReveal * (rest.activity === "" ? 1 : rest.detail)
        onVisibleChanged: if (visible) clockX.settle()
        now: rest.bar.now; size: Theme.tHeadline
        rounded: false
        weight: Theme.wMedium
        color: Theme.clockInk
        x: Math.round(clockX.value)
        // Rides the notch's own springs, so the two land together.
        Spring { id: clockX; tier: clockX.target >= clockX.value ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.3; target: rest.mini ? rest.miniPad : (rest.balanced ? rest.side : rest.leftW) + rest.gap; Component.onCompleted: settle() }
        anchors.verticalCenter: parent.verticalCenter
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        // The centre opens everything (the calendar is its time chip); a click
        // that beats the hover delay lands here, so it does the same as the glance.
        TapHandler { margin: Theme.s2; onTapped: { rest.bar.full = true; rest.bar.grown = true; } }
        Accessible.role: Accessible.Button
        Accessible.name: Dates.clock(rest.bar.now)
        Accessible.description: "Opens the island"
        Accessible.onPressAction: { rest.bar.full = true; rest.bar.grown = true; }
    }
    // Mini notch, an event soon: "19:35 · Standup · 25m".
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

    Row {
      id: rightGroup
      onXChanged: rest.placeMomentGhosts()
      opacity: rest.chromeReveal
      visible: !rest.helloFocus || rest.chromeReveal > 0.01
      anchors.verticalCenter: parent.verticalCenter
      x: rest.mini ? (soonLabel.visible ? soonLabel.x + soonLabel.width : clock.x + clock.width) + 12
         : rest.width - rightW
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
        visible: Activities.micInUse || Activities.camInUse || (Notifs.shareKnown && Notifs.dndMute) || (DictationLive.warm && !Activities.micInUse) || (rest.recDot && rest.activity !== "rec")
        spacing: 7
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
            visible: rest.recDot && rest.activity !== "rec"
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: 3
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
            width: 6; height: 6; radius: 3
            color: Theme.orange
            HoverHandler { id: micHover; margin: 6 }
            Tip { text: "Microphone in use" + (Activities.micUseSummary ? " · " + Activities.micUseSummary : Activities.micName ? " · " + Activities.micName : ""); shown: micHover.hovered; below: true }
        }
        // Privacy, together (Apple's colours): mic orange (above), camera
        // green, the screen shared or recorded purple. Each says who on hover.
        Rectangle {
            visible: DictationLive.warm && !Activities.micInUse
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: 3
            readonly property bool wordless: true
            color: "transparent"
            border.width: 1; border.color: Theme.textTertiary
            HoverHandler { id: warmHover; margin: 6 }
            Tip { text: "Dictation keeps the microphone ready for a few seconds after a take"; shown: warmHover.hovered; below: true }
        }
        Rectangle {
            visible: Activities.camInUse
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: 3
            color: Theme.green
            HoverHandler { id: camHover; margin: 6 }
            Tip { text: "Camera in use" + (Activities.camUsers.length ? " · " + Activities.camUsers.join(", ") : ""); shown: camHover.hovered; below: true }
        }
        Rectangle {
            // Hyprland tells the shell when a capture starts (kuwai.privacy →
            // Notifs.setDndMute): toasts are already held while it runs.
            visible: Notifs.shareKnown && Notifs.dndMute
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: 3
            color: Theme.purple
            HoverHandler { id: shareHover; margin: 6 }
            Tip { text: "Your screen is being shared or recorded · notifications are held"; shown: shareHover.hovered; below: true }
        }
    }
    readonly property bool statusAny: Settings.restStatus && (
        (rest.activitiesHere && (T3Code.total > 0 || Agents.t3FailedCount > 0) && !rest.stageTaken && !rest.splitHere && rest.shows("t3"))
        || (rest.activitiesHere && Notifs.missed.length > 0 && rest.shows("missed"))
        || (rest.activitiesHere && agents.list.length > 0 && !rest.stageTaken && !rest.splitHere)
        || (rest.activitiesHere && !rest.mini && trailSys.any && !rest.splitHere && !(rest.compact && rest.activity === "moment"))
        || (!!Display.hdrOn[rest.bar.screenName] && rest.shows("hdr"))
        || (rest.activitiesHere && Caffeine.on && !rest.splitHere && (rest.mini ? rest.shows("caffeine") : !rest.compact || Caffeine.news))
        || rest.miniHeld.length > 0
        || !rest.compact
    )
    Row {
        id: statusRow
        visible: rightGroup.statusAny
        opacity: rest.detail
        spacing: 7
        anchors.verticalCenter: parent.verticalCenter
        // T3 Code at work (services/T3Code): its wordmark in its state's
        // colour; orange when a thread needs you, red when one failed.
        // Rest on it: the T3 panel (threads, who's waiting). Click: T3 Code.
        RestMark {
            id: t3mark
            visible: rest.activitiesHere && (T3Code.total > 0 || Agents.t3FailedCount > 0) && !rest.stageTaken && !rest.splitHere && rest.shows("t3") && !t3word.visible
            anchors.verticalCenter: parent.verticalCenter
            wordmark: "T3"
            tone: T3Code.waiting > 0 ? Theme.orange : Agents.t3FailedCount > 0 && T3Code.running === 0 ? Theme.red : Theme.cyan
            previews: true
            onPreviewRequested: if (Island.panel === "") Island.preview("t3", rest.bar.screenName)
            onClicked: T3Code.openBest()
        }
        // Something you missed that wants you (Notifs.missed): a white dot,
        // red if urgent. Hover the island's bell for them.
        Rectangle {
            id: missedDot
            visible: Notifs.missed.length > 0 && rest.shows("missed")
            anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: 3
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
        // Agents at work (kittymux): their marks, stacked (AgentStack).
        AgentStack {
            id: agents
            visible: rest.activitiesHere && list.length > 0 && !rest.stageTaken && !rest.splitHere
            anchors.verticalCenter: parent.verticalCenter
            bar: rest.bar
        }
        // System news (updates, a warning): trailing here, leading in the
        // mini notch (leadSys) so the two sides balance.
        SysMarks { id: trailSys; bar: rest.bar; quiet: rest.stageTaken; updateOffStage: Updates.running && rest.activity !== "update"; visible: rest.activitiesHere && !rest.mini && any && !rest.splitHere && !(rest.compact && rest.activity === "moment"); anchors.verticalCenter: parent.verticalCenter }
        // This screen is in HDR right now (an HDR film or game switched it):
        // a small label, so you can see it engaged; gone when it switches back.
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
                text: w && w.hdr ? "HDR on the wire: " + w.eotf + (w.maxNits ? ", mastered at " + w.maxNits + " nits" : "") + "\nThe screen is receiving a real HDR picture"
                                 : "HDR is enabled for this display"
                shown: hdrHover.hovered; below: true
            }
        }
        Icon {
            id: caffeineIcon
            visible: rest.activitiesHere && Caffeine.on && !rest.splitHere && (rest.mini ? rest.shows("caffeine") : !rest.compact || Caffeine.news)
            anchors.verticalCenter: parent.verticalCenter
            name: "coffee"; size: Theme.sp(Theme.tSub)
            active: true
            color: Qt.alpha(Theme.yellow, 0.85)
            HoverHandler { id: cupHover; margin: Theme.s2 }
            Tip { text: "Caffeine on, " + Caffeine.endsText; shown: cupHover.hovered; below: true }
            Accessible.role: Accessible.StaticText
            Accessible.name: "Caffeine on, " + Caffeine.endsText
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
        TapHandler { enabled: parent.width > 0 && !rest.compact; margin: Math.max(Theme.s1, Math.ceil((Theme.s5 - Math.min(parent.width, parent.height)) / 2)); onTapped: if (!agents.hovered && !moreHit.containsMouse && !missedHover.hovered && !t3mark.hovered && !trailSys.hovered && !rest.agentMoment) Notifs.toggleCenter("controls", "pointer", rest.bar.screenName) }
        Accessible.role: Accessible.Button
        Accessible.name: "Status, open Control Center"
        Accessible.onPressAction: Notifs.toggleCenter("controls", "pointer", rest.bar.screenName)
    }

    // ── Trailing ─────────────────────────────────────────────────────────
    // The moment's state: a battery ring, or "On", or "20 %" with a battery.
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
                     && parent.m.kind !== "hello" && parent.m.kind !== "focus" && parent.m.kind !== "caffeine" && parent.m.kind !== "power" && parent.m.kind !== "battery"
            anchors.verticalCenter: parent.verticalCenter
            text: parent.m.value || ""
            size: Theme.tBody; weight: Theme.wSemibold; rounded: true
            color: parent.m.valueTone || parent.m.tone || Theme.textPrimary
            tabular: true
        }
        // A device's battery, or an agent's usage window: the ring fills
        // from empty each time it comes up (a reset: all the way, in green).
        StatRing {
            readonly property bool limit: String(parent.m.kind || "").indexOf("limit:") === 0
            visible: (parent.m.kind === "device" || limit) && parent.m.ring >= 0
            anchors.verticalCenter: parent.verticalCenter
            size: 20; stroke: 2.5
            value: rest.activity === "moment" && visible ? Math.max(0, parent.m.ring || 0) : 0
            color: parent.m.tone || Theme.green
            text: ""; label: ""
        }
        PowerMoment {
            visible: parent.m.kind === "power"
            anchors.verticalCenter: parent.verticalCenter
            m: parent.m
            onSettled: rest.placeMomentGhosts()
        }
        // Low battery: the battery the rest of the shell shows, in its tone.
        BatteryIcon {
            visible: parent.m.kind === "battery"
            anchors.verticalCenter: parent.verticalCenter
            bodyH: Theme.sp(Theme.batteryMomentH)
            pct: Battery.present ? Battery.pct : 0
            tone: parent.m.tone || Theme.caution
            glides: false
        }
    }
    Item {
        id: trailingBox
        visible: (rest.activity !== "" && rest.activity !== "moment" && rest.activity !== "rec" && !rest.joined)
                 || (rest.restMusic && !Media.playing && rest.activity === "")
        // Arrives with the activity's glyph (actReveal), a beat behind it.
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
                visible: rest.activity === "timer"
                anchors.verticalCenter: parent.verticalCenter
                text: rest.timerLeft
                size: Theme.tBody; weight: Theme.wSemibold; rounded: true
                color: Timers.next && Timers.next.pomo ? (Timers.next.pomo.phase === "work" ? Theme.red : Theme.green) : Theme.orange
                tabular: true
            }
            // A pomodoro's four rounds: done ones filled, the current one
            // breathing while you focus.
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
                        color: done ? Theme.red : now ? Theme.red : Theme.platter
                        SequentialAnimation on opacity {
                            running: rest.onScreen && pomoDot.now && !Theme.reduceMotion
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.35; duration: Theme.breatheMs * 2; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                            NumberAnimation { to: 1; duration: Theme.breatheMs * 2; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                        }
                    }
                }
            }
            // A warning on stage says its number ("95°", "3%"), not just its mark.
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
                text: Math.round(Updates.progress * 100) + "%"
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
            // Music: waveform while playing; a low, still silhouette when paused.
            Item {
                id: restMediaWave
                visible: rest.activity === "media" || (rest.restMusic && !Media.playing)
                anchors.verticalCenter: parent.verticalCenter
                width: Media.playing ? musicBars.implicitWidth : pauseMark.implicitWidth
                height: 16
                // Paused: the pause mark itself, crisp (the bars, low and faded in
                // the cover's colour, read as noise). Drawn, not a glyph: the
                // font's pause sits in a box twice its width, and that empty
                // half read as extra padding at the notch's right edge.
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
                MusicTap {}
                PwObjectTracker { objects: restPeak.enabled && PwState.defaultSink ? [PwState.defaultSink] : [] }
                // Live only on the screen you're on: every notch drew the bars 20 times a
                // second while music played; the others rest at their still shape (the
                // same notch, drawn once), and pick it up as you move there.
                PwNodePeakMonitor { id: restPeak; node: PwState.defaultSink; enabled: restMediaWave.visible && (rest.activity === "media" || rest.restMusic) && Media.playing && !Saver.showing && !Saver.locked && !Saver.screensOff && rest.visible && !Theme.reduceMotion && (!rest.bar || (rest.bar.screenName === Screens.focusedName && !rest.bar.screenFullscreen)) }
                readonly property real level: restPeak.enabled ? (restPeak.peaks && restPeak.peaks.length ? Math.max(...restPeak.peaks) : (restPeak.peak || 0)) : 0
                // The bars move 20 times a second, set straight (no Behavior).
                // Following every peak, each one restarting a 90 ms animation,
                // redrew the notch on every frame while music played (200 a
                // second on the Acer, 165 on the panel): ~10 % of a core at rest.
                // The bars' small randomness rides the same tick (every 3rd: ~7 a
                // second), so the notch redraws 20 times a second in all, not once
                // more per bar on five unsynchronised timers.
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
                            // sqrt, as on the lock screen: quiet parts move, loud ones don't pin every bar
                            readonly property real liveH: Math.round(Math.max(3, 3 + 12 * Math.min(1, Math.sqrt(restMediaWave.shown) * shape * jitter * 0.95)))
                            readonly property real pauseH: Math.max(4, 13 * shape * 0.48)
                            height: Media.playing ? liveH : pauseH
                            color: Media.artAt(index / 4)       // the cover's two colours, across the bars
                            opacity: Media.playing ? 1 : 0.55
                            // Settling to the pause silhouette still eases; live bars don't.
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

    // ── An agent's moment ("Claude · kuwai  Needs you  +2") ───────────────
    // Something to act on, so it answers like a notification: tap goes there
    // (that kitty pane, or the T3 thread); pull down lists every one waiting
    // (the center's Agents tab); swipe up marks it read and it goes. The
    // notch follows the pointer while it's down (damped: it's attached to the
    // edge) and springs back; the release decides on distance or speed
    // (components/Fling). IslandBar holds it under the pointer.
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
    Timer { id: wheelXReset; interval: 160; onTriggered: { restWheel.sum = 0; restWheel.sumX = 0; restWheel.axis = ""; restWheel.fired = false; } }
    MouseArea {
        id: restWheel
        anchors.fill: parent
        z: 40
        enabled: !rest.agentMoment
        acceptedButtons: Qt.NoButton
        hoverEnabled: false
        property real sum: 0
        property real sumX: 0
        property string axis: ""
        property bool fired: false
        onEnabledChanged: if (!enabled) { sum = 0; sumX = 0; axis = ""; fired = false; wheelXReset.stop(); }
        onWheel: wheel => {
            const devType = wheel.device ? wheel.device.type : 0;
            const touch = PanelSwipe.isTouchpadWheel(devType, wheel.pixelDelta.y, wheel.pixelDelta.x, wheel.phase, wheel.angleDelta.y, wheel.angleDelta.x);
            if (!touch) { wheel.accepted = false; return; }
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

    // A click on an activity acts on it: stop dictation, open the song.
    // (Music: its art and waveform open Now Playing; see musicTap.)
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
            if (button === Qt.RightButton && rest.activity === "shazam") { Activities.shazamStop(); return; }
            if (button === Qt.RightButton && rest.activity !== "timer" && rest.activity !== "meet" && rest.activity !== "vox") return;
            if (rest.activity === "auth") { Island.summonAuth(rest.bar.screenName); return; }
            if (rest.activity === "update") { Island.open("updates", rest.bar.screenName, "pointer", "island"); return; }
            if (rest.activity === "rec") { Clipboard.recordKey(); return; }
            if (rest.activity === "timer") { if (button === Qt.RightButton) { if (Timers.next) Timers.cancel(Timers.next.id); } else Island.open("timer", rest.bar.screenName, "pointer", "island"); return; }
            if (rest.activity === "meet") { if (button === Qt.RightButton) Meeting.togglePause(); else Meeting.openOn(rest.bar.screenName); return; }
            if (rest.activity === "vox") {
                if (button === Qt.RightButton) { if (DictationLive.phase === "do-ask") DictationLive.dismiss(); else if (Activities.voxActive || DictationLive.waking) DictationLive.cancel(); }
                else if (DictationLive.phase === "recovered") DictationLive.bringBack();
                else DictationLive.open(rest.bar.screenName);
            }
            else if (rest.activity === "shazam") Activities.shazamOpen(rest.bar.screenName);
        }
    }

    // Music's art and waveform. Rest on it: Now Playing opens, and folds
    // away when you leave the island. Click: it stays (pinned). Ctrl+click:
    // go to the player. Right-click: play / pause.
    component MusicTap: MouseArea {
        anchors.fill: parent
        anchors.margins: -4
        Accessible.role: Accessible.Button
        Accessible.name: "Now playing: " + (Media.active ? (Media.title(Media.active) || "Unknown") : "")
        Accessible.onPressAction: Island.open("media", rest.bar.screenName, "pointer", "island")
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onContainsMouseChanged: { rest.musicHovers += containsMouse ? 1 : -1; if (containsMouse) peek.restart(); else peek.stop(); }
        Component.onDestruction: if (containsMouse) rest.musicHovers = Math.max(0, rest.musicHovers - 1)
        Timer { id: peek; interval: Settings.hoverDelay; onTriggered: if (Island.panel === "") Island.preview("media", rest.bar.screenName) }
        onClicked: mouse => {
            peek.stop();
            if (mouse.button === Qt.RightButton) { if (Media.active) { if (Media.playing) Media.active.togglePlaying(); else Media.dismiss(); } }
            else if (mouse.modifiers & Qt.ControlModifier) { Island.close(); Media.goTo(); }
            else Island.open("media", rest.bar.screenName, "pointer", "island");
        }
    }
}
