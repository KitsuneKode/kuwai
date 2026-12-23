import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "panelSwipe.mjs" as PanelSwipe
import "wheelFlick.mjs" as Flick

Item {
    id: surface
    required property var win
    readonly property Spring bv: win.bv
    readonly property Item dropShelf: win.dropShelf
    readonly property Spring dv: win.dv
    readonly property Timer foldTailEnd: win.foldTailEnd
    readonly property Spring m: win.m
    readonly property Spring mv: win.mv
    readonly property Spring nv: win.nv
    readonly property Spring pv: win.pv
    readonly property Spring sh: win.sh
    readonly property alias aim: aim
    readonly property alias cardWheelLet: cardWheelLet
    readonly property alias frame: frame
    readonly property alias frameHover: frameHover
    readonly property alias menuWheelMask: menuWheelMask
    readonly property alias notchBand: notchBand
    readonly property alias notchBandArea: notchBandArea
    readonly property alias notchMenuBand: notchMenuBand
    readonly property alias notchMenuBandArea: notchMenuBandArea
    readonly property alias panelWheelMask: panelWheelMask
    readonly property alias pushDrag: pushDrag
    readonly property alias recSat: recSat
    readonly property alias slop: slop
    readonly property alias liveReach: liveReach
    readonly property alias slopHover: slopHover
    readonly property alias split: split
    readonly property alias voxSat: voxSat
    readonly property alias body: body
    readonly property alias alertLoader: body.alertLoader
    readonly property alias bodyScrim: body.bodyScrim
    readonly property alias deviceLoader: body.deviceLoader
    readonly property alias flyer: body.flyer
    readonly property alias ghostOut: body.ghostOut
    readonly property alias glanceLoader: body.glanceLoader
    readonly property alias hoverLoader: body.hoverLoader
    readonly property alias notchMenuLoader: body.notchMenuLoader
    readonly property alias panelGhost: body.panelGhost
    readonly property alias panelIn: body.panelIn
    readonly property alias panelLoader: body.panelLoader
    readonly property alias panelScope: body.panelScope
    readonly property alias peekLoader: body.peekLoader
    readonly property alias restRow: body.restRow
    readonly property alias voxWordsLoader: body.voxWordsLoader
    Item {
        id: shadowBox
        x: frame.x + win.ear
        y: frame.y
        width: win.shapeW
        height: frame.height
    }
    Elevation {
        target: shadowBox
        visible: frame.visible && frame.opacity > 0.01 && shadowBox.height > 2
        radius: Math.min(frame.height / 2, 30)
        strength: frame.visible ? (0.25 + 0.75 * Math.max(m.value, pv.value, mv.value)) * frame.opacity : 0
    }
    Item {
        id: slop
        x: frame.x - 8; y: 0
        width: frame.width + 16; height: frame.y + frame.height + 8
        HoverHandler { id: slopHover; onHoveredChanged: win.syncHover() }
        PointHandler {
            acceptedButtons: Qt.AllButtons
            onActiveChanged: {
                if (!active || frameHover.hovered) return;
                if (win.panelHere) Island.close();
                else if (win.notchMenuOpen) Island.closeNotchMenu();
                else if (split.pinnedHoverKind !== "") split.closeHoverCard();
                win.hovered = false;
                win.syncHover();
            }
        }
    }
    IslandSplit {
        id: split
        anchors.fill: parent
        bar: win
        leftEdge: frame.x + win.ear - voxSat.room
        rightEdge: frame.x + frame.width - win.ear + recSat.room
        topY: win.top
        h: win.restH
        activity: restRow.activity
        atRest: win.showBar && win.outNow && !Saver.showing && !Saver.locked && !Saver.screensOff && !win.screenFullscreen
                && !win.panelHere && !win.notchMenuOpen && !win.grown && !win.bannerHere && !win.peekHere && !win.deviceHere
                && restRow.opacity > 0.01
    }
    LiveReach { id: liveReach; win: surface.win }
    GooBridge {
        id: capsuleJoin
        readonly property Item pill: {
            for (const p of split.pills) if (p && p.visible && p.pullP > 0.01) return p;
            return null;
        }
        readonly property real pad: Theme.s5
        readonly property real x0: pill ? Math.min(frame.x, pill.x) - pad : 0
        x: x0
        width: pill ? Math.max(frame.x + frame.width, pill.x + pill.width) + pad - x0 : 1
        height: pill ? Math.max(frame.y + frame.height, pill.y + pill.height) + pad : 1
        bridge: pill ? pill.pullP : 0
        held: !!pill && pill.pullArmed
        notch: Qt.rect(frame.x - x0, frame.y, frame.width, frame.height)
        radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
        ear: win.notch ? win.ear : 0
        full: win.notch ? 0 : 1
        blob: pill ? Qt.rect(pill.x - x0, pill.y, pill.width, pill.height) : Qt.rect(0, 0, 0, 0)
        blobRadius: Math.min(split.ph * 0.42, Theme.r3)
        fill: Theme.glassIsland
        edge: Theme.edge(1)
    }
    DictationSatellite {
        id: voxSat
        bar: win
        shown: win.voxSplit
        warn: win.voxStage.warn
        seat: win.voxSeat
        edge: frame.x
        topY: win.top
        h: win.restH
        under: frame.y + frame.height
        moving: !Saver.showing && !Saver.locked && !Saver.screensOff
    }
    RecordSatellite {
        id: recSat
        objectName: "recordSatellite"
        bar: win
        shown: win.recOut
        seat: win.recSeat
        edge: frame.x + frame.width
        topY: win.top
        h: win.restH
        under: frame.y + frame.height + (voxSat.out && win.voxSeat === "below" ? voxSat.ph + voxSat.gap : 0)
        moving: !Saver.showing && !Saver.locked && !Saver.screensOff
    }
    Item {
        id: panelWheelMask
        visible: ((win.panelHere && win.panelTracking) || (win.grown && win.glanceDragging)) && frame.visible
        x: frame.x + win.ear
        y: 0
        width: win.shapeW
        height: win.top + Math.max(frame.height, sh.value)
    }
    Item {
        id: menuWheelMask
        visible: win.notchMenuOpen && win.menuTracking && frame.visible
        x: frame.x + win.ear
        y: 0
        width: win.shapeW
        height: win.top + Math.max(frame.height, sh.value)
    }
    MouseArea {
        id: foldTailCatch
        anchors.fill: parent
        z: 900
        enabled: win.foldTail !== null
        acceptedButtons: Qt.NoButton
        hoverEnabled: false
        onWheel: wheel => {
            const devType = wheel.device ? wheel.device.type : 0;
            const touch = PanelSwipe.isTouchpadWheel(devType, wheel.pixelDelta.y, wheel.pixelDelta.x, wheel.phase, wheel.angleDelta.y, wheel.angleDelta.x);
            if (!touch) { wheel.accepted = false; return; }
            const phased = wheel.phase !== Qt.NoScrollPhase;
            const up = PanelSwipe.wheelUpDelta(wheel.pixelDelta.y, wheel.angleDelta.y, wheel.inverted, SessionState.trackpadNatural, phased, true);
            const r = Flick.swallow(win.foldTail, Date.now(), up, wheel.phase);
            win.foldTail = r.tail;
            if (r.tail) foldTailEnd.restart();
            else foldTailEnd.stop();
            wheel.accepted = r.swallow;
        }
    }
    Item {
        id: frame
        visible: !Saver.showing && !Saver.locked && !Saver.screensOff
        width: win.shapeW + win.ear * 2
        height: Math.max(0, sh.value - win.pull)
        x: Math.round((win.width - width) / 2)
        y: win.top
        opacity: (win.showBar ? (win.outNow ? 1 : 0) : Math.max(0, Math.min(1, Math.max(pv.value, mv.value, bv.value, nv.value, dv.value) * 2.5)))
                 * (win.filmRest ? Math.max(0, Math.min(1, sh.value / Math.max(1, win.restH))) : 1)
        Behavior on opacity { enabled: win.tucked || !win.outNow; NumberAnimation { duration: win.outNow ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

        HoverHandler {
            id: frameHover
            onHoveredChanged: { aim.reset(); win.syncHover(); }
            onPointChanged: if (hovered && !win.grown) aim.add(point.position.x, point.position.y)
        }
        DropArea {
            id: notchDrop
            anchors.fill: parent
            enabled: dropShelf.acceptsDrop
            keys: ["text/uri-list", "text/plain*"]
            onEntered: drag => dropShelf.dragEnter(drag.urls, drag.hasText ? drag.text : "")
            onExited: dropShelf.dragLeave()
            onDropped: drop => { if (dropShelf.dropped(drop.urls, drop.hasText ? drop.text : "", "keep")) drop.accept(Qt.CopyAction); }
        }
        Item {
            id: dropReach
            readonly property var staged: Island.dragStage && Island.dragStage.kind && (!Island.dragStage.screen || Island.dragStage.screen === win.screenName) ? Island.dragStage : null
            readonly property bool hot: notchDrop.containsDrag || staged !== null
            readonly property real liveX: notchDrop.containsDrag ? notchDrop.drag.x : staged ? Number(staged.x) || frame.width / 2 : -1
            property real heldX: frame.width / 2
            onLiveXChanged: if (liveX >= 0) heldX = liveX
            readonly property real dragY: notchDrop.containsDrag ? notchDrop.drag.y : staged ? Number(staged.y) || 0 : 0
            readonly property real dropW: Theme.sp(Theme.s5 + Theme.s3)
            readonly property real dropH: Theme.sp(Theme.s4 + Theme.s1)
            readonly property real lean: Math.max(0, Math.min(1, dragY / Math.max(1, frame.height)))
            readonly property real pad: Theme.s5 * 2
            anchors.fill: parent
            z: 900
            Spring { id: reachS; tier: Theme.springModerate; epsilon: 0.002; target: dropReach.hot ? 1 : 0 }
            Spring {
                id: reachX
                tier: Theme.springFast
                epsilon: 0.3
                target: Math.max(win.ear + dropReach.dropW / 2, Math.min(frame.width - win.ear - dropReach.dropW / 2, dropReach.heldX))
                Component.onCompleted: settle()
            }
            LiquidRim {
                x: -dropReach.pad
                width: frame.width + dropReach.pad * 2
                height: frame.height + dropReach.pad
                spread: dropReach.pad
                ear: win.notch ? win.ear : 0
                radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
                full: win.notch ? 0 : 1
                strength: 0
                glow: reachS.value
                tint: Theme.accent
            }
            GooBridge {
                x: -dropReach.pad
                width: frame.width + dropReach.pad * 2
                height: frame.height + dropReach.pad * 2
                decorative: false
                dropHot: dropReach.hot
                bridge: reachS.value
                blobOwn: 1
                notch: Qt.rect(dropReach.pad, 0, frame.width, frame.height)
                radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
                ear: win.notch ? win.ear : 0
                full: win.notch ? 0 : 1
                readonly property real bw: dropReach.dropW * Math.max(0, Math.min(1, reachS.value))
                readonly property real bh: dropReach.dropH * Math.max(0, Math.min(1, reachS.value))
                blob: Qt.rect(dropReach.pad + reachX.value - bw / 2, frame.height + Theme.s2 * (0.5 + 0.5 * dropReach.lean) * reachS.value, bw, bh)
                blobRadius: bh / 2
                fill: Theme.notchFill
                edge: Qt.alpha(Theme.accent, 0.8)
            }
        }
        Fling { id: aim }
        Item {
            id: notchBand
            objectName: "notchBand"
            visible: win.panelHere && win.shownPanel !== "live"
            z: 800
            width: Math.max(win.zoneW, Theme.sp(140))
            height: win.backH > 0 ? win.top + Theme.s2 + 2 : Math.max(Theme.sp(18), win.top + Theme.s4)
            x: Math.round((frame.width - width) / 2)
            y: -win.top
            MouseArea {
                id: notchBandArea
                readonly property bool screenEdge: true
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: win.syncHover()
                onClicked: Island.close()
            }
            Tip { text: "Click to close"; shown: notchBandArea.containsMouse; below: true }
            Accessible.role: Accessible.Button
            Accessible.name: "Close " + Island.titleOf(win.shownPanel)
            Accessible.onPressAction: Island.close()
        }
        Item {
            id: notchMenuBand
            visible: win.notchMenuOpen && !win.panelHere
            z: 800
            width: Math.max(win.zoneW, Theme.sp(140))
            height: Math.max(Theme.sp(14), win.top + Theme.s3)
            x: Math.round((frame.width - width) / 2)
            y: -win.top
            MouseArea {
                id: notchMenuBandArea
                readonly property bool screenEdge: true
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: win.syncHover()
                onClicked: Island.closeNotchMenu()
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Close island menu"
            Accessible.onPressAction: Island.closeNotchMenu()
        }
        Accessible.role: Accessible.Grouping
        Accessible.name: "Island"
        DragHandler {
            id: pushDrag
            enabled: win.cardHere
            target: null
            xAxis.enabled: false
            property real from: 0
            readonly property Fling fling: Fling {}
            onCentroidChanged: {
                if (!active) return;
                const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
                fling.add(0, dy);
                const up = pushDrag.from - dy;
                win.pull = up > 0 ? Math.min(up, sh.value) : -win.rubber(-up, 30);
            }
            onActiveChanged: {
                if (active) { from = Math.max(0, win.pull); fling.reset(); return; }
                if (!win.cardHere) { win.pull = 0; return; }
                const v = fling.vy();
                if (v < Theme.swipeFlick && (win.pull >= Theme.swipeThreshold || v < -Theme.swipeFlick)) { win.pushBack(v * 1000); return; }
                if (win.pull < -10 && win.peekHere && Notifs.peek) {
                    if (Notifs.peekExpanded || centroid.velocity.y > 900) Notifs.readInIsland(Notifs.peek);
                    else Notifs.expandPeek();
                }
                win.pull = 0;
            }
        }
        DragHandler {
            enabled: !win.cardHere && win.assistHere && Island.panel === ""
            target: null
            xAxis.enabled: false
            onActiveChanged: {
                if (active) return;
                const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
                if (dy < 24 && centroid.velocity.y < 600) return;
                const d = OllamaService.bgDone;
                OllamaService.openSession(d ? d.sessionId : (OllamaService.streaming ? OllamaService.draftSessionId : ""));
            }
        }
        Timer {
            id: cardWheelLet
            interval: 80
            onTriggered: {
                if (!win.cardHere) { cardWheel.sum = 0; return; }
                if (win.pull >= Theme.swipeThreshold * 0.65) { win.pushBack(-600); win.foldedByWheel(); }
                else win.pull = 0;
                cardWheel.sum = 0;
            }
        }
        MouseArea {
            id: cardWheel
            anchors.fill: parent
            enabled: win.cardHere
            acceptedButtons: Qt.NoButton
            hoverEnabled: false
            property real sum: 0
            onEnabledChanged: if (!enabled) {
                cardWheelLet.stop();
                sum = 0;
                if (!win.panelTracking && !win.menuTracking && !win.glanceDragging && !pushDrag.active) win.pull = 0;
            }
            onWheel: wheel => {
                const devType = wheel.device ? wheel.device.type : 0;
                const touch = PanelSwipe.isTouchpadWheel(devType, wheel.pixelDelta.y, wheel.pixelDelta.x, wheel.phase, wheel.angleDelta.y, wheel.angleDelta.x);
                if (!touch) { wheel.accepted = false; return; }
                const phased = wheel.phase !== Qt.NoScrollPhase;
                const up = PanelSwipe.wheelUpDelta(wheel.pixelDelta.y, wheel.angleDelta.y, wheel.inverted, SessionState.trackpadNatural, phased, true);
                if (up === 0) { wheel.accepted = sum > 0; return; }
                sum = Math.max(0, sum + up);
                if (sum > 0) {
                    wheel.accepted = true;
                    win.pull = PanelSwipe.pullFor(sum, sh.value);
                    cardWheelLet.restart();
                } else {
                    wheel.accepted = false;
                    cardWheelLet.stop();
                    win.pull = 0;
                }
            }
        }
        TapHandler { enabled: win.cardHere; acceptedButtons: Qt.RightButton; onTapped: win.pushBack(0) }

        NotchShape {
            visible: win.notch
            w: win.shapeW
            h: frame.height
            ear: win.ear
            radius: win.shapeRadius
            fill: Theme.notchFill
            expand: Math.max(pv.value, mv.value, m.value)
            capH: win.restH
            drawStroke: !rim.visible || rim.strength < 0.25
            strokeLevel: rim.visible ? 1 - rim.strength / 0.25 : 1
        }
        LiquidRim {
            id: rim
            width: frame.width
            height: frame.height
            ear: win.notch ? win.ear : 0
            radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
            full: win.notch ? 0 : 1
            strength: Math.max(pv.value, mv.value, m.value * 0.8)
            light: frameHover.hovered && !Theme.reduceMotion
                ? Qt.point(frameHover.point.position.x - x, frameHover.point.position.y)
                : Qt.point(width * 0.22, height + 90)
        }
        LiquidRim {
            readonly property real reach: 16
            x: -reach
            width: frame.width + reach * 2
            height: frame.height + reach
            spread: reach
            ear: win.notch ? win.ear : 0
            radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
            full: win.notch ? 0 : 1
            strength: 0
            glow: win.needGlow
            tint: Theme.orange
        }
        GlassCard {
            visible: !win.notch
            anchors.fill: parent
            radius: Math.min(frame.height / 2, 30)
            tint: Theme.floatFill
        }

        IslandBody {
            id: body
            win: surface.win
        }
    }
}
