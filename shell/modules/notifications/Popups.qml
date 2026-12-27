// Notification toasts, stacked Sonner-style in the top-right corner under
// the bar.
//
//   collapsed   the newest toast in front; up to two more peek out below it,
//               each 14px lower and 5% smaller, cut to the front one's height
//               with their content hidden; any beyond three wait invisibly
//   expanded    hovering (or touching) the stack fans the toasts out to their
//               own heights, 14px apart, buttons shown, and pauses their clocks;
//               one that arrives meanwhile waits below, nothing moves
//
// A toast stays on the monitor it came up on while it shows. Positions are
// worked out here; each card springs to its own.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components.ui
import "toastLanes.mjs" as Lanes
import "../../services/notchKeys.mjs" as NK
import "../../services/fullscreenState.mjs" as FilmState

Scope {
    id: root

    property var stack: []
    readonly property var asked: Notifs.popups
    readonly property bool holding: hovered || interacting || pinnedOpen || !!engaged
    function lay() { stack = Lanes.arrange(stack, asked, holding); }
    onAskedChanged: lay()
    onHoldingChanged: Qt.callLater(lay)
    readonly property var live: stack.filter(i => !i.leaving && !i.flung)

    property string hoveredOn: ""
    readonly property bool hovered: hoveredOn !== ""
    property bool interacting: false
    property int typing: 0
    property string typingOn: ""
    readonly property bool pinnedOpen: Notifs.toastsPinned
    property int focusedIdx: 0
    property Item keyCard: null
    onPinnedOpenChanged: if (pinnedOpen) focusedIdx = 0
    // One toast engaged (tap to preview actions); pauses auto-dismiss like hover.
    property var engaged: null
    onEngagedChanged: if (!engaged && !hovered) interacting = false
    onLiveChanged: {
        if (engaged && live.indexOf(engaged) < 0) engaged = null;
        if (!live.length) Notifs.toastsPinned = false;
    }
    onKeyLiveChanged: if (keyLive.length && focusedIdx >= keyLive.length) focusedIdx = keyLive.length - 1
    readonly property var screenNames: Screens.usable
    onScreenNamesChanged: placeAll(Screens.focusedName)
    function laneOf(name) { return Lanes.laneOf(stack, name, Screens.focusedName, screenNames); }
    readonly property string keyScreen: Lanes.keyScreen(stack, Screens.focusedName, screenNames)
    readonly property var keyLive: laneOf(keyScreen).filter(i => !i.leaving && !i.flung)

    Binding { target: Notifs; property: "held"; value: root.holding }
    // Where the center morphs out of; frozen while it's open.
    Binding {
        target: Notifs
        property: "frontToast"
        when: !Notifs.centerOpen
        value: root.live.length ? { screen: Lanes.laneScreen(root.live[0].screen, Screens.focusedName, root.screenNames), height: root.live[0].cardHeight } : null
        restoreMode: Binding.RestoreNone
    }

    // ── Which screen ─────────────────────────────────────────────────────
    // A new toast goes to the focused screen, asked of Hyprland first (≤150 ms):
    // shown at once it flashed on the previous screen. One already showing
    // keeps its screen until it leaves.
    property bool placing: false
    function placeAll(name) {
        for (const i of stack) {
            const next = Screens.place(i.screen || name);
            if (next === i.screen) continue;
            if (i === root.engaged) { root.engaged = null; root.interacting = false; }
            i.screen = next;
        }
    }
    function place() {
        if (placing || Saver.sessionAway) return;
        placing = true;
        Screens.refresh(name => { root.placing = false; root.placeAll(name); });
    }
    onStackChanged: if (Lanes.unplaced(stack).length) place()
    Component.onCompleted: { lay(); if (Lanes.unplaced(stack).length) place(); }
    Connections {
        target: Notifs
        // The center takes over: fade the stack (fast exit), then quietly
        // retire what was on screen; it's all in the center's list anyway.
        function onListOpenChanged() {
            if (Notifs.listOpen && root.stack.length) { root.retiring = Notifs.centerScreen; fadeOut.restart(); }
        }
    }

    property string retiring: ""
    property real handoff: 1
    NumberAnimation {
        id: fadeOut; target: root; property: "handoff"; to: 0
        duration: Theme.springFast.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
        onFinished: {
            for (const i of root.laneOf(root.retiring)) Notifs.left(i);
            root.retiring = "";
            root.handoff = 1;
        }
    }
    readonly property bool active: !Saver.sessionAway && stack.length > 0

    IpcHandler {
        target: "toasts"
        // Fan the stack out from the keyboard (or a script) as if hovered.
        function expand(on: bool): void { Notifs.toastsPinned = on; }
        // Diagnostics: where each stack is and what Hyprland says is focused.
        function where(): string {
            const m = Hyprland.focusedMonitor;
            return JSON.stringify({ lanes: root.screenNames.map(n => ({ screen: n, toasts: root.laneOf(n).length })), keys: root.keyScreen, focused: Screens.focusedName, quickshell: m ? m.name : null,
                                    ipc: Hyprland.monitors.values.filter(x => x.lastIpcObject && x.lastIpcObject.focused).map(x => x.name) });
        }
    }

    Variants {
        model: Quickshell.screens

        LazyLoader {
            id: slot
            required property ShellScreen modelData
            readonly property string name: modelData ? modelData.name : ""
            readonly property var stack: root.laneOf(name)
            readonly property bool here: stack.length > 0
            active: root.active && here && Screens.present(name) && (!Notifs.listOpen || Notifs.centerScreen !== name || fadeOut.running)
            onActiveChanged: if (!active) {
                if (root.hoveredOn === name) root.hoveredOn = "";
                if (root.keyCard && root.keyCard.lane && root.keyCard.lane.name === name) root.keyCard = null;
            }

            PanelWindow {
                id: win
                readonly property ShellScreen modelData: slot.modelData
                readonly property string name: slot.name
                readonly property bool typingHere: root.typing > 0 && root.typingOn === name
                readonly property var stack: overFilm && !typingHere && !(root.pinnedOpen && keys) ? slot.stack.filter(i => Notifs.fullscreenRankOk(i, true)) : slot.stack
                readonly property var live: stack.filter(i => !i.leaving && !i.flung)
                readonly property bool here: slot.here
                readonly property bool keys: name === root.keyScreen
                readonly property bool open: root.hoveredOn === name || root.interacting || root.pinnedOpen
                readonly property bool expanded: (root.hoveredOn === name || root.interacting || root.pinnedOpen) && live.length > 1
                readonly property int extra: expanded ? Math.max(0, live.length - Theme.stackVisible) : 0
                readonly property real reach: Lanes.flightReach(stack)
                property var met: []
                property bool guarded: false
                property bool rested: false
                property real guardedAt: 0
                function release(inside) {
                    if (!guarded) return;
                    guarded = false;
                    rested = inside;
                    Pointer.unwant();
                }
                onLiveChanged: {
                    const fresh = live.some(i => met.indexOf(i) < 0 && !i.from);
                    met = live;
                    if (!fresh || root.hoveredOn === name) return;
                    guardedAt = Date.now();
                    guardEnd.restart();
                    if (guarded) return;
                    guarded = true;
                    Pointer.want();
                    Pointer.sampleNow();
                }
                Component.onDestruction: release(false)
                readonly property var sizes: Lanes.heights(live, Theme.stackVisible, Theme.stackGap)
                readonly property real frontHeight: sizes.front
                function offsetOf(index) { return Lanes.offsetOf(live, index, Theme.stackGap); }
                readonly property var monitor: Hyprland.monitorFor(modelData)
                property var screenWs: monitor ? monitor.activeWorkspace : null
                readonly property bool overFilm: Island.filmWs(screenWs)
                readonly property bool allowOverFilm: FilmState.toastsAllowedOverFilm({ typing: typingHere, pinned: root.pinnedOpen && keys, ranksOk: live.map(i => Notifs.fullscreenRankOk(i, true)) })
                readonly property bool shown: FilmState.toastsShown({ film: overFilm, allowed: allowOverFilm })

                screen: modelData
                visible: shown

            anchors.top: true
            anchors.right: true
            margins.top: Theme.barGap
            margins.right: 4
            // Room for the cards, the close button's overhang and swipes,
            // which all happen inside the surface.
            implicitWidth: Theme.toastWidth + 72
            implicitHeight: Math.min(Theme.screenSize(modelData, "height", 980) - 80, 900)
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.namespace: "kuwai-notifs"
            WlrLayershell.layer: (overFilm && allowOverFilm) || win.typingHere || root.pinnedOpen ? WlrLayer.Overlay : WlrLayer.Top
            WlrLayershell.keyboardFocus: FilmState.toastsTakeKeys({ shown: win.shown && Screens.present(win.name), wants: win.typingHere || (root.pinnedOpen && win.keys) }) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            mask: Region { item: win.guarded ? null : hitArea }
            Timer { id: guardEnd; interval: Theme.toastGuardMs; onTriggered: win.release(true) }
            Connections {
                target: Pointer
                enabled: win.guarded
                function onTChanged() {
                    if (Pointer.t < win.guardedAt) return;
                    if (!Lanes.pointerOver({ x: Pointer.x, y: Pointer.y, right: win.modelData.x + Theme.screenSize(win.modelData, "width", 0), top: win.modelData.y,
                                              width: win.implicitWidth, height: win.margins.top + area.y + hitArea.height })) win.release(false);
                }
            }

            Item {
                id: area
                anchors.right: parent.right
                anchors.rightMargin: 12
                y: 12
                width: Theme.toastWidth
                height: Math.max(win.reach, (win.expanded ? win.sizes.expanded : win.sizes.collapsed) + (win.extra > 0 ? Theme.s2 + more.height : 0))
                opacity: win.name === root.retiring ? root.handoff : 1
                focus: root.pinnedOpen && win.keys && root.typing === 0
                Accessible.role: Accessible.List
                Accessible.name: "Notifications"
                function release() { Notifs.toastsPinned = false; }
                function run(c, target, count) {
                    if (c.cmd === "release") { release(); return; }
                    if (!target) return;
                    const card = root.keyCard && root.keyCard.item === target ? root.keyCard : null;
                    if (c.cmd === "walk") root.focusedIdx = NK.walk(root.focusedIdx, count, c.delta);
                    else if (c.cmd === "edge") root.focusedIdx = c.delta < 0 ? 0 : count - 1;
                    else if (c.cmd === "button") { if (card) card.stepButton(c.delta); }
                    else if (c.cmd === "primary") { if (card && card.pressButton()) return; release(); Notifs.runPrimary(target, "key"); }
                    else if (c.cmd === "preview") { release(); Notifs.readInIsland(target, "key"); }
                    else if (c.cmd === "action") { release(); Notifs.invokeAction(target, target.actions[c.index].id); }
                    else if (c.cmd === "reply") { if (card) card.beginReply(); }
                    else if (c.cmd === "copy") Notifs.copyItem(target);
                    else if (c.cmd === "snooze") Notifs.snoozeHour(target);
                    else if (c.cmd === "dismiss") Notifs.putAway(target);
                    else if (c.cmd === "clear-all") { Notifs.putAllAway(win.live); release(); }
                }
                Keys.onPressed: e => {
                    if (!root.pinnedOpen || root.typing > 0) return;
                    const count = Math.min(win.live.length, Theme.stackVisible);
                    const target = count > 0 ? win.live[Math.min(root.focusedIdx, count - 1)] : null;
                    const c = NK.cardKey(e.key, e.modifiers, { surface: "toast", actions: target ? Math.min(3, (target.actions || []).length) : 0, canReply: Notifs.canReply(target) });
                    if (c.cmd === "") return;
                    e.accepted = true;
                    run(c, target, count);
                }

                // Input region: the stack plus a little slack for the close
                // button and for the pointer crossing the gaps while expanded.
                Item {
                    id: hitArea
                    anchors.fill: parent
                    anchors.margins: -10
                }

                HoverHandler {
                    property point at
                    onHoveredChanged: {
                        if (hovered && win.rested) { at = point.position; return; }
                        win.rested = false;
                        root.hoveredOn = hovered ? win.name : root.hoveredOn === win.name ? "" : root.hoveredOn;
                    }
                    onPointChanged: {
                        if (!hovered || !win.rested || Math.abs(point.position.x - at.x) + Math.abs(point.position.y - at.y) < Theme.s1) return;
                        win.rested = false;
                        root.hoveredOn = win.name;
                    }
                }

                Repeater {
                    model: ScriptModel { values: win.stack }
                    NotifCard { stack: root; lane: win }
                }
                ActionPill {
                    id: more
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: win.sizes.expanded + Theme.s2
                    visible: win.extra > 0
                    text: win.extra + " more"
                    onClicked: Notifs.toggleCenter("notifications", "pointer", win.name)
                }
            }
        }
        }
    }
}
