import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/lockPlate.mjs" as Plate
import "clockPalette.mjs" as ClockPalette
import "../../services/lockDepth.mjs" as Depth
import "lockFaces.mjs" as Faces

Item {
    id: face
    property string chosen: Settings.lockFace
    property var tweaks: Settings.lockFaceLook
    property string wall: ""
    property string source: ""
    property bool shown: true
    property bool awake: true
    property bool sample: false
    property real detail: 1
    property bool unveil: false
    property real u: 0
    property real ask: 0
    property real floor: height * 0.86
    property real clockFloor: height
    property rect hintZone: Qt.rect(0, 0, 0, 0)
    property alias portal: slot.data
    function covers(from, p) { return notifs.covers(from, p); }
    signal failed(var img)
    signal tapped(var item)
    signal ended()

    readonly property real move: Theme.reduceMotion ? 0 : 1
    readonly property bool portrait: height > width
    readonly property var look: Faces.drawn(chosen, tweaks, { music: sample || heard.player !== null })
    readonly property bool night: look.face === "night"
    readonly property bool listening: look.face === "listen"
    readonly property bool day: look.face === "day"
    readonly property bool still: picture.sharp
    readonly property bool settled: picture.settled
    readonly property bool artShown: picture.coverReady
    readonly property real zoom: 1 + (picture.sharp || picture.plain ? 0 : 0.08) * (1 - u) * move
    readonly property real dim: night ? 0 : Faces.dimOf(look.dim)
    readonly property alias ground: ground
    readonly property alias notifs: notifs
    readonly property real hintTone: tones.tones[1] || 0
    property date now: new Date()

    onShownChanged: if (shown) tick()
    onAwakeChanged: if (!awake) notifs.open = false
    function tick() { now = new Date(); minute.interval = 60000 - (Date.now() % 60000) + 50; minute.restart(); }
    Timer { id: minute; running: face.shown; interval: 60000 - (Date.now() % 60000) + 50; onTriggered: face.tick() }

    readonly property int fullPx: Faces.fitPx(look, { width: width, height: height }, Faces.clockPx(look, width, height, Theme.textScale, clock.perPx), clockFloor, look.date === "on" ? Theme.lockDateRoom : 0)
    readonly property int clockPx: Math.round(fullPx * stand.scale)
    readonly property real dateScale: Faces.dateScaleOf(clockPx)
    readonly property real gap: Math.round(clockPx * 0.09) + Theme.s2
    readonly property real blockH: (dateLine.visible ? dateLine.height + gap : 0) + clock.height
    readonly property real restTop: height * Faces.topOf(look, portrait)
    readonly property var cutout: look.face === "behind" && wall !== "" ? LockDepth.of(wall) : null
    readonly property var stand: {
        const from = (restTop + (dateLine.visible ? Theme.sp(Theme.tLockDate) * 1.8 + fullPx * 0.09 + Theme.s2 : 0)) / Math.max(1, height);
        if (!cutout || !cutout.ok || !picture.stillReady) return { y: from, hidden: 0, deep: false, scale: 1 };
        const c = depth.crop(picture.still), wide = fullPx * (clock.perPx + 0.05) / width, high = fullPx * 0.72 / height;
        return Depth.fit(cutout.cover, { x: c.x, y: c.y, z: c.z, w: c.w }, { width: wide, height: high }, from, 0.42);
    }
    readonly property bool deep: stand.deep
    readonly property var drift: night ? Faces.wander(now.getHours() * 60 + now.getMinutes(), 2 * Theme.s5) : ({ x: 0, y: 0 })
    readonly property real side: Faces.sideOf(width, Theme.s5)
    readonly property var spot: Faces.placeOf(look, { width: width, height: height }, { width: clock.width, height: blockH }, Theme.s5)
    readonly property real clockX: spot.x + drift.x
    readonly property real clockY: Math.round(look.face === "behind" ? stand.y * height : spot.y + blockH - clock.height) + drift.y
    readonly property real blockTop: clockY - (blockH - clock.height)
    readonly property real blockFoot: clockY + clock.height + (line.visible ? line.height + gap : 0)
    readonly property var clockPick: ClockPalette.clockInk({ mode: Settings.lockClockColor, accent: Theme.accent, mood: ground.mood, bright: ground.bright, dim: ground.dim, base: dim, most: ground.most, rich: Faces.hero(look) })
    readonly property color ink: Qt.rgba(clockPick.r, clockPick.g, clockPick.b, night ? 0.6 : 1)

    LockPicture {
        id: picture
        readonly property bool settled: !sharp || still.status !== Image.Loading
        anchors.fill: parent
        scale: face.zoom
        visible: face.shown
        shown: face.shown
        source: face.source
        manner: face.look.picture
        detail: face.detail
        cover: Media.safeArt
        covered: !face.sample && !face.night && face.look.music === "on" && Media.playing && Media.safeArt !== "" && (face.listening || !sharp)
        u: face.u
        unveil: face.unveil
        onFailed: img => face.failed(img)
    }
    Item { id: slot; anchors.fill: parent; scale: face.zoom; visible: face.shown }
    Rectangle { anchors.fill: parent; visible: face.shown; color: Qt.rgba(0, 0, 0, face.dim * (1 - face.u)) }
    ClockGround {
        id: ground
        anchors.fill: parent
        visible: !face.night
        active: face.shown
        source: picture.probe
        sharp: picture.sharp
        ink: face.ink
        want: ClockPalette.TARGET
        base: face.dim
        area: Qt.rect(Math.min(face.clockX, dateLine.x), face.blockTop, Math.max(clock.width, dateLine.width, line.visible ? line.width : 0), (face.listening ? cards.y + cover.y + cover.height : face.blockFoot) - face.blockTop)
        opacity: 1 - face.u
    }
    WallTone {
        id: tones
        active: face.shown
        externalPixels: true
        grid: ground.sampledGrid
        pixels: ground.sampledPixels
        source: picture.probe
        zones: [Plate.zoneOf(cards, face.width, face.height), Plate.zoneOf(face.hintZone, face.width, face.height), Plate.zoneOf(agenda, face.width, face.height), Plate.zoneOf(corner, face.width, face.height)]
    }
    readonly property var plateInks: ({ scrim: dim, frost: Theme.platter.a, tone: Theme.glassBlack.r, most: Theme.glassIsland.a, inks: [{ alpha: 1, want: 4.5 }, { alpha: 0.5, want: 3 }] })
    property real plate: Plate.plateFor(tones.tones[0] || 0, plateInks)
    property real agendaPlate: Plate.plateFor(tones.tones[2] || 0, plateInks)
    Behavior on plate { enabled: face.shown; NumberAnimation { duration: Theme.artMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }

    Item {
        id: behind
        anchors.fill: parent
        visible: face.shown
        opacity: 1 - face.u
        transform: [
            Scale { origin.x: face.clockX + clock.width / 2; origin.y: face.blockTop; xScale: 1 - face.ask * 0.12 * face.move; yScale: xScale },
            Translate { y: -(face.ask * 24 + face.u * 40) * face.move }
        ]
        LockClock {
            id: clock
            x: face.clockX
            y: face.clockY
            look: face.look
            now: face.now
            px: face.clockPx
            ink: face.ink
        }
    }
    LockDepthLayer {
        id: depth
        anchors.fill: parent
        visible: face.shown && face.deep
        opacity: 1 - face.u
        still: picture.still
        mask: face.cutout && face.cutout.ok ? face.cutout.mask : ""
        zoom: face.zoom
        dim: face.dim * (1 - face.u)
        shade: ground.shade * (1 - face.u)
        full: ground.full
        reach: ground.reach
    }
    Item {
        id: front
        anchors.fill: parent
        visible: face.shown
        opacity: 1 - face.u
        transform: [
            Scale { origin.x: face.clockX + clock.width / 2; origin.y: face.blockTop; xScale: 1 - face.ask * 0.12 * face.move; yScale: xScale },
            Translate { y: -(face.ask * 24 + face.u * 40) * face.move }
        ]
        Label {
            id: dateLine
            visible: face.look.date === "on"
            x: face.day && !face.portrait ? face.clockX : (face.width - width) / 2 + face.drift.x
            y: face.blockTop
            text: Dates.longDate(face.now)
            size: Math.round(Theme.tLockDate * face.dateScale); weight: Theme.wSemibold
            color: face.ink
        }
        Row {
            id: line
            readonly property bool weather: face.look.weather === "on" && (face.sample || SystemStats.weatherTemp !== "")
            readonly property bool quiet: face.look.status === "on" && Notifs.muted && !face.sample
            readonly property bool agents: face.look.status === "on" && AgentDesktops.count > 0 && !face.sample
            visible: weather || quiet || agents
            x: face.day && !face.portrait ? face.clockX : (face.width - width) / 2
            y: face.clockY + clock.height + face.gap
            spacing: Theme.s5
            ClockChip { visible: line.weather; icon: face.sample ? "sun" : ""; glyph: face.sample ? "" : SystemStats.weatherGlyph; text: face.sample ? "14°" : SystemStats.weatherTemp; color: face.ink }
            ClockChip { visible: line.quiet; icon: "moon"; text: "Do Not Disturb"; color: face.ink }
            ClockChip { visible: line.agents; icon: "monitor-play"; text: AgentDesktops.countText; color: face.ink }
        }
    }
    Item {
        id: below
        anchors.fill: parent
        visible: face.shown
        opacity: 1 - face.u
        transform: Translate { y: -face.u * 40 * face.move }

        LockAgenda {
            id: agenda
            visible: face.day
            x: face.portrait ? (face.width - width) / 2 : face.side
            y: face.blockFoot + Theme.s5
            width: Math.min(Theme.sp(430), face.portrait ? face.width - 2 * Theme.s5 : face.width / 2 - face.side - Theme.s5)
            now: face.now.getTime()
            sample: face.sample
            plate: face.agendaPlate
            ink: face.ink
        }
        Column {
            id: cards
            x: face.day && !face.portrait ? face.width - face.side - width : (face.width - width) / 2
            y: face.day ? (face.portrait ? agenda.y + agenda.height + Theme.s4 : face.blockTop)
                : Math.max(face.listening ? 0 : Math.round(face.height * 0.46), face.blockFoot + Theme.s5)
            width: Theme.sp(430)
            spacing: Theme.s3
            move: Transition {
                enabled: face.awake && !Theme.reduceMotion
                NumberAnimation { property: "y"; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            }
            LockEvent { id: nextEvent; anchors.horizontalCenter: parent.horizontalCenter; allowed: !face.day && face.look.event === "on" && !notifs.open; sample: face.sample; now: face.now.getTime(); plate: face.plate }
            LockCover {
                id: cover
                anchors.horizontalCenter: parent.horizontalCenter
                visible: face.listening && !notifs.open
                player: face.listening ? heard.player : null
                art: face.sample ? "" : Media.safeArt
                side: Math.round(Math.min(face.height * 0.36, face.width * 0.6))
                ink: face.ink
                onEnded: face.ended()
            }
            LockMedia { id: media; anchors.horizontalCenter: parent.horizontalCenter; allowed: face.look.music === "on" && !face.listening && !notifs.open; sample: face.sample; plate: face.plate; live: face.shown && face.awake && !face.sample; onEnded: face.ended() }
            LockNotifs {
                id: notifs
                anchors.horizontalCenter: parent.horizontalCenter
                visible: mode !== "off"
                mode: face.look.notifs
                sample: face.sample
                plate: face.plate
                room: face.floor - cards.y - [nextEvent, cover, media].reduce((n, i) => n + (i.visible ? i.height + cards.spacing : 0), 0) - Theme.s4
                onTapped: item => face.tapped(item)
                onEnded: face.ended()
            }
        }
    }
    LockHeard { id: heard; sample: face.sample }
    LockCorner { id: corner; wallTone: tones.tones[3] || 0; scrim: 1 - (1 - face.dim) * (1 - ground.shade); visible: face.shown && (face.look.status === "on" || Battery.present && !Battery.charging && !Battery.plugged && Battery.pct <= 15); shown: 1 - face.u }
}
