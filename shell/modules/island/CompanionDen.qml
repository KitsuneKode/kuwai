import QtQuick
import Quickshell.Hyprland
import qs.config
import qs.services
import "../../services/companionReactions.mjs" as M

Item {
    id: den
    required property var win
    readonly property var frame: win.frame
    readonly property real under: win.restH / 34
    readonly property real unit: place === "strip" ? M.stripUnit(floor) : under
    readonly property bool called: Companion.cue !== null && Companion.screen === win.screenName
    readonly property bool busy: M.busy({
        panelHere: win.panelHere,
        notchMenuOpen: win.notchMenuOpen,
        cardHere: win.cardHere,
        grown: win.grown,
        hoverCard: !!win.split.hoverCardItem,
        voxWords: win.voxWords,
        voxSat: win.voxSat.out,
        recSat: win.recSat.out,
        dropShelf: win.dropShelf.visible,
        outNow: win.outNow,
        authShowing: Island.authShowing,
        actConfirm: !!ActConfirm.prompt
    })
    property string place: ""
    readonly property real mid: frame.x + frame.width / 2
    readonly property real edge: {
        let far = frame.x + frame.width;
        for (const p of win.split.pills) if (p && p.out && p.visible) far = Math.max(far, p.x + p.width);
        return far;
    }
    readonly property real anchorX: place === "strip" ? M.besideX(edge, unit) : mid
    readonly property real lip: place === "strip" ? 0 : frame.y + frame.height
    readonly property real floor: win.exclusiveZone
    readonly property int toward: {
        const pill = win.split.pillOf("agents");
        return pill && pill.out && pill.visible ? (pill.x + pill.width / 2 < anchorX ? -1 : 1) : 0;
    }

    function windows() {
        const ws = win.monitor ? win.monitor.activeWorkspace : null;
        if (!ws || !Hyprland.monitors.values.length) return null;
        const ox = win.modelData.x + (win.screenW - win.width) / 2, oy = win.modelData.y;
        return Hyprland.toplevels.values.filter(t => t.workspace === ws).map(t => {
            const o = t.lastIpcObject || {};
            return o.at && o.size ? { x: o.at[0] - ox, y: o.at[1] - oy, w: o.size[0], h: o.size[1] } : { x: 0, y: 0, w: win.width, h: win.height };
        });
    }
    function seatNow() {
        return M.seat({ lip: frame.y + frame.height, mid: mid, edge: edge, wide: win.width, high: win.height,
            stripH: floor, unit: under, windows: windows() });
    }
    function answer() {
        if (called) begin();
        else if (stage.item) stage.item.exit();
        else if (stage.active) stage.active = false;
    }
    function begin() {
        if (!called) return;
        if (busy) { Companion.refuse("busy"); return; }
        if (Companion.staged && Companion.staged.place) {
            place = Companion.staged.place;
            Companion.activePlace = place;
            if (stage.active) stage.item.enter(Companion.cue);
            else stage.active = true;
            return;
        }
        if (stage.active) {
            stage.item.enter(Companion.cue);
            if (Hyprland.monitors.values.length) Hyprland.refreshToplevels();
            look.restart();
            return;
        }
        if (Hyprland.monitors.values.length) Hyprland.refreshToplevels();
        look.restart();
    }
    function check() {
        if (!called || (Companion.staged && Companion.staged.place)) return;
        if (busy) { Companion.refuse("busy"); return; }
        const at = seatNow();
        if (!at || (stage.active && at !== place)) {
            if (stage.active) {
                stage.active = false;
                Companion.activePlace = "";
            }
            Companion.refuse("no room");
            return;
        }
        if (stage.active) return;
        place = at;
        Companion.activePlace = place;
        stage.active = true;
    }
    property bool countedLook: false
    function syncLook() {
        const now = look.running;
        if (now === countedLook) return;
        countedLook = now;
        Companion.denLookTimers = Math.max(0, Companion.denLookTimers + (now ? 1 : -1));
    }
    Timer {
        id: look
        interval: Theme.durInstant
        onRunningChanged: den.syncLook()
        onTriggered: den.check()
    }
    Component.onDestruction: {
        if (countedLook) {
            countedLook = false;
            Companion.denLookTimers = Math.max(0, Companion.denLookTimers - 1);
        }
    }
    onCalledChanged: Qt.callLater(den.answer)
    onBusyChanged: if (busy && (called || stage.active)) {
        if (called) Companion.refuse("busy");
        stage.active = false;
        Companion.activePlace = "";
    }
    Connections {
        target: Companion
        function onSeqChanged() { Qt.callLater(den.answer); }
        function onBarredChanged() {
            if (M.atOnce(Companion.barred) && !Companion.staged) {
                stage.active = false;
                Companion.activePlace = "";
            }
        }
    }
    Connections {
        target: den.win
        function onScreenWsChanged() { if (den.called && !Companion.staged) Companion.drop(); }
        function onGrownChanged() { if (stage.active && den.busy) { stage.active = false; Companion.activePlace = ""; } }
    }
    Connections {
        target: stage.active && !Companion.staged ? Hyprland.toplevels : null
        function onValuesChanged() { Hyprland.refreshToplevels(); look.restart(); }
    }
    Connections {
        target: stage.active && !Companion.staged ? Hyprland : null
        function onRawEvent(e) {
            if (["openwindow", "closewindow", "movewindow", "movewindowv2", "changefloatingmode",
                 "fullscreen", "pin", "workspace", "workspacev2", "activewindow", "activewindowv2",
                 "togglegroup", "moveintogroup", "moveoutofgroup"].indexOf(e.name) >= 0) {
                Hyprland.refreshToplevels();
                look.restart();
            }
        }
    }
    Connections {
        target: stage.active && !Companion.staged ? Hyprland.activeToplevel : null
        function onLastIpcObjectChanged() { den.check(); }
    }
    Loader {
        id: stage
        active: false
        x: Math.round(den.anchorX) - width / 2
        y: den.lip - (den.place === "strip" ? 0 : 1)
        sourceComponent: CompanionStage {
            host: den
            onHome: {
                stage.active = false;
                Companion.activePlace = "";
            }
        }
        onLoaded: item.enter(Companion.cue)
    }
}
