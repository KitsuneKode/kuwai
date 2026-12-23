// The island on hover, before you ask for more: one row, a little bigger
// than the notch at rest. Pulled down (anywhere on it), or clicked away from
// the time and what's playing, it opens the whole hover view
// (IslandHover); hovering alone never does — big things answer a click
// (Settings → Bar & Island → Hover shows: a glance or everything).
//
//   ▣ Kitty              23:29  Thu, Oct 30              ▧ Rock It
//
// Where you are, when (in the same place as the full view's time chip, so the
// clock holds still while the island grows around it), and what's playing or
// waiting (an agent asking you comes first, and goes to it). Two doors: what's
// playing or waiting opens Now Playing or the notifications list; the rest of
// the row, the time included, opens everything.
import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import "panelSwipe.mjs" as PanelSwipe
import "islandGestures.mjs" as IslandGestures

Item {
    id: glance
    required property var bar
    readonly property Item clockItem: glanceClock
    property bool clockHidden: false
    readonly property var player: bar.player
    readonly property bool playing: !!player && player.isPlaying && Settings.hoverMedia && !waiting
    // An agent waiting on you outranks a song: who, in the needs-you colour.
    readonly property bool waiting: bar.waitingCount > 0
    readonly property var focusWin: bar.screenWin
    readonly property var topInfo: focusWin && focusWin.lastIpcObject ? focusWin.lastIpcObject : ({})
    readonly property string winClass: topInfo.class || (focusWin && focusWin.wayland ? (focusWin.wayland.appId || "") : "")
    readonly property var app: winClass ? DesktopEntries.heuristicLookup(winClass) : null

    readonly property real maxW: Math.max(240, (bar.maxWinW !== undefined ? bar.maxWinW : bar.implicitWidth) - 40)
    readonly property real pad: maxW < 600 ? Theme.s4 : 22
    readonly property real gap: maxW < 600 ? Theme.s3 : 20
    readonly property bool showDate: (glanceClock.implicitWidth + 9 + dateLabel.implicitWidth + 2 * pad) <= maxW
    readonly property real whenW: glanceClock.implicitWidth + (showDate ? 9 + dateLabel.implicitWidth : 0)
    readonly property real hiddenW: glance.bar.splitHasHidden ? hiddenBtn.implicitWidth + right.spacing : 0
    readonly property real leftWant: Math.min(Theme.sp(170), appIcon.width + left.spacing + appName.implicitWidth)
    readonly property real rightWant: Math.min(Theme.sp(210), rightText.implicitWidth + (glance.playing ? art.width + right.spacing : 0) + hiddenW)
    readonly property var layout: glanceLayout(maxW, whenW, leftWant, rightWant, pad, gap)
    readonly property real leftW: layout.leftW
    readonly property real rightW: layout.rightW
    implicitWidth: layout.width
    implicitHeight: Math.max(Theme.sp(52), when.implicitHeight + Theme.s4)

    function glanceLayout(maxW, whenW, leftWant, rightWant, pad, gap) {
        const cap = Math.max(240, Number(maxW) || 460);
        const centerW = Math.max(0, Number(whenW) || 0);
        const lw = Math.max(0, Number(leftWant) || 0);
        const rw = Math.max(0, Number(rightWant) || 0);
        const p = Math.max(0, Number(pad) || 0);
        const g = Math.max(0, Number(gap) || 0);
        const sideWant = Math.max(lw, rw);
        const naturalW = Math.round(2 * (p + g + sideWant) + centerW);
        const width = Math.min(cap, Math.max(Math.round(centerW + 2 * p), naturalW));
        const sideRoom = Math.max(0, Math.floor((width - centerW) / 2 - p - g));
        return {
            width: width,
            sideRoom: sideRoom,
            leftW: Math.min(lw, sideRoom),
            rightW: Math.min(rw, sideRoom)
        };
    }


    Row {
        id: left
        visible: glance.layout.sideRoom >= appIcon.width
        x: glance.pad
        anchors.baseline: when.baseline
        baselineOffset: appName.y + appName.baselineOffset
        width: glance.leftW
        spacing: Theme.s2
        opacity: glance.bar.focusedHere ? 1 : 0.55
        Item {
            id: appIcon
            width: Theme.glyphM; height: Theme.glyphM
            anchors.verticalCenter: parent.verticalCenter
            readonly property string path: glance.app && glance.app.icon ? NotifAdapters.iconSource(glance.app.icon) : ""
            IconImage { anchors.fill: parent; visible: appIcon.path !== ""; source: appIcon.path; asynchronous: true }
            Icon { visible: appIcon.path === ""; anchors.centerIn: parent; name: "app-window"; size: Theme.sp(Theme.tCallout); color: Theme.textSecondary }
        }
        Label {
            id: appName
            visible: glance.leftW >= appIcon.width + left.spacing + Theme.sp(20)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, glance.leftW - appIcon.width - left.spacing))
            elide: Text.ElideRight
            text: glance.app ? glance.app.name : glance.winClass ? glance.winClass.charAt(0).toUpperCase() + glance.winClass.slice(1) : "Desktop"
            size: Theme.tCallout; weight: Theme.wMedium
        }
    }

    Row {
        id: when
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        baselineOffset: glanceClock.y + glanceClock.baselineOffset
        spacing: 9
        IslandClock {
            id: glanceClock
            opacity: glance.clockHidden ? 0 : 1
            now: glance.bar.now; size: Theme.tTitle2
            rounded: false; weight: Theme.wMedium
            color: Theme.clockInk
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            id: dateLabel
            visible: glance.showDate
            anchors.baseline: glanceClock.baseline
            text: Dates.shortDate(glance.bar.now)
            size: Theme.tCallout; weight: Theme.wMedium
            color: Theme.textTertiary
        }
    }

    Row {
        id: right
        visible: glance.layout.sideRoom >= (hiddenBtn.visible ? hiddenBtn.implicitWidth : art.visible ? art.width : Theme.sp(20))
        anchors.right: parent.right
        anchors.rightMargin: glance.pad
        anchors.baseline: when.baseline
        baselineOffset: rightText.y + rightText.baselineOffset
        spacing: Theme.s2
        layoutDirection: Qt.RightToLeft
        HiddenCapsules {
            id: hiddenBtn
            bar: glance.bar
            compact: true
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            id: rightText
            readonly property real room: Math.max(0, glance.rightW - (art.visible ? art.width + right.spacing : 0) - glance.hiddenW)
            visible: room >= Theme.sp(20)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, room)
            elide: Text.ElideRight
            text: glance.waiting ? glance.bar.waitingWho
                : glance.playing ? (Media.title(glance.player) || glance.player.identity || "Playing")
                : Notifs.missed.length ? (Notifs.missed.length === 1 ? "1 missed" : Notifs.missed.length + " missed")
                : Notifs.dnd ? "Focus on"
                : Notifs.inbox ? Notifs.inbox + " new"
                : "All caught up"
            size: Theme.tSub; weight: glance.playing || glance.waiting || Notifs.missed.length ? Theme.wMedium : Theme.wRegular
            color: glance.waiting ? Theme.orange : Notifs.missed.length ? Theme.textPrimary : glance.playing ? Theme.textSecondary : Theme.textTertiary
        }
        ClippingRectangle {
            id: art
            visible: glance.playing
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.glyphL; height: Theme.glyphL; radius: 6
            color: Theme.wash(2)
            ArtImage { anchors.fill: parent; source: glance.playing ? Media.cover : ""; px: 44; player: glance.player; frame: MediaFrame }
        }
    }

    // The centre is the biggest target, so it does the most common thing: the
    // time (and the rest of the row) opens everything. The calendar is the
    // full view's time chip, one click on, and the clock still travels into it
    // (2026-11-16: the centre used to open the calendar, and everything else
    // meant a trip to the sides). What's playing or waiting stays its own door.
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    // Pull it down for everything (or up to put it away): the island follows
    // the pointer and the release decides on distance or speed (IslandBar).
    Fling { id: pullFling }
    LiveWheel {
        anchors.fill: parent
        z: 41
        enabled: glanceWheelArea.enabled
        upright: false
        kind: glance.bar.liveKind || ""
        screenName: glance.bar.screenName
    }
    MouseArea {
        id: glanceWheelArea
        anchors.fill: parent
        z: 40
        enabled: glance.bar.grown && !glance.bar.hoverFull && !glance.bar.panelHere
        acceptedButtons: Qt.NoButton
        hoverEnabled: false
        onWheel: wheel => {
            const devType = wheel.device ? wheel.device.type : 0;
            const touch = PanelSwipe.isTouchpadWheel(devType, wheel.pixelDelta.y, wheel.pixelDelta.x, wheel.phase, wheel.angleDelta.y, wheel.angleDelta.x);
            if (!touch) { wheel.accepted = false; return; }
            const phased = wheel.phase !== Qt.NoScrollPhase;
            const up = PanelSwipe.wheelUpDelta(wheel.pixelDelta.y, wheel.angleDelta.y, wheel.inverted, SessionState.trackpadNatural, phased, true);
            if (up !== 0 || glance.bar.glanceDragging) {
                wheel.accepted = true;
                if (up !== 0) glance.bar.glanceWheel(up);
            } else {
                wheel.accepted = false;
            }
        }
    }
    DragHandler {
        enabled: glance.bar.grown && !glance.bar.hoverFull && !glance.bar.panelHere
        target: null
        dragThreshold: 4
        property string axis: ""
        property bool canceled: false
        onCanceled: canceled = true
        onActiveChanged: {
            if (active) {
                canceled = false;
                axis = "";
                pullFling.reset();
                pullFling.add(0, 0);
                const dx0 = centroid.scenePosition.x - centroid.scenePressPosition.x;
                const dy0 = centroid.scenePosition.y - centroid.scenePressPosition.y;
                if (dx0 !== 0 || dy0 !== 0) {
                    pullFling.add(dx0, dy0);
                    axis = IslandGestures.lockAxis(dx0, dy0, axis, 4);
                    if (axis === "y") glance.bar.glancePull(dy0);
                }
                return;
            }
            if (canceled) { glance.bar.glancePull(0); glance.bar.glanceDragging = false; return; }
            const dx = centroid.scenePosition.x - centroid.scenePressPosition.x;
            const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
            const usedAxis = axis || IslandGestures.lockAxis(dx, dy, "", 4);
            if (usedAxis === "x") glance.bar.sideSwipe(dx, pullFling.vx() * 1000);
            else glance.bar.glanceRelease(dy, pullFling.vy());
        }
        onCentroidChanged: {
            if (!active) return;
            const dx = centroid.scenePosition.x - centroid.scenePressPosition.x;
            const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
            pullFling.add(dx, dy);
            axis = IslandGestures.lockAxis(dx, dy, axis, 4);
            if (axis === "y") glance.bar.glancePull(dy);
        }
    }
    TapHandler {
        onTapped: eventPoint => {
            if (hiddenBtn.visible) {
                const hb = hiddenBtn.mapFromItem(glance, eventPoint.position.x, eventPoint.position.y);
                if (hb.x >= 0 && hb.x <= hiddenBtn.width && hb.y >= 0 && hb.y <= hiddenBtn.height) return;
            }
            const p = when.mapFromItem(glance, eventPoint.position.x, eventPoint.position.y);
            if (p.x >= -6 && p.x <= when.width + 6 && p.y >= -8 && p.y <= when.height + 8) {
                glance.bar.full = true;
            } else {
                // What's playing or waiting is its own door too: Now Playing,
                // or the notification center.
                const r = right.mapFromItem(glance, eventPoint.position.x, eventPoint.position.y);
                if (r.x >= -6 && r.x <= right.width + 6 && r.y >= -8 && r.y <= right.height + 8 && glance.waiting)
                    glance.bar.goWaiting();
                else if (r.x >= -6 && r.x <= right.width + 6 && r.y >= -8 && r.y <= right.height + 8 && glance.playing)
                    Island.open("media", glance.bar.screenName, "pointer", "island");
                else if (r.x >= -6 && r.x <= right.width + 6 && r.y >= -8 && r.y <= right.height + 8)
                    Notifs.toggleCenter("notifications", "pointer", glance.bar.screenName);
                else glance.bar.full = true;
            }
        }
    }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: glance.bar.toggleNotchMenu()
    }
    Accessible.role: Accessible.Button
    Accessible.onPressAction: glance.bar.full = true
    Accessible.name: "Island: " + (glance.app ? glance.app.name : "Desktop") + ", " + Dates.clock(glance.bar.now) + ". Click or pull down for everything."
}
