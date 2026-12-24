import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import "islandGestures.mjs" as IslandGestures

FocusScope {
    id: hover
    focus: hover.bar.peekKeysHere
    readonly property bool agentsHere: Settings.limitAlerts && mediaRow.tight.length > 0
    required property var bar
    readonly property string openVia: hover.bar.peekKeysHere ? "key" : "pointer"
    readonly property Item clockItem: hoverClock
    property bool clockHidden: false
    readonly property var player: bar.player
    readonly property bool media: bar.showMedia
    function goToPlayer(p) { Media.goTo(p); }
    readonly property var focusWin: bar.screenWin
    readonly property var topInfo: focusWin && focusWin.lastIpcObject ? focusWin.lastIpcObject : ({})
    readonly property string winClass: topInfo.class || (focusWin && focusWin.wayland ? (focusWin.wayland.appId || "") : "")
    readonly property var app: winClass ? DesktopEntries.heuristicLookup(winClass) : null

    function hoverLayout(spec) {
        const maxW = Math.max(320, Number(spec.maxW) || 720);
        const sidePad = maxW < 680 ? Theme.s4 : 28;
        const gap = maxW < 680 ? Theme.s3 : Theme.s4;
        const clockCoreW = Math.max(0, Number(spec.clockCoreW) || 0);
        const weatherW = Math.max(0, Number(spec.weatherW) || 0);
        const minSideForWeather = Math.max(0, Number(spec.minSideForWeather) || 0);
        const showWeather = !!spec.wantWeather && (maxW - (clockCoreW + weatherW) - 2 * sidePad - 2 * gap) >= 2 * minSideForWeather;
        const timeW = Math.min(maxW - 2 * sidePad, clockCoreW + (showWeather ? weatherW : 0));
        const topSideRoom = Math.max(0, Math.floor((maxW - timeW) / 2 - sidePad - gap));
        const topStacked = topSideRoom < Math.max(0, Number(spec.minTopSide) || 0);
        const sideCap = topStacked ? Math.max(Theme.sp(110), Math.floor((maxW - 2 * sidePad - gap) / 2)) : topSideRoom;
        const tightRight = !!spec.media || sideCap < Math.max(0, Number(spec.tightRightAt) || 0);
        return {
            maxW: maxW,
            sidePad: sidePad,
            gap: gap,
            showWeather: showWeather,
            timeW: timeW,
            topSideRoom: topSideRoom,
            topStacked: topStacked,
            sideCap: sideCap,
            tightRight: tightRight
        };
    }


    PanelKeys { id: hoverKeys; scope: hover }
    function focusFirst() {
        const stops = hoverKeys.path.stops();
        if (stops.length) hoverKeys.path.focusOn(stops[0], true);
        else hover.forceActiveFocus(Qt.TabFocusReason);
    }
    Keys.onEscapePressed: e => {
        if (quickShelf.open) {
            quickShelf.open = false;
            quickShelf.forceActiveFocus(Qt.TabFocusReason);
            e.accepted = true;
            return;
        }
        hover.bar.closePeekKeys();
        e.accepted = true;
    }
    Keys.onPressed: e => {
        const target = hover.Window.window?.activeFocusItem;
        if (target?.activateFromKey && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space)) {
            if (!e.isAutoRepeat) target.activateFromKey();
            e.accepted = true;
            return;
        }
        if (hoverKeys.handle(e, hover.Window.window)) { e.accepted = true; return; }
        e.accepted = false;
    }

    readonly property real maxW: Math.max(320, (bar.maxWinW !== undefined ? bar.maxWinW : bar.implicitWidth) - 40)
    readonly property var layout: hoverLayout({
        maxW: maxW,
        clockCoreW: hoverClock.implicitWidth + timeRow.spacing + dateLabel.implicitWidth + 22,
        weatherW: wxDot.implicitWidth + wxRow.implicitWidth + 2 * timeRow.spacing,
        wantWeather: Settings.restWeather && Weather.ok,
        minSideForWeather: Theme.sp(140),
        minTopSide: Theme.sp(140),
        tightRightAt: Theme.sp(220),
        media: hover.media
    })
    readonly property real sidePad: layout.sidePad
    readonly property real gap: layout.gap
    readonly property real leftW: Math.min(layout.sideCap, Math.max(leftCol.width, caps.width))
    readonly property real rightW: Math.min(layout.sideCap, rightCol.width)
    readonly property real sideW: sidePad + Math.max(leftW, rightW)
    readonly property real lowerLeft: workspaceRow.width
    readonly property real lowerRight: statusLine.width
    readonly property real centerSideRoom: Math.max(0, maxW - 2 * (sideW + gap))
    readonly property real rowRoom: Math.max(0, maxW - 2 * (sidePad + gap) - lowerLeft - lowerRight)
    function rowPosition(w, body, left, right, pad, stacked) {
        const middle = (w - body) / 2;
        if (stacked) return Math.round(middle);
        return Math.round(Math.max(pad + left, Math.min(middle, w - pad - right - body)));
    }
    readonly property real minBodyW: hover.media
        ? Math.min(Theme.sp(380), Theme.sp(300))
        : centreRow.machineWidth + (hover.agentsHere ? 2 * centreRow.spacing + 1 + centreRow.minAgentWidth : 0)
    readonly property bool stackedBody: layout.topStacked || (media ? centerSideRoom : rowRoom) < minBodyW
    readonly property real agentAvailW: stackedBody ? Math.max(0, maxW - 2 * sidePad) : rowRoom
    readonly property real cardW: Math.min(Theme.sp(380), Math.max(Math.min(Theme.sp(240), maxW - 2 * sidePad), stackedBody ? maxW - 2 * sidePad : centerSideRoom))
    readonly property real needW: stackedBody
        ? Math.ceil(Math.max(layout.timeW + 2 * sidePad, 2 * sidePad + leftW + gap + rightW, 2 * sidePad + (hover.media ? cardW : centreRow.width)))
        : Math.ceil(Math.max(2 * (sideW + gap) + layout.timeW, hover.media ? 2 * (sideW + gap) + cardW : 2 * (sidePad + gap) + lowerLeft + lowerRight + centreRow.width))
    property real heldW: 720
    onNeedWChanged: if (needW > heldW) heldW = needW
    onMaxWChanged: if (heldW > maxW) heldW = maxW
    implicitWidth: Math.min(maxW, Math.max(Math.min(720, maxW), heldW))
    readonly property real bodyY: stackedBody
        ? Math.max(timeChip.y + timeChip.height, leftCol.y + leftCol.height, rightCol.y + rightCol.height) + Theme.s3
        : timeChip.y + timeChip.height + Theme.s3
    readonly property real mediaRowH: hover.media ? Theme.sp(42) : 0
    readonly property real detailY: hover.media ? mediaRow.y + mediaRow.height + 3 : centreRow.y + centreRow.height + 6
    readonly property real baseH: Math.max(Theme.sp(148) + mediaRowH, detailY + Theme.sp(18) + Theme.s1, rightCol.y + rightCol.height + Theme.s4)
    implicitHeight: baseH + (OllamaService.recentWork.length || OllamaService.bgWorking ? Theme.sp(38) : 0)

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

    Row {
        visible: OllamaService.recentWork.length > 0 || OllamaService.bgWorking
        x: hover.sidePad
        y: hover.baseH
        height: Theme.sp(30)
        spacing: Theme.s2
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: "Assistant"
            size: Theme.tFootnote
            weight: Theme.wSemibold
            color: Theme.textTertiary
        }
        Rectangle {
            id: nowChip
            visible: OllamaService.bgWorking
            height: Theme.sp(26)
            width: nowRow.implicitWidth + 18
            radius: height / 2
            color: Theme.ink(nowArea.containsMouse ? 0.12 : 0.07)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            activeFocusOnTab: visible
            FocusRing { cornerRadius: nowChip.radius }
            function activateFromKey() { OllamaService.openSession(OllamaService.draftSessionId) }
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
            model: OllamaService.recentWork.slice(0, OllamaService.bgWorking ? 1 : 2)
            Rectangle {
                id: workChip
                required property var modelData
                height: Theme.sp(26)
                width: workRow.implicitWidth + 16
                radius: height / 2
                color: Theme.ink(workArea.containsMouse ? 0.12 : 0.07)
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                activeFocusOnTab: visible
                FocusRing { cornerRadius: workChip.radius }
                function activateFromKey() { OllamaService.openSession(workChip.modelData.sessionId) }
                Row {
                    id: workRow
                    anchors.centerIn: parent
                    spacing: 6
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: workChip.modelData.status === "done" ? "check-circle" : "warning-circle"
                        style: "fill"
                        size: Theme.sp(Theme.tFootnote)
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

    Component.onCompleted: { SystemStats.watch(); heldW = Math.min(maxW, Math.max(Math.min(720, maxW), needW)); }
    Component.onDestruction: SystemStats.unwatch()

    Column {
        id: leftCol
        x: hover.sidePad; y: hover.layout.topStacked ? timeChip.y + timeChip.height + Theme.s2 : 24
        spacing: Theme.s4
        Row {
            id: appBtn
            spacing: Theme.s2
            opacity: hover.bar.focusedHere ? 1 : 0.55
            activeFocusOnTab: visible
            FocusRing { cornerRadius: Theme.r1 }
            function activateFromKey() { Island.open("launcher", hover.bar.screenName, hover.openVia, "island") }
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
                width: Math.min(implicitWidth, Math.max(0, Math.min(Theme.sp(170), hover.layout.sideCap - appIcon.width - Theme.s2)))
                elide: Text.ElideRight
                text: hover.app ? hover.app.name : hover.winClass ? hover.winClass.charAt(0).toUpperCase() + hover.winClass.slice(1) : "Desktop"
                size: Theme.tCallout; weight: Theme.wMedium
            }
            HoverHandler { id: appHover; margin: Math.max(0, Math.ceil((Theme.hitMin - parent.height) / 2)); cursorShape: Qt.PointingHandCursor }
            TapHandler { margin: Math.max(0, Math.ceil((Theme.hitMin - parent.height) / 2)); onTapped: Island.open("launcher", hover.bar.screenName, hover.openVia, "island") }
            Accessible.role: Accessible.Button
            Accessible.name: (hover.app ? hover.app.name : hover.winClass ? hover.winClass.charAt(0).toUpperCase() + hover.winClass.slice(1) : "Desktop") + ", open the launcher"
            Accessible.description: hover.focusWin ? (hover.focusWin.title || "") : ""
            Accessible.onPressAction: Island.open("launcher", hover.bar.screenName, hover.openVia, "island")
        }
        Row {
            id: workspaceRow
            height: Math.max(Theme.sp(Theme.statRingSize), implicitHeight)
            spacing: Theme.s3
            Capsules { id: caps; bar: hover.bar; scale: 1.1; anchors.verticalCenter: parent.verticalCenter }
            HiddenCapsules {
                id: hiddenChip
                bar: hover.bar
                compact: hover.layout.tightRight || caps.width + Theme.sp(104) > hover.layout.sideCap
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
    Item {
        x: leftCol.x; y: leftCol.y; width: Math.min(Theme.sp(200), hover.layout.sideCap); height: Theme.glyphM
        Tip { anchors.horizontalCenter: undefined; x: 0; text: hover.focusWin ? (hover.focusWin.title || "") : ""; shown: appHover.hovered; below: true }
    }

    Rectangle {
        id: timeChip
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.s3
        height: Math.max(Theme.sp(38), timeRow.implicitHeight + 10); radius: Theme.r2
        width: Math.min(timeRow.implicitWidth + 22, hover.maxW - 2 * hover.sidePad)
        color: chipHover.hovered ? Theme.ghostHover : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        activeFocusOnTab: visible
        FocusRing { cornerRadius: timeChip.radius }
        function activateFromKey() { hover.bar.clockFrom(hoverClock); Island.open("calendar", hover.bar.screenName, hover.openVia, "island"); }
        Row {
            id: timeRow
            anchors.centerIn: parent
            spacing: 10
            IslandClock {
                id: hoverClock
                opacity: hover.clockHidden ? 0 : 1
                now: hover.bar.now; size: Theme.tClock
                rounded: false; weight: Theme.wMedium
                color: Theme.clockInk
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                id: dateLabel
                anchors.verticalCenter: parent.verticalCenter
                text: Dates.shortDate(hover.bar.now)
                size: Theme.tHeadline; weight: Theme.wMedium
                color: Theme.textTertiary
            }
            Label {
                id: wxDot
                visible: hover.layout.showWeather
                anchors.verticalCenter: parent.verticalCenter
                text: "·"; size: Theme.tHeadline; color: Theme.textTertiary
            }
            Row {
                id: wxRow
                visible: hover.layout.showWeather
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    nerd: Weather.glyph; size: Theme.glyphS
                    color: Weather.stale ? Theme.textTertiary : Theme.textSecondary
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Weather.temp + "°"
                    size: Theme.tHeadline; weight: Theme.wMedium; rounded: true
                    color: Weather.stale ? Theme.textTertiary : Theme.textSecondary
                }
                HoverHandler { id: wxHover }
                Tip { text: (Weather.aged ? Weather.aged + "\n" : "") + Weather.desc + " · feels " + Weather.feels + "° · " + Weather.humidity + "% humidity · " + Weather.wind + " km/h"
                            + (Weather.automatic ? "\n" + (Weather.place ? "Near " + Weather.place : "Near you") + ", from your connection · set a town in Settings → Island" : "")
                      shown: wxHover.hovered; below: true }
            }
        }
        HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: { hover.bar.clockFrom(hoverClock); Island.open("calendar", hover.bar.screenName, hover.openVia, "island"); } }
        Accessible.role: Accessible.Button
        Accessible.name: Dates.clock(hover.bar.now) + ", " + Dates.longDate(hover.bar.now) + ", open the calendar"
        Accessible.description: hover.layout.showWeather ? Weather.temp + "°, " + Weather.desc + (Weather.aged ? ", " + Weather.aged : "") : ""
        Accessible.onPressAction: { hover.bar.clockFrom(hoverClock); Island.open("calendar", hover.bar.screenName, hover.openVia, "island"); }
    }

    Rectangle {
        id: card
        visible: hover.media
        anchors.horizontalCenter: parent.horizontalCenter
        y: hover.bodyY
        width: hover.cardW; height: Theme.sp(66); radius: Theme.r3
        color: Theme.ink(cardHover.hovered ? 0.07 : 0.045)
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
        Item {
            id: mediaOpen
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: trail.left }
            activeFocusOnTab: card.visible
            FocusRing { cornerRadius: Theme.r3 }
            function activateFromKey() { Island.open("media", hover.bar.screenName, hover.openVia, "island") }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) Notifs.toggleCenter("sound", "pointer", hover.bar.screenName);
                    else Island.open("media", hover.bar.screenName, hover.openVia, "island");
                }
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Now playing: " + (hover.player ? (Media.title(hover.player) || "Unknown") : "") + (Media.byline(hover.player) ? ", " + Media.byline(hover.player) : "")
            Accessible.onPressAction: Island.open("media", hover.bar.screenName, hover.openVia, "island")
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
                opacity: cardHover.hovered || hover.bar.peekKeysHere ? 0 : 1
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
                opacity: cardHover.hovered || hover.bar.peekKeysHere ? 1 : 0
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
                        activeFocusOnTab: card.visible && modelData.ok
                        FocusRing { cornerRadius: tb.radius }
                        function activateFromKey() { if (tb.modelData.ok) tb.modelData.on() }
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
            function activateFromKey() { Media.dismiss() }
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
    HoverMediaRow {
        id: mediaRow
        host: hover
        agents: centreRow.agents
        visible: hover.media
        anchors.horizontalCenter: parent.horizontalCenter
        y: card.y + card.height + 10
    }

    HoverMachine {
        id: centreRow
        host: hover
        tight: mediaRow.tight
        visible: !hover.media
        x: hover.rowPosition(hover.width, width, hover.lowerLeft, hover.lowerRight, hover.sidePad + hover.gap, hover.stackedBody)
        y: hover.bodyY
    }
    Label {
        id: detailLabel
        visible: text !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        y: hover.detailY
        width: Math.min(implicitWidth, Math.max(Theme.sp(200), hover.width - 2 * hover.sidePad))
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: {
            const e = centreRow.agents.hot;
            if (!e) {
                if (centreRow.agents.overflowHot && centreRow.agents.overflowText !== "") return centreRow.agents.overflowText;
                return hover.media ? hover.hotText : "";
            }
            const many = e.n > 1 ? " (tightest of " + e.n + ")" : "";
            return e.label + many + " · " + [centreRow.agents.line(e.session), centreRow.agents.line(e.weekly)].filter(x => x).join(" · ");
        }
        size: Theme.tFootnote
        weight: Theme.wMedium
        color: Theme.textSecondary
    }

    Column {
        id: rightCol
        anchors { right: parent.right; rightMargin: hover.sidePad }
        y: hover.layout.topStacked ? timeChip.y + timeChip.height + Theme.s2 : 22
        spacing: 16
        Row {
            anchors.right: parent.right
            spacing: 16
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
            PwObjectTracker { objects: [PwState.defaultSink, PwState.defaultSource].filter(n => n) }
            Item {
                width: 26; height: 26
                anchors.verticalCenter: parent.verticalCenter
                QuickShelf {
                    id: quickShelf
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    readonly property var src: PwState.defaultSource
                    readonly property var sink: PwState.defaultSink
                    readonly property bool micMuted: !!src && !!src.audio && src.audio.muted
                    readonly property bool spkMuted: !!sink && !!sink.audio && sink.audio.muted
                    readonly property int vol: sink && sink.audio ? Math.round(sink.audio.volume * 100) : 0
                    items: [
                        { id: "caffeine", icon: Caffeine.icon, on: Caffeine.on, tone: Theme.yellow, alert: Caffeine.on,
                          tip: Caffeine.holdsUnlocked ? Caffeine.markText : Caffeine.on ? Caffeine.purpose + ", " + Caffeine.endsText : Caffeine.needsPower ? "Caffeine: plug in first" : Caffeine.working ? Caffeine.why + " (no sleep; screens still lock)" : "Caffeine: prevent sleep", toggle: () => Caffeine.toggle() },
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
                          tip: Display.nightHeld ? "Night Shift paused while " + Display.presetInfo(Display.preset).label : Display.nightOn ? "Night Shift on" : "Night Shift", toggle: () => Display.toggleNight() },
                        { id: "display", icon: "monitor", on: Display.preset !== "everyday", alert: false, tone: Theme.cyan,
                          tip: "Display: " + Display.presetInfo(Display.preset).label
                              + (Display.auto !== "" && Display.choice === "everyday" ? " (automatic)" : "") + " · scroll to change",
                          toggle: () => Notifs.toggleCenter("controls", hover.openVia, hover.bar.screenName),
                          wheel: steps => Display.cyclePreset(steps > 0 ? 1 : -1) },
                        { id: "assistant", icon: "sparkle", on: OllamaService.streaming, alert: !!OllamaService.pendingRequest, tone: Theme.accent,
                          tip: OllamaService.pendingRequest ? "Assistant: needs you" : OllamaService.streaming ? "Assistant: " + (OllamaService.bgLabel || "working") : "Assistant · " + KeyBinds.chordFor("SUPER+CTRL+SHIFT+A"),
                          toggle: () => Assistant.show() }
                    ]
                }
            }
            Label {
                visible: Caffeine.on && Caffeine.until !== 0 && !hover.layout.tightRight
                anchors.verticalCenter: parent.verticalCenter
                text: Caffeine.until === -1 ? "while charging" : "until " + Dates.time(new Date(Caffeine.until))
                size: Theme.tFootnote; weight: Theme.wMedium; tabular: true
                color: Theme.textSecondary
            }
            }
        QuickIcon {
            anchors.verticalCenter: parent.verticalCenter
            icon: "gauge"
            on: Island.panel === "system" || Island.panel === "usage"
            tone: Theme.accent
            badge: Limits.agentsOut.length > 0
            badgeTone: Theme.red
            tip: Limits.agentsOut.length ? "Usage: " + Limits.agentsOut.length + " agent" + (Limits.agentsOut.length === 1 ? "" : "s") + " out"
                : "System: CPU, memory, GPU, modes"
            onClicked: Island.open(Limits.agentsOut.length ? "usage" : "system", hover.bar.screenName, hover.openVia, "island")
        }
        Item {
            id: bellRow
            Accessible.role: Accessible.Button
            Accessible.name: "Notifications"
            Accessible.onPressAction: bellRow.activateFromKey()
            anchors.verticalCenter: parent.verticalCenter
            width: bell.implicitWidth
            height: bell.implicitHeight
            activeFocusOnTab: visible
            FocusRing { cornerRadius: Theme.r2 }
            function activateFromKey() { Notifs.toggleCenter("notifications", hover.openVia, hover.bar.screenName) }
            BellIcon {
                id: bell
                count: Notifs.inbox
                muted: Notifs.muted
                dnd: Notifs.dnd
                missed: Notifs.missed.length > 0
                urgent: Notifs.missed.some(i => i.severity === "critical")
                badgeTone: Notifs.bellBadgeTone
                tip: Notifs.bellTip
                onTapped: Notifs.toggleCenter("notifications", hover.openVia, hover.bar.screenName)
                onQuickPressed: Notifs.toggleUserDnd()
            }
            HoverHandler { id: bellHover; cursorShape: Qt.PointingHandCursor }
        }
        }
        Row {
            anchors.right: parent.right
            id: statusLine
            height: Math.max(Theme.sp(Theme.statRingSize), implicitHeight)
            spacing: Theme.s2
            Rectangle {
                id: updChip
                property bool menuFromKeys: false
                visible: Updates.running || Updates.total > 0
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.sp(24); radius: height / 2
                width: updRow.implicitWidth + Theme.s4
                Behavior on width { NumberAnimation { duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                clip: true
                scale: updArea.pressed ? Theme.pressScaleSmall : 1
                Behavior on scale { NumberAnimation { duration: updArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                readonly property bool hot: updArea.containsMouse
                color: Theme.tint(Theme.activityWorking, Updates.running ? 0.12 : hot ? 0.2 : 0.11)
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                activeFocusOnTab: visible
                FocusRing { cornerRadius: updChip.radius }
                function activateFromKey() { Island.open("updates", hover.bar.screenName, hover.openVia, "island") }
                Keys.onPressed: e => {
                    const shiftF10 = e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier);
                    if (e.key === Qt.Key_Menu || shiftF10 || e.key === Qt.Key_Down) {
                        updMenu.confirmAll = false;
                        updChip.menuFromKeys = true;
                        updMenu.openByKeys();
                        e.accepted = true;
                    }
                }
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
                        color: Theme.activityWorking
                        active: updChip.hot
                    }
                    Label {
                        visible: Updates.running
                        anchors.verticalCenter: parent.verticalCenter
                        text: Updates.app.doing || "Installing"
                        size: Theme.tSub; weight: Theme.wMedium
                        color: Theme.activityWorking
                    }
                    RollingNumber {
                        visible: !Updates.running || !Updates.app.change
                        anchors.verticalCenter: parent.verticalCenter
                        value: Updates.running ? Math.round(Updates.progress * 100) : Updates.total
                        suffix: Updates.running ? "%" : ""
                        size: Theme.tSub; weight: Theme.wSemibold
                        color: Theme.activityWorking
                    }
                    Label {
                        visible: !Updates.running && !hover.layout.tightRight && hoverTray.naturalW + hoverStatus.width + Theme.sp(126) <= hover.layout.sideCap
                        anchors.verticalCenter: parent.verticalCenter
                        text: Updates.total === 1 ? "update" : "updates"
                        size: Theme.tSub; weight: Theme.wMedium
                        color: Theme.activityWorking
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
                        else Island.open("updates", hover.bar.screenName, hover.openVia, "island");
                    }
                }
                Accessible.role: Accessible.Button
                Accessible.name: Updates.running && Updates.app.change ? Updates.app.doing + ", " + Updates.app.stage : Updates.running ? "Installing updates, " + Math.round(Updates.progress * 100) + "%" : Updates.total + (Updates.total === 1 ? " update" : " updates")
                Accessible.onPressAction: Island.open("updates", hover.bar.screenName, hover.openVia, "island")
                TrayMenu {
                    id: updMenu
                    property bool confirmAll: false
                    anchorItem: updChip
                    anchorHovered: updArea.containsMouse
                    window: hover.bar
                    onClosed: if (updChip.menuFromKeys) { updChip.menuFromKeys = false; if (updChip.visible) updChip.forceActiveFocus(Qt.TabFocusReason); }
                    items: Updates.running ? [
                        { text: "Show progress", glyph: "arrow-clockwise", triggered: () => Island.open("updates", hover.bar.screenName, hover.openVia, "island") }
                    ] : [
                        { text: "Review and update", glyph: "arrow-clockwise", triggered: () => Island.open("updates", hover.bar.screenName, hover.openVia, "island") },
                        { text: updMenu.confirmAll ? (Updates.aurLive.length && !Updates.aurReadOnly ? "Click again: AUR without review" : "Click again: update everything") : "Update everything now", glyph: "lightbulb", danger: updMenu.confirmAll, keepOpen: !updMenu.confirmAll,
                          enabled: Updates.runnableCount > 0, triggered: () => { if (!updMenu.confirmAll) { updMenu.confirmAll = true; return; } Updates.runAll(); } },
                        { text: "Update in a terminal", glyph: "terminal", triggered: () => Updates.terminal() },
                        { isSeparator: true },
                        { text: "Check again", glyph: "arrows-clockwise", triggered: () => Updates.check() }
                    ]
                }
                Tip {
                    text: Updates.running ? Updates.app.change ? Updates.app.doing + " · " + Updates.app.stage : "Updating · " + Updates.phaseLabel
                        : Updates.repoLive.length + " Arch · " + Updates.aurLive.length + " AUR" + (Updates.waitingReview ? " · " + Updates.waitingReview + " to review" : "") + " · click to install"
                    shown: updArea.containsMouse
                    below: true
                }
            }
            TrayRow {
                id: hoverTray
                window: hover.bar
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s1
                targetSize: Theme.s5
                readonly property real usedW: (updChip.visible ? updChip.width + parent.spacing : 0)
                    + hoverStatus.width + parent.spacing
                readonly property real naturalW: count > 0 ? count * targetSize + (count - 1) * spacing : 0
                width: Math.min(naturalW, Math.max(targetSize, hover.layout.sideCap - usedW))
            }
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
