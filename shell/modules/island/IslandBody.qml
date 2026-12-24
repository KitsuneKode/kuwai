import QtQuick
import QtQuick.Effects
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "panelSwipe.mjs" as PanelSwipe
import "islandMorph.mjs" as Morph

Item {
    id: body
    required property var win
    readonly property Spring bv: win.bv
    readonly property Spring dv: win.dv
    readonly property Spring fv: win.fv
    readonly property Spring m: win.m
    readonly property Spring mv: win.mv
    readonly property Spring nv: win.nv
    readonly property Spring pv: win.pv
    readonly property Spring sh: win.sh
    readonly property Spring wv: win.wv
    readonly property Item frame: win.frame
    readonly property Item split: win.split
    readonly property alias alertLoader: alertLoader
    readonly property alias bodyScrim: bodyScrim
    readonly property alias deviceLoader: deviceLoader
    readonly property alias flyer: flyer
    readonly property alias ghostOut: ghostOut
    readonly property alias glanceLoader: glanceLoader
    readonly property alias hoverLoader: hoverLoader
    readonly property alias notchMenuLoader: notchMenuLoader
    readonly property alias panelGhost: panelGhost
    readonly property alias panelIn: panelIn
    readonly property alias panelLoader: panelLoader
    readonly property alias panelScope: panelScope
    readonly property alias peekLoader: peekLoader
    readonly property alias restRow: restRow
    readonly property alias voxWordsLoader: voxWordsLoader
    readonly property Item surfaceScrim: bodyScrim
    x: win.ear
    width: win.shapeW
    height: frame.height
    clip: true
    opacity: 1 - 0.55 * Math.min(1, Math.max(0, win.pull) / Math.max(45, sh.value * 0.35))

    SurfaceScrim {
        id: bodyScrim
        shape: win.notch ? "notch" : "glass"
        cornerRadius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
    }

    IslandClock {
        id: flyer
        z: 50
        visible: win.clockFlying
        now: win.now; size: Theme.tClock
        rounded: false; weight: Theme.wMedium
        color: Theme.clockInk
        transformOrigin: Item.TopLeft
    }

    readonly property real restWant: win.voxWords && restRow.compact ? Math.max(restRow.implicitWidth, Theme.cardW - 32) : restRow.implicitWidth
    Spring { id: rw; tier: body.restWant >= rw.value ? win.grow : win.shrink; epsilon: 0.3; target: body.restWant; Component.onCompleted: settle() }
    IslandRest {
        id: restRow
        bar: win
        clockHidden: win.clockFlying
        width: Math.max(0, rw.value)
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round((win.restH - height) / 2)
        opacity: Morph.restIn(Math.max(m.value, pv.value, mv.value, bv.value, nv.value, dv.value))
                 * Math.max(0, Math.min(1, (frame.height / Math.max(1, win.restH) - 0.5) / 0.4))
        enabled: opacity > 0.01
        visible: enabled || win.returning
    }

    Loader {
        id: voxWordsLoader
        active: win.voxWords || wv.value > 0.01
        x: Math.round((body.width - width) / 2)
        y: win.restH - Theme.s1
        width: item ? item.implicitWidth : 0
        height: item ? item.implicitHeight : 0
        opacity: win.reveal(wv.value, win.voxWords) * restRow.opacity
        visible: opacity > 0.01
        sourceComponent: DictationWords {}
    }

    Item {
        id: assistGlow
        readonly property var done: OllamaService.bgDone
        readonly property color tone: done ? (done.status === "done" ? Theme.green : Theme.red)
            : OllamaService.pendingRequest ? Theme.orange : Theme.accent
        anchors.horizontalCenter: parent.horizontalCenter
        y: win.restH - 3
        width: Math.max(0, body.width - 40)
        height: 2
        clip: true
        opacity: win.assistHere ? restRow.opacity : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: win.assistHere ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Rectangle {
            anchors.fill: parent
            radius: 1
            color: Qt.alpha(assistGlow.tone, assistGlow.done || OllamaService.pendingRequest ? 0.75 : 0.16)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
        Rectangle {
            visible: !assistGlow.done && !OllamaService.pendingRequest && !Theme.reduceMotion
            width: parent.width * 0.4
            height: parent.height
            radius: 1
            property real pos: 0
            x: -width + pos * (parent.width + width)
            NumberAnimation on pos {
                running: assistGlow.visible && !assistGlow.done && !OllamaService.pendingRequest && !Saver.locked && !Saver.screensOff && !Theme.reduceMotion
                from: 0; to: 1; duration: Theme.shimmerMs; loops: Animation.Infinite; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine
            }
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Theme.accent }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
    }

    Loader {
        id: glanceLoader
        enabled: win.grown || win.glanceDragging
        active: (win.grown && !win.hoverFull) || (m.value > 0.01 && fv.value < 0.99 && Settings.hoverView !== "full")
        x: Math.round((body.width - width) / 2)
        width: item ? Math.min(item.implicitWidth, win.maxWinW - 40) : Math.min(460, win.maxWinW - 40)
        height: item ? Math.min(item.implicitHeight, win.maxWinH - 40) : Theme.sp(52)
        readonly property real k: win.reveal(m.value, win.grown)
        readonly property real fitW: win.fitIn(width, height).w
        opacity: (win.grown || !win.hoverFull ? 1 : 0) * k * (win.glanceDragging || !win.grown ? 1 : win.fitIn(width, height).shown) * Math.max(0, 1 - fv.value * 2.5) * Math.max(0, 1 - Math.max(pv.value, mv.value) * 3)
        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        scale: win.grown || win.glanceDragging ? 0.92 + 0.08 * fitW : win.exitScale(width, height)
        transformOrigin: Item.Top
        visible: opacity > 0.01 || (win.glanceDragging && win.grown && !win.hoverFull)
        sourceComponent: IslandGlance { bar: win }
    }
    Loader {
        id: hoverLoader
        enabled: (win.grown && win.hoverFull) || win.glanceDragging
        active: (win.grown && win.hoverFull) || (m.value > 0.01 && fv.value > 0.01)
        focus: win.peekKeysHere
        width: item ? Math.min(item.implicitWidth, win.maxWinW - 40) : Math.min(720, win.maxWinW - 40)
        height: item ? Math.min(item.implicitHeight, win.maxWinH - 40) : Theme.sp(148)
        x: Math.round((body.width - width) / 2)
        readonly property real k: win.reveal(Math.min(m.value, fv.value), win.grown && win.hoverFull)
        readonly property bool arriving: win.grown && win.hoverFull
        opacity: k * (win.glanceDragging || !arriving ? 1 : win.fitIn(width, height).shown) * Math.max(0, 1 - Math.max(pv.value, mv.value) * 3)
        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        scale: arriving || win.glanceDragging ? 0.92 + 0.08 * win.fitIn(width, height).w : win.exitScale(width, height)
        transformOrigin: Item.Top
        visible: opacity > 0.01 || (win.glanceDragging && win.grown && win.hoverFull)
        onLoaded: if (win.peekKeysHere && item) Qt.callLater(() => { if (win.peekKeysHere && hoverLoader.item) hoverLoader.item.focusFirst(); })
        sourceComponent: IslandHover { bar: win }
    }

    Loader {
        id: alertLoader
        enabled: win.bannerHere
        active: win.bannerHere || bv.value > 0.01
        x: Math.round((body.width - Theme.cardW) / 2)
        readonly property real k: win.reveal(bv.value, win.bannerHere)
        opacity: k * (win.bannerHere ? win.fitIn(Theme.cardW, win.bannerH).shown : 1) * Math.max(0, 1 - Math.max(m.value, pv.value, mv.value) * 3)
        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        scale: Theme.reduceMotion ? 1 : win.bannerHere ? 0.94 + 0.06 * win.fitIn(Theme.cardW, win.bannerH).w : win.exitScale(Theme.cardW, win.bannerH)
        transformOrigin: Item.Top
        visible: opacity > 0.01
        property var keep: null
        sourceComponent: AlertBanner { alert: Alerts.banner || alertLoader.keep; bar: win }
        Connections { target: Alerts; function onBannerChanged() { if (Alerts.banner) alertLoader.keep = Alerts.banner; } }
    }

    Loader {
        id: peekLoader
        enabled: win.peekHere
        active: win.peekHere || nv.value > 0.01
        x: Math.round((body.width - Math.min(Theme.cardW, body.width)) / 2)
        width: Math.min(Theme.cardW, Math.max(body.width, 1))
        height: body.height
        readonly property real k: win.reveal(nv.value, win.peekHere)
        readonly property real fit: Math.min(1, body.width / Theme.cardW)
        opacity: k * (win.peekHere ? win.fitIn(Theme.cardW, win.peekH).shown : 1) * Math.max(0, 1 - Math.max(m.value, pv.value, mv.value, bv.value) * 3)
        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        scale: (0.92 + 0.08 * fit) * (win.peekHere ? 1 : win.exitScale(width, win.peekH))
        transformOrigin: Item.Top
        visible: opacity > 0.01 && body.width > 120
        property var keep: null
        readonly property var shown: Notifs.peek || keep
        sourceComponent: shown && shown.call ? callCard : peekCard
        Component { id: peekCard; NotifPeek { item: peekLoader.shown; bar: win } }
        Component { id: callCard; CallCard { item: peekLoader.shown } }
        Connections { target: Notifs; function onPeekChanged() { if (Notifs.peek) peekLoader.keep = Notifs.peek; } }
    }

    Loader {
        id: deviceLoader
        enabled: win.deviceHere
        active: win.deviceHere || dv.value > 0.01
        readonly property real cardW: alarmKind ? Theme.cardW : powerKind && item ? Math.min(win.maxWinW - 40, item.implicitWidth) : Theme.cardWNarrow
        x: Math.round((body.width - cardW) / 2)
        readonly property real k: win.reveal(dv.value, win.deviceHere)
        readonly property real lift: win.deviceHere ? Math.max(0, win.pull) : 0
        opacity: k * (win.deviceHere ? win.fitIn(cardW, win.cardH - lift).shown : 1) * Math.max(0, 1 - lift / Math.max(1, win.cardH)) * Math.max(0, 1 - Math.max(m.value, pv.value, mv.value, bv.value, nv.value) * 3)
        transform: Translate { y: -deviceLoader.lift }
        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        scale: Theme.reduceMotion ? 1 : win.deviceHere ? 0.94 + 0.06 * win.fitIn(cardW, win.cardH).w : win.exitScale(cardW, win.cardH)
        transformOrigin: Item.Top
        visible: opacity > 0.01
        property var keep: null
        readonly property bool alarmKind: { const c = Moments.card || keep; return !!c && ["alarm", "reminder", "timer", "meeting", "output", "update"].indexOf(c.kind || "") >= 0; }
        readonly property bool outputKind: { const c = Moments.card || keep; return !!c && c.kind === "output"; }
        readonly property bool powerKind: { const c = Moments.card || keep; return !!c && c.key === "power"; }
        sourceComponent: outputKind ? outputComp : alarmKind ? alarmComp : powerKind ? powerComp : deviceComp
        Component { id: deviceComp; DeviceCard { item: Moments.card || deviceLoader.keep; bar: win } }
        Component { id: alarmComp; AlarmCard { item: Moments.card || deviceLoader.keep; bar: win } }
        Component { id: powerComp; PowerCard { item: Moments.card || deviceLoader.keep; bar: win; reveal: deviceLoader.opacity } }
        Component { id: outputComp; OutputCard { item: Moments.card || deviceLoader.keep; bar: win; reveal: deviceLoader.k } }
        Connections { target: Moments; function onCardChanged() { if (Moments.card) deviceLoader.keep = Moments.card; } }
    }

    ShaderEffectSource {
        id: panelGhost
        x: Math.round((body.width - width) / 2)
        sourceItem: panelLoader
        live: false
        hideSource: false
        property real show: 0
        property string pending: ""
        opacity: Math.max(0.002, show)
        visible: win.panelHere || show > 0
        NumberAnimation on show { id: ghostOut; running: false; to: 0; duration: Theme.quickMs - 10; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        onScheduledUpdateCompleted: win.swapNow()
    }
    FocusScope {
        id: panelScope
        width: win.panelSize.width
        height: win.panelSize.height
        x: Math.round((body.width - width) / 2)
        focus: win.panelHere
        Accessible.role: Accessible.Pane
        Accessible.name: Island.titleOf(win.shownPanel)
        readonly property bool leaving: !win.panelHere
        enabled: !leaving
        readonly property real k: !leaving ? Math.max(0, Math.min(1, (pv.value - 0.5) / 0.4)) : PanelSwipe.exitReveal(pv.value)
        readonly property var fit: Morph.panelFit(win.fitIn(width, height), win.shownPanel, win.fitPanel)
        readonly property real fitShown: win.fitIn(width, height).shown
        onFitShownChanged: win.settleFit()
        opacity: leaving ? k : k * (win.panelTracking ? 1 : fit.shown)
        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        readonly property real dragK: win.panelTracking && win.pull > 0 ? Math.min(1, win.pull / Math.max(1, height)) : 0
        scale: Theme.reduceMotion ? 1 : (leaving ? Math.min(0.95 + 0.05 * k, win.exitScale(width, height)) : 0.96 + 0.04 * k * Math.min(1, fit.w)) * (1 - 0.03 * dragK)
        transformOrigin: Item.Top
        visible: win.panelHere || opacity > 0.05
        transform: Translate { y: Theme.reduceMotion ? 0 : (panelScope.leaving ? 0 : -8) * (1 - panelScope.k) - (!panelScope.leaving && win.pull > 0 ? win.pull : 0) }
        layer.enabled: !Theme.reduceMotion && !win.keyed && panelScope.k > 0.001 && panelScope.k < 0.995
        layer.smooth: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 24
            blur: Math.pow(1 - panelScope.k, 1.5) * 0.7
            autoPaddingEnabled: false
        }
        Keys.forwardTo: [win.panelKeys]
        readonly property alias sheet: panelSheet
        property PanelKeys keys: PanelKeys { scope: panelScope; surface: panelLoader.item; onSheetAsked: panelSheet.ask() }
        Connections {
            target: panelScope.Window.window
            enabled: win.panelHere
            function onActiveFocusItemChanged() {
                const it = panelScope.Window.window ? panelScope.Window.window.activeFocusItem : null;
                panelScope.keys.reveal(it);
            }
        }

        Item {
            id: backStrip
            visible: win.shownCanBack || win.sectioned
            width: parent.width; height: win.backH
            SectionChips {
                id: secRow
                visible: win.sectioned
                anchors { right: panelCloseBtn.left; rightMargin: Theme.s1 }
                y: 10
                model: win.sections.map(s => Object.assign({}, s, s.id === "notifications" ? { badge: Notifs.unread } : s.id === "agents" ? { badge: Agents.needN, badgeWord: Agents.needN === 1 ? "needs you" : "need you", tone: Theme.orange } : {}))
                current: win.shownPanel
                onPicked: id => Island.switchTo(id)
            }
            Row {
                id: headRow
                readonly property real room: Math.max(0, (stripPower.visible ? stripPower.x : secRow.x) - Theme.s3 - x)
                visible: !win.shownCanBack && win.sectioned
                x: Theme.s4; y: 10
                height: secRow.height
                spacing: 6
                Label {
                    id: headTitle
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, headRow.room)
                    elide: Text.ElideRight
                    text: Island.titleOf(win.shownPanel)
                    size: Theme.tBody; weight: Theme.wSemibold
                    color: Theme.textSecondary
                }
                readonly property real wants: headTitle.implicitWidth + (headMeta.meta !== "" ? spacing + wholeMeta.advanceWidth : 0)
                Label {
                    id: headMeta
                    readonly property string meta: panelLoader.item && panelLoader.item.headerMeta !== undefined ? panelLoader.item.headerMeta : ""
                    readonly property real room: headRow.room - headTitle.width - headRow.spacing
                    readonly property string fits: wholeMeta.advanceWidth <= room ? meta : firstMeta.advanceWidth <= room ? firstMeta.text.slice(3) : ""
                    visible: fits !== ""
                    width: Math.min(implicitWidth, room)
                    elide: Text.ElideRight
                    anchors.verticalCenter: parent.verticalCenter
                    text: "·  " + fits
                    TextMetrics { id: wholeMeta; font: headMeta.font; text: "·  " + headMeta.meta }
                    TextMetrics { id: firstMeta; font: headMeta.font; text: "·  " + headMeta.meta.split(" · ")[0] }
                    size: Theme.tFootnote; weight: Theme.wMedium
                    color: panelLoader.item && panelLoader.item.headerMetaTone !== undefined ? panelLoader.item.headerMetaTone : Theme.textTertiary
                    tabular: true
                }
            }
            Rectangle {
                id: backBtn
                visible: win.shownCanBack
                x: 10; y: 10
                height: Theme.sp(24); radius: Theme.r2
                width: backRow.implicitWidth + 18
                color: backArea.containsMouse ? Theme.wash(2) : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                activeFocusOnTab: true
                FocusRing {}
                Row {
                    id: backRow
                    anchors.centerIn: parent
                    spacing: 4
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "caret-left"; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.shownBackLabel
                        size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textSecondary
                    }
                }
                MouseArea { id: backArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.backByPointer() }
                Accessible.role: Accessible.Button
                Accessible.name: "Back to " + win.shownBackLabel
                Accessible.onPressAction: Island.back()
            }
            PowerModePill {
                id: stripPower
                readonly property bool wanted: win.sectioned && !win.shownCanBack && !!panelLoader.item && panelLoader.item.headerPower === true
                visible: wanted && PowerMode.label !== "" && x >= headRow.x + headRow.wants + Theme.s3
                anchors { right: secRow.left; rightMargin: Theme.s2; verticalCenter: secRow.verticalCenter }
            }
            Ui.Button {
                id: panelCloseBtn
                anchors { right: parent.right; rightMargin: Theme.s2 }
                y: secRow.y + (secRow.height - height) / 2
                kind: "quiet"
                icon: "x"
                label: "Close " + Island.titleOf(win.shownPanel)
                onClicked: Island.close()
            }
        }
        Loader {
            id: panelLoader
            property real swapIn: 1
            opacity: swapIn
            scale: Theme.reduceMotion ? 1 : 0.985 + 0.015 * swapIn
            transformOrigin: Item.Top
            SequentialAnimation {
                id: panelIn
                PropertyAction { target: panelLoader; property: "swapIn"; value: 0 }
                PauseAnimation { duration: Theme.handoffMs }
                NumberAnimation { target: panelLoader; property: "swapIn"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            }
            y: win.backH
            width: panelScope.width
            height: panelScope.height - win.backH
            active: (win.panelHere && win.shownPanel === Island.panel) || pv.value > 0.01
            focus: true
            onStatusChanged: if (status === Loader.Error && win.panelHere) { console.warn("island: the " + win.shownPanel + " panel didn't build; closing it"); Island.close(); }
            sourceComponent: ({ calendar: calendarPanel, power: powerPanel, launcher: launcherPanel, settings: settingsPanel, system: systemPanel, theme: themePanel, keys: keysPanel, switcher: switcherPanel, live: livePanel, updates: updatesPanel, media: mediaPanel, timer: timerPanel, agents: agentsPanel, usage: usagePanel, read: readPanel, cleanup: cleanupPanel, notifications: centerPanel, controls: centerPanel, welcome: welcomePanel, meeting: meetingPanel, dictation: dictationPanel, commands: commandsPanel, kura: kuraPanel, desktops: desktopsPanel })[win.shownPanel] || null
            onLoaded: panelLoader.focus = true
            Binding {
                target: panelLoader.item
                property: "inStrip"
                value: win.sectioned && !win.shownCanBack
                when: win.panelHere && panelLoader.item?.inStrip !== undefined
                restoreMode: Binding.RestoreNone
            }
        }
        PanelSheet {
            id: panelSheet
            keys: panelScope.keys
            title: Island.titleOf(win.shownPanel) + " keys"
            corner: Theme.r4
        }
        PanelEdgeSwipe {
            z: -1
            bar: win
            enabled: win.panelHere
            width: parent.width
            height: Math.max(win.backH, 36)
        }
        PanelEdgeSwipe {
            z: -1
            bar: win
            enabled: win.panelHere
            y: parent.height - height
            width: parent.width
            height: 36
        }
        PointHandler {
            acceptedButtons: Qt.AllButtons
            onActiveChanged: if (active && Island.previewing) Island.previewing = false
        }
        TapHandler {
            acceptedButtons: Qt.RightButton | Qt.BackButton
            onTapped: win.backByPointer()
        }
    }
    FocusScope {
        id: notchMenuScope
        width: win.menuSize.width
        height: win.menuSize.height
        x: Math.round((body.width - width) / 2)
        focus: win.notchMenuOpen && !win.panelHere
        Accessible.role: Accessible.PopupMenu
        Accessible.name: "Island menu"
        readonly property bool leaving: !win.notchMenuOpen
        enabled: !leaving
        readonly property real k: !leaving ? win.reveal(mv.value, true) : PanelSwipe.exitReveal(mv.value)
        opacity: leaving ? k : k * (win.menuTracking ? 1 : win.fitIn(width, height).shown) * Math.max(0, 1 - pv.value * 3)
        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        readonly property real dragK: win.menuTracking && win.pull > 0 ? Math.min(1, win.pull / Math.max(1, height)) : 0
        scale: Theme.reduceMotion ? 1 : (leaving ? Math.min(0.95 + 0.05 * k, win.exitScale(width, height)) : 0.96 + 0.04 * k * Math.min(1, win.fitIn(width, height).w)) * (1 - 0.03 * dragK)
        transformOrigin: Item.Top
        visible: win.notchMenuOpen || opacity > 0.05
        transform: Translate { y: Theme.reduceMotion ? 0 : (notchMenuScope.leaving ? 0 : -6) * (1 - notchMenuScope.k) - (!notchMenuScope.leaving && win.pull > 0 ? win.pull : 0) }
        Loader {
            id: notchMenuLoader
            anchors.fill: parent
            active: win.notchMenuOpen || mv.value > 0.01
            focus: true
            onLoaded: if (win.notchMenuOpen && item) item.forceActiveFocus()
            sourceComponent: NotchMenu {
                screenName: win.screenName
                hiddenCount: win.splitHiddenCount
                hiddenItems: split.hiddenItemsAll
                onShowHidden: win.restoreSplit()
                onShowOneHidden: key => split.restoreOne(key)
                onClosed: Island.closeNotchMenu()
            }
        }
    }
    Item {
        id: panelGrabber
        z: 90
        visible: (win.panelHere || win.notchMenuOpen) && body.height >= win.restH + height
        anchors.horizontalCenter: parent.horizontalCenter
        y: body.height - height
        width: Math.min(body.width - 40, 180)
        height: Theme.s5
        Accessible.role: Accessible.Button
        Accessible.name: win.notchMenuOpen ? "Close island menu" : "Close panel"
        Accessible.onPressAction: win.notchMenuOpen ? Island.closeNotchMenu() : Island.close()
        MouseArea {
            id: panelGrabArea
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            readonly property Fling fling: Fling {}
            property real pressY: 0
            property bool dragging: false
            onPressed: mouse => {
                pressY = mapToItem(win.contentItem, mouse.x, mouse.y).y;
                dragging = false;
                fling.reset();
                fling.add(0, 0);
            }
            onPositionChanged: mouse => {
                if (!pressed) return;
                const dy = mapToItem(win.contentItem, mouse.x, mouse.y).y - pressY;
                if (!dragging && Math.abs(dy) < 4) return;
                dragging = true;
                fling.add(0, dy);
                if (win.panelHere) win.panelPull(-dy);
                else if (win.notchMenuOpen) win.menuPull(-dy);
            }
            onReleased: {
                const was = dragging;
                dragging = false;
                if (was) {
                    if (win.panelHere) win.panelLet(fling.vy());
                    else if (win.notchMenuOpen) win.menuLet(fling.vy());
                }
            }
            onCanceled: {
                const was = dragging;
                dragging = false;
                if (was) {
                    win.resetPanelDrag();
                    win.resetMenuDrag();
                }
            }
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - height - Theme.s1 - 2
            width: 32; height: 3; radius: height / 2
            color: panelGrabArea.dragging || panelGrabArea.containsMouse ? Theme.edge(4) : Theme.edge(1)
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        }
    }
    Component { id: calendarPanel; CalendarPanel {} }
    Component { id: powerPanel; PowerPanel {} }
    Component { id: launcherPanel; LauncherPanel {} }
    Component { id: settingsPanel; SettingsPanel {} }
    Component { id: systemPanel; SystemPanel {} }
    Component { id: themePanel; ThemePanel {} }
    Component { id: keysPanel; KeysPanel {} }
    Component { id: livePanel; LivePanel {} }
    Component { id: switcherPanel; SwitcherPanel {} }
    Component { id: updatesPanel; UpdatesPanel {} }
    Component { id: mediaPanel; MediaPanel {} }
    Component { id: timerPanel; TimerPanel {} }
    Component { id: cleanupPanel; CleanupPanel {} }
    Component { id: agentsPanel; AgentsPanel {} }
    Component { id: usagePanel; UsagePanel {} }
    Component { id: centerPanel; CenterPanel {} }
    Component { id: welcomePanel; WelcomePanel {} }
    Component { id: readPanel; ReadPanel {} }
    Component { id: meetingPanel; MeetingPanel {} }
    Component { id: dictationPanel; DictationPanel {} }
    Component { id: commandsPanel; Loader { focus: true; source: "CommandsPanel.qml" } }
    Component { id: kuraPanel; KuraPanel {} }
    Component { id: desktopsPanel; DesktopsPanel {} }
}
