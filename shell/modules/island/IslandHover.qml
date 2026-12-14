// The island expanded on hover, three columns (after the reference):
//
//   ▣ Kitty                      23:29  Thu, Oct 30                 All caught up 🔔
//   ▮ ▯ ▯ ▯ ▯             ┌ ▧  ROCK IT          ∙∙∙▂▄▆▄∙∙ ┐        [tray]  ▂▄▆ ▭
//                         └    Tokyo Machine              ┘
//
// Where you are (the app, your workspaces), when (a time chip that opens the
// calendar), what's playing (art, song, a waveform that moves with what you
// hear; the controls appear when you hover it), or, with nothing playing,
// how hard the machine works; then notifications and status. Every part is a
// door: the app opens the launcher, the time the calendar, the rings the
// System panel, the bell the notifications.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import "islandGestures.mjs" as IslandGestures

Item {
    id: hover
    readonly property bool agentsHere: Settings.limitAlerts && Limits.usable.length > 0
    required property var bar
    readonly property Item clockItem: hoverClock
    property bool clockHidden: false
    readonly property var player: bar.player
    readonly property bool media: bar.showMedia
    // Go to the window that's playing: the one whose title carries the track
    // (a browser tab: "ADDICTED - YouTube"), else the player app's window,
    // else ask the player to raise itself (MPRIS Raise).
    function goToPlayer(p) { Media.goTo(p); }
    // This screen's window (bar.screenWin), not the one focused on another screen.
    readonly property var focusWin: bar.screenWin
    readonly property var topInfo: focusWin && focusWin.lastIpcObject ? focusWin.lastIpcObject : ({})
    // Hyprland's class; else the Wayland app id (a window the shell hasn't asked Hyprland about yet).
    readonly property string winClass: topInfo.class || (focusWin && focusWin.wayland ? (focusWin.wayland.appId || "") : "")
    readonly property var app: winClass ? DesktopEntries.heuristicLookup(winClass) : null

    // Wide enough that the centre row (the machine's rings and your agents'),
    // centred, never runs under the workspaces on the left or the status rows
    // on the right: 720 normally, wider with many accounts, never past the
    // window (IslandBar takes this as the grown shape's width). Past that the
    // agents strip shows what fits and a "+N" (agents.room).
    readonly property real gap: 16
    readonly property real sideW: Math.max(28 + leftCol.width, 28 + caps.width, 28 + rightCol.width)
    readonly property real maxW: Math.max(720, bar.implicitWidth - 40)
    // With music the card is the centre: the right column (the updates chip,
    // the status icons) ran under it at a fixed 720.
    readonly property real needW: Math.ceil(2 * (sideW + gap) + (hover.media ? card.width : centreRow.width))
    // While open it may grow (an account arrives) but never shrinks back: a
    // chip or the quick shelf changing size under the pointer would otherwise
    // resize the island and slide everything centred in it. Each opening
    // starts over (the view is loaded fresh).
    property real heldW: 720
    onNeedWChanged: if (needW > heldW) heldW = needW
    implicitWidth: Math.min(maxW, Math.max(720, heldW))
    // Music playing: a second row under Now Playing for the machine and your
    // agents (they used to vanish, then to widen the island beside the card).
    readonly property real mediaRowH: hover.media ? Theme.sp(42) : 0
    implicitHeight: Theme.sp(148) + mediaRowH + (OllamaService.recentWork.length || OllamaService.bgWorking ? Theme.sp(38) : 0)

    Item {
        id: menuBackdrop
        anchors.fill: parent
        z: -2
        Accessible.role: Accessible.Grouping
        Accessible.name: "Island hover"
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: eventPoint => {
                const s = hoverStatus.mapFromItem(menuBackdrop, eventPoint.position.x, eventPoint.position.y);
                if (hoverStatus.visible && s.x >= 0 && s.x <= hoverStatus.width && s.y >= 0 && s.y <= hoverStatus.height) return;
                hover.bar.toggleNotchMenu();
            }
        }
    }

    // Recent background work from the assistant (done or failed while its panel
    // was closed): click one to open that chat.
    Row {
        visible: OllamaService.recentWork.length > 0 || OllamaService.bgWorking
        x: 18
        y: Theme.sp(148) + hover.mediaRowH
        height: Theme.sp(30)
        spacing: Theme.s2
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: "Assistant"
            size: Theme.tFootnote
            weight: Theme.wSemibold
            color: Theme.textTertiary
        }
        // What it's doing right now, in the shimmer the panel uses for thinking.
        Rectangle {
            visible: OllamaService.bgWorking
            height: Theme.sp(26)
            width: nowRow.implicitWidth + 18
            radius: height / 2
            color: Qt.rgba(1, 1, 1, nowArea.containsMouse ? 0.12 : 0.07)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            Row {
                id: nowRow
                anchors.centerIn: parent
                spacing: 6
                Shimmer {
                    anchors.verticalCenter: parent.verticalCenter
                    text: OllamaService.pendingRequest ? "Needs you" : (OllamaService.bgLabel || "Thinking")
                    size: Theme.tSub
                    color: OllamaService.pendingRequest ? Theme.orange : Theme.textSecondary
                    active: !OllamaService.pendingRequest
                }
                Label {
                    visible: OllamaService.bgSecs >= 2
                    anchors.verticalCenter: parent.verticalCenter
                    text: OllamaService.bgSecs + "s"
                    size: Theme.tSub
                    color: Theme.textTertiary
                    tabular: true
                }
            }
            MouseArea { id: nowArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: OllamaService.openSession(OllamaService.draftSessionId) }
            Accessible.role: Accessible.Button
            Accessible.name: "Assistant: " + (OllamaService.pendingRequest ? "needs you" : (OllamaService.bgLabel || "thinking"))
            Accessible.onPressAction: OllamaService.openSession(OllamaService.draftSessionId)
        }
        Repeater {
            model: OllamaService.recentWork.slice(0, OllamaService.bgWorking ? 1 : 2)   // two fit on the row
            Rectangle {
                id: workChip
                required property var modelData
                height: Theme.sp(26)
                width: workRow.implicitWidth + 16
                radius: height / 2
                color: Qt.rgba(1, 1, 1, workArea.containsMouse ? 0.12 : 0.07)
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                Row {
                    id: workRow
                    anchors.centerIn: parent
                    spacing: 6
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: workChip.modelData.status === "done" ? "check-circle" : "warning-circle"
                        style: "fill"
                        size: 12
                        color: workChip.modelData.status === "done" ? Theme.green : Theme.red
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: workChip.modelData.title
                        size: Theme.tSub
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, Theme.sp(200))
                    }
                }
                MouseArea { id: workArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: OllamaService.openSession(workChip.modelData.sessionId) }
                Accessible.role: Accessible.Button
                Accessible.name: workChip.modelData.title + (workChip.modelData.status === "done" ? ", done" : ", failed")
                Accessible.onPressAction: OllamaService.openSession(workChip.modelData.sessionId)
            }
        }
    }

    Component.onCompleted: { SystemStats.watch(); heldW = Math.max(720, needW); }
    Component.onDestruction: SystemStats.unwatch()

    // ── Left: where ──────────────────────────────────────────────────────
    Column {
        id: leftCol
        x: 28; y: 24
        spacing: Theme.s4
        Row {
            spacing: Theme.s2
            // Quieter on a screen that isn't focused, like its pills.
            opacity: hover.bar.focusedHere ? 1 : 0.55
            Item {
                id: appIcon
                width: Theme.glyphM; height: Theme.glyphM
                anchors.verticalCenter: parent.verticalCenter
                readonly property string path: hover.app && hover.app.icon ? NotifAdapters.iconSource(hover.app.icon) : ""
                IconImage { anchors.fill: parent; visible: appIcon.path !== ""; source: appIcon.path; asynchronous: true }
                Icon { visible: appIcon.path === ""; anchors.centerIn: parent; name: "app-window"; size: Theme.tBody; color: Theme.textSecondary }
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Theme.sp(170))
                elide: Text.ElideRight
                text: hover.app ? hover.app.name : hover.winClass ? hover.winClass.charAt(0).toUpperCase() + hover.winClass.slice(1) : "Desktop"
                size: Theme.tCallout; weight: Theme.wMedium
            }
            HoverHandler { id: appHover; margin: Math.max(0, Math.ceil((Theme.hitMin - parent.height) / 2)); cursorShape: Qt.PointingHandCursor }
            TapHandler { margin: Math.max(0, Math.ceil((Theme.hitMin - parent.height) / 2)); onTapped: Island.open("launcher", hover.bar.screenName, "pointer", "island") }
            Accessible.role: Accessible.Button
            Accessible.name: (hover.app ? hover.app.name : hover.winClass ? hover.winClass.charAt(0).toUpperCase() + hover.winClass.slice(1) : "Desktop") + ", open the launcher"
            Accessible.description: hover.focusWin ? (hover.focusWin.title || "") : ""
            Accessible.onPressAction: Island.open("launcher", hover.bar.screenName, "pointer", "island")
        }
        Capsules { id: caps; bar: hover.bar; scale: 1.1 }
    }
    Item {
        x: 28; y: 24; width: Theme.sp(200); height: Theme.glyphM
        Tip { anchors.horizontalCenter: undefined; x: 0; text: hover.focusWin ? (hover.focusWin.title || "") : ""; shown: appHover.hovered; below: true }
    }

    // ── Centre: when, and what's playing ─────────────────────────────────
    Rectangle {
        id: timeChip
        anchors.horizontalCenter: parent.horizontalCenter
        y: 12
        height: Math.max(Theme.sp(38), timeRow.implicitHeight + 10); radius: Theme.r2
        width: timeRow.implicitWidth + 22
        color: chipHover.hovered ? Theme.ghostHover : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        Row {
            id: timeRow
            anchors.centerIn: parent
            spacing: 10
            IslandClock {
                id: hoverClock
                opacity: hover.clockHidden ? 0 : 1   // not visible: the Row would close up under the flying clock
                now: hover.bar.now; size: Theme.tClock
                rounded: false; weight: Theme.wMedium
                color: Theme.clockInk
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: Dates.shortDate(hover.bar.now)
                size: Theme.tHeadline; weight: Theme.wMedium
                color: Theme.textTertiary
            }
            // Weather beside the date (services/Weather): glyph and degrees,
            // conditions in the tooltip. Not on the resting island.
            Label {
                visible: Settings.restWeather && Weather.ok
                anchors.verticalCenter: parent.verticalCenter
                text: "·"; size: Theme.tHeadline; color: Theme.textTertiary
            }
            Row {
                visible: Settings.restWeather && Weather.ok
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    nerd: Weather.glyph; size: Theme.glyphS
                    color: Theme.textSecondary
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Weather.temp + "°"
                    size: Theme.tHeadline; weight: Theme.wMedium; rounded: true
                    color: Theme.textSecondary
                }
                HoverHandler { id: wxHover }
                // Where it is for, when kuwai found the place itself (and how to choose one).
                Tip { text: Weather.desc + " · feels " + Weather.feels + "° · " + Weather.humidity + "% humidity · " + Weather.wind + " km/h"
                            + (Weather.automatic ? "\n" + (Weather.place ? "Near " + Weather.place : "Near you") + ", from your connection · set a town in Settings → Island" : "")
                      shown: wxHover.hovered; below: true }
            }
        }
        HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: { hover.bar.clockFrom(hoverClock); Island.open("calendar", hover.bar.screenName, "pointer", "island"); } }
        Accessible.role: Accessible.Button
        Accessible.name: Dates.clock(hover.bar.now) + ", " + Dates.longDate(hover.bar.now) + ", open the calendar"
        Accessible.description: Settings.restWeather && Weather.ok ? Weather.temp + "°, " + Weather.desc : ""
        Accessible.onPressAction: { hover.bar.clockFrom(hoverClock); Island.open("calendar", hover.bar.screenName, "pointer", "island"); }
    }

    // Now playing
    Rectangle {
        id: card
        visible: hover.media
        anchors.horizontalCenter: parent.horizontalCenter
        y: timeChip.y + timeChip.height + Theme.s3
        width: Theme.sp(380); height: Theme.sp(66); radius: Theme.r3
        color: Qt.rgba(1, 1, 1, cardHover.hovered ? 0.07 : 0.045)
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        HoverHandler { id: cardHover }

        ClippingRectangle {
            id: art
            x: 9; anchors.verticalCenter: parent.verticalCenter
            width: Theme.sp(48); height: Theme.sp(48); radius: Theme.r1
            color: Theme.wash(2)
            ArtImage { anchors.fill: parent; source: hover.player ? Media.cover : ""; px: 96; player: hover.player; frame: MediaFrame }
            ImageEdge { radius: Theme.r1 }
        }
        // The art and the title open Now Playing (MediaPanel); right-click for
        // the sound panel (outputs, per-app volume).
        MouseArea {
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: trail.left }
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                // Click: Now Playing (scrub, shuffle, repeat, output). Right-click: the Sound tab.
                if (mouse.button === Qt.RightButton) Notifs.toggleCenter("sound", "pointer", hover.bar.screenName);
                else Island.open("media", hover.bar.screenName, "pointer", "island");
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Now playing: " + (hover.player ? (Media.title(hover.player) || "Unknown") : "") + (Media.byline(hover.player) ? ", " + Media.byline(hover.player) : "")
            Accessible.onPressAction: Island.open("media", hover.bar.screenName, "pointer", "island")
        }
        Column {
            anchors { left: art.right; leftMargin: 12; right: trail.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 2
            Label { width: parent.width; elide: Text.ElideRight; text: hover.player ? (Media.title(hover.player) || "Unknown") : ""; size: Theme.tCallout; weight: Theme.wSemibold }
            Label { width: parent.width; elide: Text.ElideRight; text: Media.byline(hover.player); size: Theme.tSub; color: Theme.textTertiary }
        }

        // The waveform at rest; the controls once the pointer is on the card.
        Item {
            id: trail
            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
            width: Theme.sp(112); height: Theme.sp(30)

            PwObjectTracker { objects: peak.enabled && PwState.defaultSink ? [PwState.defaultSink] : [] }
            PwNodePeakMonitor {
                id: peak
                node: PwState.defaultSink
                enabled: trail.visible && !cardHover.hovered && !!hover.player && hover.player.isPlaying && !Theme.reduceMotion && !Saver.showing && !Saver.locked && !Saver.screensOff
            }
            readonly property real level: peak.enabled ? (peak.peaks && peak.peaks.length ? Math.max(...peak.peaks) : (peak.peak || 0)) : 0
            // One 20 Hz tick sets the bars straight, as the notch does
            // (IslandRest): a 90 ms Behavior restarted by every peak, plus a
            // timer per bar, redrew this card on every frame while it played.
            property real shown: 0
            property var jitter: Array(13).fill(1)
            property int tick: 0
            Timer {
                running: peak.enabled; interval: 50; repeat: true
                onTriggered: {
                    trail.tick++;
                    if (!Theme.reduceMotion && trail.tick % 3 === 0)
                        trail.jitter = trail.jitter.map(() => 0.65 + Math.random() * 0.55);
                    trail.shown = trail.level;
                }
            }
            Row {
                anchors.centerIn: parent
                spacing: 4
                opacity: cardHover.hovered ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Repeater {
                    model: 13
                    Rectangle {
                        required property int index
                        readonly property real shape: 0.35 + 0.65 * Math.sin(Math.PI * (index + 0.5) / 13)
                        readonly property real jitter: trail.jitter[index]
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3; radius: 1.5
                        readonly property bool live: peak.enabled
                        readonly property real liveH: Math.max(3, 24 * Math.min(1, trail.shown * shape * jitter * 1.7))
                        readonly property real pauseH: Math.max(4, 22 * shape * 0.42)
                        height: live ? liveH : pauseH
                        color: Media.artColor
                        opacity: live ? 0.9 : 0.5
                        // Settling to the pause silhouette still eases; live bars don't.
                        Behavior on height { enabled: !live; NumberAnimation { duration: Theme.waveSettleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                    }
                }
            }
            Row {
                anchors.centerIn: parent
                spacing: 4
                opacity: cardHover.hovered ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Repeater {
                    model: [
                        { g: "skip-back", on: () => hover.player.previous(), ok: hover.player && hover.player.canGoPrevious },
                        { g: hover.player && hover.player.isPlaying ? "pause" : "play", on: () => hover.player.togglePlaying(), ok: hover.player && hover.player.canTogglePlaying, big: true },
                        { g: "skip-forward", on: () => hover.player.next(), ok: hover.player && hover.player.canGoNext }
                    ]
                    Rectangle {
                        id: tb
                        required property var modelData
                        width: Theme.sp(32); height: Theme.sp(30); radius: height / 2
                        opacity: modelData.ok ? 1 : 0.35
                        color: tbArea.containsMouse ? Theme.pillHover : "transparent"
                        scale: tbArea.pressed ? Theme.pressScaleSmall : 1
                        Behavior on scale { NumberAnimation { duration: tbArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        Icon { anchors.centerIn: parent; nerd: tb.modelData.g; style: "fill"; size: tb.modelData.big ? Theme.sp(Theme.tTitle3) : Theme.sp(Theme.tCallout); color: Theme.textPrimary }
                        MouseArea { id: tbArea; anchors.fill: parent; enabled: tb.modelData.ok; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tb.modelData.on() }
                        Accessible.role: Accessible.Button
                        Accessible.name: tb.modelData.big ? (hover.player && hover.player.isPlaying ? "Pause" : "Play") : tb.modelData.g === "skip-back" ? "Previous track" : "Next track"
                        Accessible.onPressAction: if (tb.modelData.ok) tb.modelData.on()
                    }
                }
            }
        }
        // Where in the song
        Rectangle {
            id: mediaBar
            anchors { left: art.right; leftMargin: 12; right: parent.right; rightMargin: 14; bottom: parent.bottom; bottomMargin: 7 }
            height: 2; radius: 1
            color: Theme.wash(2)
            property bool watching: false
            function syncWatch() {
                const want = hover.media && card.visible;
                if (want === watching) return;
                watching = want;
                if (want) Media.watch(); else Media.unwatch();
            }
            Rectangle {
                width: parent.width * Media.fraction
                height: parent.height; radius: 1
                color: Qt.alpha(Media.artColor, 0.85)
            }
            Connections {
                target: hover
                function onMediaChanged() { mediaBar.syncWatch(); }
            }
            Component.onCompleted: syncWatch()
            Component.onDestruction: if (watching) { watching = false; Media.unwatch(); }
        }
        Rectangle {
            visible: cardHover.hovered && !!hover.player && !hover.player.isPlaying
            anchors { top: parent.top; right: parent.right; margins: Theme.s1 }
            width: Theme.sp(20); height: Theme.sp(20); radius: width / 2
            color: hideMediaArea.containsMouse ? Theme.pillHover : Theme.wash(2)
            activeFocusOnTab: visible
            Keys.onSpacePressed: Media.dismiss()
            Keys.onReturnPressed: Media.dismiss()
            Keys.onEnterPressed: Media.dismiss()
            FocusRing {}
            Icon { anchors.centerIn: parent; nerd: "x"; size: Theme.sp(Theme.tCaption); color: Theme.textSecondary }
            MouseArea {
                id: hideMediaArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Media.dismiss()
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Hide paused media"
            Accessible.onPressAction: Media.dismiss()
        }
    }

    // ── Music playing: the machine and your agents, a row under the card ──
    // Small rings without names (the line under them names the one under the
    // pointer). Only what's worth a look (2026-11-16: twelve identical rings,
    // four of them a calm machine, read as noise): the machine's rings show
    // while one runs high (CPU/GPU > 70 %, memory > 85 %, ≥ 80°; they go again
    // a little lower, so they don't flicker at the line); then one ring per
    // agent, its tightest account (outer: session, inner: weekly, its logo
    // inside). Click: System, or that agent in Usage.
    property string hotText: ""
    Row {
        id: mediaRow
        visible: hover.media
        anchors.horizontalCenter: parent.horizontalCenter
        y: card.y + card.height + 10
        height: 28
        spacing: 8
        readonly property int ring: 28
        // Room across the island (the side columns end above this row).
        readonly property int room: Math.max(1, Math.floor((hover.width - 56 - 4 * (ring + 8) - 17 + 8) / (ring + 8)))
        // One per provider: the account with the least session left.
        readonly property var tight: {
            const by = {}, order = [];
            for (const e of Limits.usable) {
                const left = e.session ? e.session.left : e.weekly ? e.weekly.left : 1;
                if (!by[e.pid]) { order.push(e.pid); by[e.pid] = e; }
                else {
                    const b = by[e.pid], bl = b.session ? b.session.left : b.weekly ? b.weekly.left : 1;
                    if (left < bl) by[e.pid] = e;
                }
            }
            return order.map(k => by[k]);
        }
        property int machineLit: 0
        Repeater {
            model: [
                { k: "CPU", g: "cpu", on: 0.70, off: 0.55, v: () => SystemStats.cpu, line: () => "CPU " + Math.round(SystemStats.cpu * 100) + "% · " + SystemStats.cores.length + " threads" },
                { k: "Memory", g: "memory", on: 0.85, off: 0.78, v: () => SystemStats.mem, line: () => "Memory " + Math.round(SystemStats.mem * 100) + "% · " + SystemStats.bytes(SystemStats.memUsed) + " of " + SystemStats.bytes(SystemStats.memTotal) },
                { k: "GPU", g: "circuitry", on: 0.70, off: 0.55, v: () => SystemStats.gpuState === "suspended" || !SystemStats.gpuRead ? 0 : SystemStats.gpu, line: () => SystemStats.gpuState === "suspended" ? "NVIDIA asleep · Intel drives the screens" : !SystemStats.gpuRead ? "GPU: no reading" : "GPU " + Math.round(SystemStats.gpu * 100) + "% · " + SystemStats.gpuTemp + "°" },
                { k: "Temp", g: "thermometer", on: 0.90, off: 0.85, v: () => Math.min(1, SystemStats.cpuTemp / (SystemStats.cpuTempCrit || 100)), line: () => "CPU " + SystemStats.cpuTemp + "° · GPU " + SystemStats.gpuTemp + "°", temp: true }
            ]
            delegate: StatRing {
                required property var modelData
                // Shown while high, with a lower line to go again (no flicker).
                property bool lit: false
                readonly property real reading: modelData.v()
                onReadingChanged: lit = lit ? reading > modelData.off : reading > modelData.on
                onLitChanged: mediaRow.machineLit += lit ? 1 : -1
                Component.onDestruction: if (lit) mediaRow.machineLit -= 1
                visible: lit
                size: mediaRow.ring; stroke: 2.5
                value: reading
                text: ""; label: ""
                color: !modelData.temp ? Theme.accent : SystemStats.tempTone(SystemStats.cpuTemp) === "hot" ? Theme.red : SystemStats.tempTone(SystemStats.cpuTemp) === "warm" ? Theme.orange : Theme.green
                // What it measures, inside the ring (chip, memory, card, thermometer):
                // four bare rings beside the agents' logos read as four more agents.
                Icon {
                    anchors.centerIn: parent
                    name: parent.modelData.g
                    size: Theme.sp(12)
                    color: Theme.textSecondary
                }
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: hover.hotText = hovered ? parent.modelData.line() : (hover.hotText === parent.modelData.line() ? "" : hover.hotText)
                }
                TapHandler { onTapped: Island.open("system", hover.bar.screenName, "pointer", "island") }
                Accessible.role: Accessible.Button
                Accessible.name: modelData.line()
                Accessible.description: "Opens System"
                Accessible.onPressAction: Island.open("system", hover.bar.screenName, "pointer", "island")
            }
        }
        Rectangle {
            visible: hover.agentsHere && mediaRow.machineLit > 0
            anchors.verticalCenter: parent.verticalCenter
            width: 1; height: 20
            color: Theme.cardEdge
        }
        Flickable {
            id: mediaFlick
            visible: hover.agentsHere && mediaRow.tight.length > 0
            width: Math.min(mediaRow.tight.length, mediaRow.room) * (mediaRow.ring + mediaRow.spacing) - mediaRow.spacing
                   - (mediaRow.tight.length > mediaRow.room && mediaRow.room > 1 ? (mediaRow.ring + mediaRow.spacing) / 2 : 0)
            height: mediaRow.ring
            clip: true
            contentWidth: mediaRings.width
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentWidth > width + 1
            WheelHandler {
                enabled: mediaFlick.interactive
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    const d = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y;
                    mediaFlick.contentX = Math.max(0, Math.min(mediaFlick.contentWidth - mediaFlick.width, mediaFlick.contentX - d / 120 * (mediaRow.ring + mediaRow.spacing)));
                    event.accepted = true;
                }
            }
            Row {
                id: mediaRings
                spacing: mediaRow.spacing
                Repeater {
                    model: ScriptModel { values: hover.agentsHere ? mediaRow.tight : []; objectProp: "id" }
                    delegate: Item {
                        id: mag
                        required property var modelData
                        readonly property var e: modelData
                        width: mediaRow.ring; height: mediaRow.ring
                        function ink(w) { return !w ? Theme.track : w.out ? Theme.red : w.near ? Theme.orange : Theme.accent; }
                        StatRing {
                            size: mediaRow.ring; stroke: 2.5
                            value: mag.e.session ? Math.max(0, mag.e.session.left) : 0
                            color: mag.ink(mag.e.session)
                            text: ""; label: ""
                        }
                        StatRing {
                            visible: !!mag.e.weekly
                            x: 5; y: 5
                            size: mediaRow.ring - 10; stroke: 2
                            value: mag.e.weekly ? Math.max(0, mag.e.weekly.left) : 0
                            color: mag.ink(mag.e.weekly)
                            text: ""; label: ""
                            opacity: 0.85
                        }
                        Image {
                            anchors.centerIn: parent
                            width: 10; height: 10
                            source: mag.e.brand
                            sourceSize: Qt.size(20, 20)
                            asynchronous: true
                        }
                        HoverHandler {
                            cursorShape: Qt.PointingHandCursor
                            onHoveredChanged: agents.hot = hovered ? mag.e : (agents.hot === mag.e ? null : agents.hot)
                        }
                        TapHandler { onTapped: { Limits.usageTab = mag.e.pid; Island.open("usage", hover.bar.screenName, "pointer", "island"); } }
                        Accessible.role: Accessible.Button
                        Accessible.name: (mag.e.n > 1 ? mag.e.name : mag.e.label) + (mag.e.session ? ", " + agents.line(mag.e.session) : "")
                        Accessible.description: mag.e.weekly ? agents.line(mag.e.weekly) : ""
                        Accessible.onPressAction: { Limits.usageTab = mag.e.pid; Island.open("usage", hover.bar.screenName, "pointer", "island"); }
                    }
                }
            }
        }
        ScrollFade { flickable: mediaFlick; horizontal: true }
    }

    // Nothing playing: how hard the machine works.
    Row {
        id: centreRow
        visible: !hover.media
        anchors.horizontalCenter: parent.horizontalCenter
        // With agents beside the machine: tighter. No offset: the island's
        // width (needW) keeps both sides clear.
        y: timeChip.y + timeChip.height + Theme.s3
        spacing: hover.agentsHere ? 14 : 22
        // The machine. With your agents beside it there's room for two rings:
        // CPU and Memory, and resting on them a moment turns the page to GPU
        // and Temp (a crossfade with a small lift; leaving turns it back).
        // Without agents all four sit in one row.
        Item {
            id: machine
            readonly property bool paged: hover.agentsHere
            property int page: 0
            width: paged ? Math.max(pageA.width, pageB.width) : pageA.width + 22 + pageB.width
            height: pageA.height
            HoverHandler { id: machineHover }
            Timer { interval: 700; running: machine.paged && machineHover.hovered && machine.page === 0; onTriggered: machine.page = 1 }
            Timer { interval: Theme.hoverLeaveMs; running: machine.page === 1 && !machineHover.hovered; onTriggered: machine.page = 0 }
            Spring { id: pageASpring; tier: Theme.springModerate; epsilon: 0.25; target: !machine.paged || machine.page === 0 || Theme.reduceMotion ? 0 : -4; Component.onCompleted: settle() }
            Spring { id: pageBSpring; tier: Theme.springModerate; epsilon: 0.25; target: !machine.paged || machine.page === 1 || Theme.reduceMotion ? 0 : 4; Component.onCompleted: settle() }
            Row {
                id: pageA
                spacing: hover.agentsHere ? 14 : 22
                opacity: !machine.paged || machine.page === 0 ? 1 : 0
                y: pageASpring.value
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                StatRing {
                    value: SystemStats.cpu; label: "CPU"; size: Theme.statRingSize
                    HoverHandler { id: h1 }
                    Tip { text: SystemStats.cores.length + " threads · load " + (SystemStats.load.split(" ")[0] || "–"); shown: h1.hovered }
                }
                StatRing {
                    value: SystemStats.mem; label: "Memory"; size: Theme.statRingSize
                    HoverHandler { id: h2 }
                    Tip { text: SystemStats.bytes(SystemStats.memUsed) + " of " + SystemStats.bytes(SystemStats.memTotal) + (SystemStats.swapUsed > 1073741824 ? " · swap " + SystemStats.bytes(SystemStats.swapUsed) : ""); shown: h2.hovered }
                }
            }
            Row {
                id: pageB
                x: machine.paged ? 0 : pageA.width + 22
                spacing: hover.agentsHere ? 14 : 22
                opacity: !machine.paged || machine.page === 1 ? 1 : 0
                y: pageBSpring.value
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                StatRing {
                    value: SystemStats.gpuRead ? SystemStats.gpu : 0; label: "GPU"; size: Theme.statRingSize
                    text: SystemStats.gpuState === "suspended" ? "off" : !SystemStats.gpuRead ? "–" : Math.round(SystemStats.gpu * 100) + "%"
                    HoverHandler { id: h3 }
                    Tip { text: SystemStats.gpuState === "suspended" ? "NVIDIA asleep · Intel drives the screens" : !SystemStats.gpuRead ? "NVIDIA: no reading · Intel " + SystemStats.igpuMHz + " MHz" : "NVIDIA " + SystemStats.gpuTemp + "° · " + Math.round(SystemStats.gpuPower) + " W · Intel " + SystemStats.igpuMHz + " MHz"; shown: h3.hovered }
                }
                StatRing {
                    value: Math.min(1, SystemStats.cpuTemp / (SystemStats.cpuTempCrit || 100)); label: "Temp"; size: Theme.statRingSize
                    text: SystemStats.cpuTemp ? SystemStats.cpuTemp + "°" : "–"
                    color: SystemStats.tempTone(SystemStats.cpuTemp) === "hot" ? Theme.red : SystemStats.tempTone(SystemStats.cpuTemp) === "warm" ? Theme.orange : Theme.green
                    HoverHandler { id: h4 }
                    Tip { text: "CPU " + SystemStats.cpuTemp + "° · GPU " + SystemStats.gpuTemp + "°" + (SystemStats.fans.length ? " · fans " + SystemStats.fans.join(" / ") + " rpm" : ""); shown: h4.hovered }
                }
            }
            // Its own click (System); the agents' rings have theirs (Usage), so a
            // click on Claude no longer falls through to System.
            TapHandler { onTapped: Island.open("system", hover.bar.screenName, "pointer", "island") }
            Accessible.role: Accessible.Button
            Accessible.name: "CPU " + Math.round(SystemStats.cpu * 100) + "%, memory " + Math.round(SystemStats.mem * 100) + "%, GPU " + (SystemStats.gpuState === "suspended" ? "off" : Math.round(SystemStats.gpu * 100) + "%") + (SystemStats.cpuTemp ? ", " + SystemStats.cpuTemp + "°" : "")
            Accessible.description: "Opens System"
            Accessible.onPressAction: Island.open("system", hover.bar.screenName, "pointer", "island")
        }
        // Your agents beside the machine: what each has LEFT (its worst
        // window), in its own colour, its logo inside; red when out. Claude
        // first, then the tightest. The notch at rest stays quiet about usage;
        // this is where you look (click: the Usage panel).
        Rectangle {
            visible: hover.agentsHere
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -8
            width: 1; height: 28
            color: Theme.cardEdge
        }
        // Every account you can use now (outer ring: the session window,
        // inner: the weekly one); spent ones are left out (Limits.usable), the
        // Usage panel lists every one. Click: that agent's tab in Usage.
        Item {
            id: agents
            visible: hover.agentsHere
            // One per agent (its tightest account), like the row under the music
            // card: nine rings named "Claude-2", "Grok-2"… read as nine agents.
            readonly property var all: mediaRow.tight
            // Each column the same width (a ring and its name under it): the name
            // used to widen its ring's StatRing, centring the outer ring on
            // "Antigravity 1" while the inner ring and logo stayed put.
            readonly property int col: Theme.statRingSize + 26
            // Columns that fit at the island's widest (14 + divider + 14 before
            // the strip). More accounts than that: the strip scrolls (rule 6).
            readonly property int room: Math.max(1, Math.floor((hover.maxW - 2 * (hover.sideW + hover.gap) - machine.width - 29 + 6) / (col + 6)))
            readonly property int cols: Math.min(all.length, room)
            readonly property real peek: all.length > room && room > 1 ? (col + 6) / 2 : 0
            width: Math.max(col, cols * col + Math.max(0, cols - 1) * 6 - peek)
            height: Theme.statRingSize + Theme.sp(18)
            // The account under the pointer. Its windows stay in the island:
            // a popup below the ring drew on the window underneath, with no pill.
            property var hot: null
            function line(w) {
                if (!w) return "";
                return w.label + ": " + (w.out ? "out · back in " : Math.round(w.left * 100) + "% left · resets in ") + Limits.resetsIn(w.window);
            }
            Flickable {
                id: agentsFlick
                anchors.fill: parent
                clip: true
                contentWidth: agentsRow.width
                contentHeight: height
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentWidth > width + 1
                WheelHandler {
                    enabled: agentsFlick.interactive
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: event => {
                        const d = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y;
                        agentsFlick.contentX = Math.max(0, Math.min(agentsFlick.contentWidth - agentsFlick.width, agentsFlick.contentX - d / 120 * (agents.col + 6)));
                        event.accepted = true;
                    }
                }
                Row {
                    id: agentsRow
                    spacing: 6
                    Repeater {
                        model: ScriptModel { values: agents.all; objectProp: "id" }
                        delegate: Item {
                            id: ag
                            required property var modelData
                            readonly property var e: modelData
                            width: agents.col
                            height: agents.height
                            readonly property real rx: (width - Theme.statRingSize) / 2
                            function ink(w) { return !w ? Theme.track : w.out ? Theme.red : w.near ? Theme.orange : Theme.accent; }
                            // Outer: the session window.
                            StatRing {
                                x: ag.rx
                                size: Theme.statRingSize; stroke: 3
                                value: ag.e.session ? Math.max(0, ag.e.session.left) : 0
                                color: ag.ink(ag.e.session)
                                text: ""; label: ""
                            }
                            // Inner: the weekly window.
                            StatRing {
                                visible: !!ag.e.weekly
                                x: ag.rx + 6; y: 6
                                size: Theme.statRingSize - 12; stroke: 2.5
                                value: ag.e.weekly ? Math.max(0, ag.e.weekly.left) : 0
                                color: ag.ink(ag.e.weekly)
                                text: ""; label: ""
                                opacity: 0.85
                            }
                            // The name, under its ring, the same type as CPU/Memory's.
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: Theme.statRingSize + 4         // StatRing's own spacing: on CPU/Memory's baseline
                                width: Math.min(implicitWidth, ag.width)
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: ag.e.n > 1 ? ag.e.name : ag.e.label      // a provider ring says the provider
                                size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textSecondary
                            }
                            Image {
                                x: ag.rx + (Theme.statRingSize - width) / 2; y: (Theme.statRingSize - height) / 2
                                width: 12; height: 12
                                source: ag.e.brand
                                sourceSize: Qt.size(24, 24)
                                asynchronous: true
                            }
                            HoverHandler {
                                onHoveredChanged: agents.hot = hovered ? ag.e : (agents.hot === ag.e ? null : agents.hot)
                            }
                            TapHandler { onTapped: { Limits.usageTab = ag.e.pid; Island.open("usage", hover.bar.screenName, "pointer", "island"); } }
                            Accessible.role: Accessible.Button
                            Accessible.name: (ag.e.n > 1 ? ag.e.name : ag.e.label) + (ag.e.session ? ", " + agents.line(ag.e.session) : "")
                            Accessible.description: ag.e.weekly ? agents.line(ag.e.weekly) : ""
                            Accessible.onPressAction: { Limits.usageTab = ag.e.pid; Island.open("usage", hover.bar.screenName, "pointer", "island"); }
                        }
                    }
                }
            }
            ScrollFade { flickable: agentsFlick; horizontal: true }
        }
    }
    // The account under the pointer. Inside the island: a popup under the
    // ring sat on the window below, and the line had no pill.
    Label {
        visible: text !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        y: hover.media ? mediaRow.y + mediaRow.height + 3 : centreRow.y + centreRow.height + 6
        width: Math.min(implicitWidth, Theme.sp(460))
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: {
            const e = agents.hot;
            if (!e) return hover.media ? hover.hotText : "";
            // Under the music card a ring is a provider: say when it stands for
            // several accounts (it shows the tightest one).
            const many = e.n > 1 ? " (tightest of " + e.n + ")" : "";
            return e.label + many + " · " + [agents.line(e.session), agents.line(e.weekly)].filter(x => x).join(" · ");
        }
        size: Theme.tFootnote
        weight: Theme.wMedium
        color: Theme.textSecondary
    }

    // ── Right: news and status ───────────────────────────────────────────
    Column {
        id: rightCol
        anchors { right: parent.right; rightMargin: 28 }
        y: 22
        spacing: 16
        // Top right: the quick switches, then the bell.
        Row {
            anchors.right: parent.right
            spacing: 16
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                // Quick switches: one shown (pinned; Caffeine first), the rest a
            // hold away in a shelf (QuickShelf). Adding one is one entry here.
            PwObjectTracker { objects: [PwState.defaultSink, PwState.defaultSource].filter(n => n) }
            QuickShelf {
                anchors.verticalCenter: parent.verticalCenter
                readonly property var src: PwState.defaultSource
                readonly property var sink: PwState.defaultSink
                readonly property bool micMuted: !!src && !!src.audio && src.audio.muted
                readonly property bool spkMuted: !!sink && !!sink.audio && sink.audio.muted
                readonly property int vol: sink && sink.audio ? Math.round(sink.audio.volume * 100) : 0
                items: [
                    { id: "caffeine", icon: "coffee", on: Caffeine.on, tone: Theme.yellow, alert: Caffeine.on,
                      tip: Caffeine.on ? Caffeine.purpose + ", " + Caffeine.endsText : Caffeine.needsPower ? "Caffeine: plug in first" : Caffeine.working ? Caffeine.why + " (no sleep; screens still lock)" : "Caffeine: prevent sleep", toggle: () => Caffeine.toggle() },
                    { id: "mic", icon: "microphone", iconOff: "microphone-slash", on: !micMuted, alert: micMuted,
                      tone: Activities.micInUse ? Theme.orange : Theme.textPrimary, offTone: Theme.red,
                      tip: (micMuted ? "Microphone muted" : "Microphone on")
                          + (Activities.micName ? " · " + Activities.micName : "")
                          + (Activities.voxListening ? "" : (!micMuted && Activities.micInUse && Activities.micUseSummary ? " · in use by " + Activities.micUseSummary : "")),
                      toggle: () => { if (src && src.audio) src.audio.muted = !src.audio.muted; } },
                    { id: "speaker", icon: vol >= 60 ? "speaker-high" : vol >= 25 ? "speaker-low" : "speaker-none", iconOff: "speaker-x", on: !spkMuted, alert: spkMuted,
                      tone: Theme.textPrimary, offTone: Theme.red,
                      tip: (spkMuted ? "Muted" : "Volume " + vol + "%") + " · scroll to change",
                      toggle: () => { if (sink && sink.audio) sink.audio.muted = !sink.audio.muted; },
                      wheel: steps => { if (sink && sink.audio) { sink.audio.muted = false; sink.audio.volume = Math.max(0, Math.min(1.5, Math.round((sink.audio.volume + steps * 0.05) * 20) / 20)); } } },
                    { id: "dnd", icon: "moon-stars", on: Notifs.dnd, alert: Notifs.dnd, tone: Theme.textPrimary,
                      tip: Notifs.dnd ? "Do Not Disturb is on: notifications held" : "Do Not Disturb", toggle: () => { Notifs.toggleUserDnd(); } },
                    { id: "night", icon: "sun-horizon", on: Display.nightOn, alert: false, tone: Theme.accent,
                      tip: Display.nightHeld ? "Night Shift paused while Accurate" : Display.nightOn ? "Night Shift on" : "Night Shift", toggle: () => Display.toggleNight() },
                    // Display preset: scroll through them here; click opens Controls.
                    { id: "display", icon: "monitor", on: Display.preset !== "everyday", alert: false, tone: Theme.cyan,
                      tip: "Display: " + Display.presetInfo(Display.preset).label
                          + (Display.auto !== "" && Display.choice === "everyday" ? " (automatic)" : "") + " · scroll to change",
                      toggle: () => Notifs.toggleCenter("controls", "pointer", hover.bar.screenName),
                      wheel: steps => Display.cyclePreset(steps > 0 ? 1 : -1) },
                    // The AI assistant: lit while it works, a dot when it needs you; click opens it.
                    { id: "assistant", icon: "sparkle", on: OllamaService.streaming, alert: !!OllamaService.pendingRequest, tone: Theme.accent,
                      tip: OllamaService.pendingRequest ? "Assistant: needs you" : OllamaService.streaming ? "Assistant: " + (OllamaService.bgLabel || "working") : "Assistant · Super+Ctrl+Shift+A",
                      toggle: () => Assistant.show() }
                ]
            }
            Label {
                visible: Caffeine.on && Caffeine.until !== 0
                anchors.verticalCenter: parent.verticalCenter
                text: Caffeine.until === -1 ? "while charging" : "until " + Dates.time(new Date(Caffeine.until))
                size: Theme.tFootnote; weight: Theme.wMedium; tabular: true
                color: Theme.textSecondary
            }
            }
        // The machine (the System section), with Usage one step along its
        // strip. A dot when an agent is out of its limit; then it opens Usage,
        // where that is.
        QuickIcon {
            anchors.verticalCenter: parent.verticalCenter
            icon: "gauge"
            on: Island.panel === "system" || Island.panel === "usage"
            tone: Theme.accent
            badge: Limits.agentsOut.length > 0
            badgeTone: Theme.red
            tip: Limits.agentsOut.length ? "Usage: " + Limits.agentsOut.length + " agent" + (Limits.agentsOut.length === 1 ? "" : "s") + " out"
                : "System: CPU, memory, GPU, modes"
            onClicked: Island.open(Limits.agentsOut.length ? "usage" : "system", hover.bar.screenName, "pointer", "island")
        }
        Item {
            id: bellRow
            anchors.verticalCenter: parent.verticalCenter
            width: bell.implicitWidth
            height: bell.implicitHeight
            BellIcon {
                id: bell
                count: Notifs.inbox
                muted: Notifs.muted
                dnd: Notifs.dnd
                missed: Notifs.missed.length > 0
                urgent: Notifs.missed.some(i => i.severity === "critical")
                badgeTone: Notifs.bellBadgeTone
                tip: Notifs.bellTip
                onTapped: Notifs.toggleCenter("notifications", "pointer", hover.bar.screenName)
                // Right-click / hold: Do Not Disturb on or off.
                onQuickPressed: Notifs.toggleUserDnd()
            }
            HoverHandler { id: bellHover; cursorShape: Qt.PointingHandCursor }
        }
        }
        Row {
            anchors.right: parent.right
            spacing: 14
            Rectangle {
                id: hiddenChip
                visible: hover.bar.splitHasHidden
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.sp(24); radius: height / 2
                width: hiddenChipRow.implicitWidth + Theme.s3 + 2
                scale: hiddenChipArea.pressed ? Theme.pressScaleSmall : 1
                Behavior on scale { NumberAnimation { duration: hiddenChipArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                readonly property bool hot: hiddenChipArea.containsMouse
                color: hot ? Theme.wash(4) : Theme.wash(2)
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                Row {
                    id: hiddenChipRow
                    anchors.centerIn: parent
                    spacing: Theme.s1
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "eye"; size: Theme.sp(Theme.tSub)
                        color: hiddenChip.hot ? Theme.textPrimary : Theme.textSecondary
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: hover.media ? String(hover.bar.splitHiddenCount) : (hover.bar.splitHiddenCount + " hidden")
                        size: Theme.tSub; weight: Theme.wMedium; tabular: true
                        color: hiddenChip.hot ? Theme.textPrimary : Theme.textSecondary
                    }
                }
                MouseArea {
                    id: hiddenChipArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: hover.bar.restoreSplit()
                }
                FocusRing { cornerRadius: hiddenChip.radius }
                activeFocusOnTab: visible
                Keys.onReturnPressed: hover.bar.restoreSplit()
                Keys.onEnterPressed: hover.bar.restoreSplit()
                Keys.onSpacePressed: hover.bar.restoreSplit()
                Accessible.role: Accessible.Button
                Accessible.name: hover.bar.splitHiddenCount + (hover.bar.splitHiddenCount === 1 ? " hidden capsule, show" : " hidden capsules, show")
                Accessible.onPressAction: hover.bar.restoreSplit()
                Tip {
                    text: "Show " + (hover.bar.splitHiddenCount === 1 ? "hidden capsule" : hover.bar.splitHiddenCount + " hidden capsules") + " · or pull the tab beside the notch"
                    shown: hiddenChipArea.containsMouse
                    below: true
                }
            }
            // Updates, only when there are some (or one is running): a quiet
            // accent chip with the count, the run's ring and % while it
            // installs. Click: Software Update.
            Rectangle {
                id: updChip
                visible: Updates.running || Updates.total > 0
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.sp(24); radius: height / 2
                width: updRow.implicitWidth + Theme.s4
                Behavior on width { NumberAnimation { duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                clip: true
                scale: updArea.pressed ? Theme.pressScaleSmall : 1
                Behavior on scale { NumberAnimation { duration: updArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                readonly property bool hot: updArea.containsMouse
                color: Qt.alpha(Theme.accent, Updates.running ? 0.12 : hot ? 0.28 : 0.16)
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                // Installing: the pill is the progress bar, a fill sweeping
                // across behind the words.
                Rectangle {
                    visible: Updates.running
                    height: parent.height
                    radius: parent.radius
                    width: Math.max(parent.height, parent.width * Math.max(0.04, Math.min(1, Updates.progress)))
                    color: Qt.alpha(Theme.accent, 0.30)
                    Behavior on width { NumberAnimation { duration: Theme.artMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                }
                Row {
                    id: updRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        visible: !Updates.running
                        anchors.verticalCenter: parent.verticalCenter
                        name: "arrow-circle-up"; size: Theme.sp(Theme.tBody)
                        color: Theme.accent
                        active: updChip.hot
                    }
                    Label {
                        visible: Updates.running
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Installing"
                        size: Theme.tSub; weight: Theme.wMedium
                        color: Theme.accent
                    }
                    RollingNumber {
                        anchors.verticalCenter: parent.verticalCenter
                        value: Updates.running ? Math.round(Updates.progress * 100) : Updates.total
                        suffix: Updates.running ? "%" : ""
                        size: Theme.tSub; weight: Theme.wSemibold
                        color: Theme.accent
                    }
                    // "4 updates", always: hover only tints it and the tip says
                    // what a click does. Revealing "· Install" widened the
                    // chip, which resized the island and slid everything in it.
                    // With music the chip is just the arrow and the count: the
                    // word made the right column run under the card.
                    Label {
                        visible: !Updates.running && !hover.media
                        anchors.verticalCenter: parent.verticalCenter
                        text: Updates.total === 1 ? "update" : "updates"
                        size: Theme.tSub; weight: Theme.wMedium
                        color: Theme.accent
                    }
                }
                MouseArea {
                    id: updArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton) { updMenu.confirmAll = false; updMenu.open = !updMenu.open; }
                        else Island.open("updates", hover.bar.screenName, "pointer", "island");
                    }
                }
                Accessible.role: Accessible.Button
                Accessible.name: Updates.running ? "Installing updates, " + Math.round(Updates.progress * 100) + "%" : Updates.total + (Updates.total === 1 ? " update" : " updates")
                Accessible.onPressAction: Island.open("updates", hover.bar.screenName, "pointer", "island")
                // Right-click: the quick routes (same menu as the tray's).
                TrayMenu {
                    id: updMenu
                    property bool confirmAll: false
                    anchorItem: updChip
                    anchorHovered: updArea.containsMouse
                    window: hover.bar
                    items: Updates.running ? [
                        { text: "Show progress", glyph: "arrow-clockwise", triggered: () => Island.open("updates", hover.bar.screenName, "pointer", "island") }
                    ] : [
                        { text: "Review and update", glyph: "arrow-clockwise", triggered: () => Island.open("updates", hover.bar.screenName, "pointer", "island") },
                        { text: updMenu.confirmAll ? (Updates.aurLive.length && !Updates.aurReadOnly ? "Click again: AUR without review" : "Click again: update everything") : "Update everything now", glyph: "lightbulb", danger: updMenu.confirmAll, keepOpen: !updMenu.confirmAll,
                          enabled: Updates.runnableCount > 0, triggered: () => { if (!updMenu.confirmAll) { updMenu.confirmAll = true; return; } Updates.runAll(); } },
                        { text: "Update in a terminal", glyph: "terminal", triggered: () => Updates.terminal() },
                        { isSeparator: true },
                        { text: "Check again", glyph: "arrows-clockwise", triggered: () => Updates.check() }
                    ]
                }
                Tip {
                    text: Updates.running ? "Updating · " + Updates.phaseLabel
                        : Updates.repoLive.length + " Arch · " + Updates.aurLive.length + " AUR" + (Updates.waitingReview ? " · " + Updates.waitingReview + " to review" : "") + " · click to install"
                    shown: updArea.containsMouse
                    below: true
                }
            }
            TrayRow { window: hover.bar; anchors.verticalCenter: parent.verticalCenter }
            IslandStatus { id: hoverStatus; anchors.verticalCenter: parent.verticalCenter; bar: hover.bar; showBluetooth: true }
        }
    }
    Item {
        id: foldSwipe
        anchors.fill: parent
        z: -1
        Fling { id: foldFling }
        DragHandler {
            target: null
            dragThreshold: 4
            grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen
            property string axis: ""
            property bool canceled: false
            onCanceled: canceled = true
            onActiveChanged: {
                if (active) {
                    canceled = false;
                    axis = "";
                    foldFling.reset();
                    foldFling.add(0, 0);
                    const dx0 = centroid.scenePosition.x - centroid.scenePressPosition.x;
                    const dy0 = centroid.scenePosition.y - centroid.scenePressPosition.y;
                    if (dx0 !== 0 || dy0 !== 0) {
                        foldFling.add(dx0, dy0);
                        axis = IslandGestures.lockAxis(dx0, dy0, axis, 4);
                        if (axis === "y") hover.bar.glancePull(dy0);
                    }
                    return;
                }
                if (canceled) { hover.bar.glancePull(0); hover.bar.glanceDragging = false; return; }
                const dx = centroid.scenePosition.x - centroid.scenePressPosition.x;
                const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
                const usedAxis = axis || IslandGestures.lockAxis(dx, dy, "", 4);
                if (usedAxis === "x") hover.bar.sideSwipe(dx, foldFling.vx() * 1000);
                else hover.bar.glanceRelease(dy, foldFling.vy());
            }
            onCentroidChanged: {
                if (!active) return;
                const dx = centroid.scenePosition.x - centroid.scenePressPosition.x;
                const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
                foldFling.add(dx, dy);
                axis = IslandGestures.lockAxis(dx, dy, axis, 4);
                if (axis === "y") hover.bar.glancePull(dy);
            }
        }
    }
    Item {
        id: foldGrabber
        z: 50
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height
        width: 180; height: Theme.s5
        Fling { id: grabFling }
        DragHandler {
            id: grabDrag
            target: null
            xAxis.enabled: false
            dragThreshold: 4
            grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen
            property bool canceled: false
            onCanceled: canceled = true
            onActiveChanged: {
                if (active) {
                    canceled = false;
                    grabFling.reset();
                    grabFling.add(0, 0);
                    const dy0 = centroid.scenePosition.y - centroid.scenePressPosition.y;
                    if (dy0 !== 0) {
                        grabFling.add(0, dy0);
                        hover.bar.glancePull(dy0);
                    }
                    return;
                }
                if (canceled) { hover.bar.glancePull(0); hover.bar.glanceDragging = false; return; }
                const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
                hover.bar.glanceRelease(dy, grabFling.vy());
            }
            onCentroidChanged: {
                if (!active) return;
                const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
                grabFling.add(0, dy);
                hover.bar.glancePull(dy);
            }
        }
        Accessible.role: Accessible.Button
        Accessible.name: "Close hover view"
        Accessible.onPressAction: { hover.bar.full = false; hover.bar.hovered = false; hover.bar.syncHover(); }
        HoverHandler { id: grabHover; cursorShape: grabDrag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - height - Theme.s1
            width: 32; height: 3; radius: height / 2
            color: grabDrag.active || grabHover.hovered ? Theme.edge(4) : Theme.edge(1)
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        }
        Tip { shown: grabHover.hovered && !grabDrag.active; below: true; text: "Drag up to close" }
    }
}
