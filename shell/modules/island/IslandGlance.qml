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

    readonly property real pad: 22
    readonly property real gap: 20
    // One line of type: pad · where · gap · when · gap · what · pad, the gaps
    // equal, every label on the clock's baseline. Each side is as wide as
    // its own text, so the time sits a little off centre when the sides
    // differ. With both sides the width of the longer one (as before) a
    // short app name left a wide hole on one side of the time and the other
    // side crowded it.
    // From the labels' own text widths: the rows' widths depend on these,
    // and sizing from them settled on almost nothing (the name ran under the clock).
    readonly property real hiddenW: glance.bar.splitHasHidden ? hiddenBtn.implicitWidth + Theme.s2 : 0
    readonly property real leftW: Math.min(170, 26 + appName.implicitWidth)
    readonly property real rightW: Math.min(210, rightText.implicitWidth + (glance.playing ? 30 : 0) + hiddenW)
    implicitWidth: Math.round(2 * (pad + gap) + leftW + rightW + when.implicitWidth)
    implicitHeight: 52

    // ── Where ──
    Row {
        id: left
        x: glance.pad
        anchors.baseline: when.baseline
        baselineOffset: appName.y + appName.baselineOffset
        width: glance.leftW
        spacing: 8
        opacity: glance.bar.focusedHere ? 1 : 0.55
        Item {
            id: appIcon
            width: 18; height: 18
            anchors.verticalCenter: parent.verticalCenter
            readonly property string path: glance.app && glance.app.icon ? NotifAdapters.iconSource(glance.app.icon) : ""
            IconImage { anchors.fill: parent; visible: appIcon.path !== ""; source: appIcon.path; asynchronous: true }
            Icon { visible: appIcon.path === ""; anchors.centerIn: parent; name: "app-window"; size: Theme.sp(Theme.tCallout); color: Theme.textSecondary }
        }
        Label {
            id: appName
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, glance.leftW - 26)
            elide: Text.ElideRight
            text: glance.app ? glance.app.name : glance.winClass ? glance.winClass.charAt(0).toUpperCase() + glance.winClass.slice(1) : "Desktop"
            size: Theme.tCallout; weight: Theme.wMedium
        }
    }

    // ── When ──
    Row {
        id: when
        // Centred between the sides (from the middle, so it holds while the
        // island's width springs).
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: (glance.leftW - glance.rightW) / 2
        anchors.verticalCenter: parent.verticalCenter
        baselineOffset: glanceClock.y + glanceClock.baselineOffset
        spacing: 9
        IslandClock {
            id: glanceClock
            opacity: glance.clockHidden ? 0 : 1   // not visible: the Row would close up under the flying clock
            now: glance.bar.now; size: Theme.tTitle2
            rounded: false; weight: Theme.wMedium
            color: Theme.clockInk
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            anchors.baseline: glanceClock.baseline
            text: Dates.shortDate(glance.bar.now)
            size: Theme.tCallout; weight: Theme.wMedium
            color: Theme.textTertiary
        }
    }

    // ── What's playing, else what's waiting ──
    Row {
        id: right
        anchors.right: parent.right
        anchors.rightMargin: glance.pad
        anchors.baseline: when.baseline
        baselineOffset: rightText.y + rightText.baselineOffset
        spacing: 8
        layoutDirection: Qt.RightToLeft
        Rectangle {
            id: hiddenBtn
            visible: glance.bar.splitHasHidden
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: hiddenRow.implicitWidth + Theme.s3
            height: Theme.sp(22); radius: height / 2
            color: hiddenArea.containsMouse ? Theme.wash(3) : Theme.wash(2)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            Row {
                id: hiddenRow
                anchors.centerIn: parent
                spacing: Theme.s1
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "eye"; size: Theme.sp(Theme.tFootnote)
                    color: hiddenArea.containsMouse ? Theme.textPrimary : Theme.textSecondary
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(glance.bar.splitHiddenCount)
                    size: Theme.tFootnote; weight: Theme.wMedium; tabular: true
                    color: hiddenArea.containsMouse ? Theme.textPrimary : Theme.textSecondary
                }
            }
            MouseArea {
                id: hiddenArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: glance.bar.restoreSplit()
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Show " + (glance.bar.splitHiddenCount === 1 ? "hidden capsule" : glance.bar.splitHiddenCount + " hidden capsules")
            Accessible.onPressAction: glance.bar.restoreSplit()
            Tip {
                text: "Show " + (glance.bar.splitHiddenCount === 1 ? "hidden capsule" : glance.bar.splitHiddenCount + " hidden capsules")
                shown: hiddenArea.containsMouse
                below: true
            }
        }
        Label {
            id: rightText
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, glance.rightW - (art.visible ? 30 : 0) - glance.hiddenW))
            elide: Text.ElideRight
            text: glance.waiting ? glance.bar.waitingWho
                : glance.playing ? (Media.title(glance.player) || glance.player.identity || "Playing")
                : Notifs.missed.length ? (Notifs.missed.length === 1 ? "1 missed" : Notifs.missed.length + " missed")
                : Notifs.dnd ? "Focus on"
                : Notifs.inbox ? (Notifs.inbox === 1 ? "1 notification" : Notifs.inbox + " notifications")
                : "All caught up"
            size: Theme.tSub; weight: glance.playing || glance.waiting || Notifs.missed.length ? Theme.wMedium : Theme.wRegular
            color: glance.waiting ? Theme.orange : Notifs.missed.length ? Theme.textPrimary : glance.playing ? Theme.textSecondary : Theme.textTertiary
        }
        ClippingRectangle {
            id: art
            visible: glance.playing
            anchors.verticalCenter: parent.verticalCenter
            width: 22; height: 22; radius: 6
            color: Theme.wash(2)
            ArtImage { anchors.fill: parent; source: glance.playing ? (glance.player.trackArtUrl || "") : ""; px: 44; player: glance.player; frame: MediaFrame }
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
