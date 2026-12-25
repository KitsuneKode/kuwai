import QtQuick
import Quickshell.Hyprland
import qs.config
import qs.services
import "../../services/fox.mjs" as M

Item {
    id: den
    required property var win
    readonly property var frame: win.frame
    readonly property real under: win.restH / 34
    property real hoverX: 0
    property int lean: 0
    readonly property real unit: place === "strip" ? M.stripUnit(floor) : lean ? under * M.HELLO : under
    readonly property bool called: Fox.cue !== null && Fox.screen === win.screenName
    readonly property bool busy: win.panelHere || win.notchMenuOpen || win.cardHere || win.voxWords || win.voxSat.out || win.recSat.out || win.dropShelf.visible || !win.outNow
    property string place: Fox.staged ? Fox.staged.place || "" : ""
    readonly property real mid: frame.x + frame.width / 2
    readonly property real edge: {
        let far = frame.x + frame.width;
        for (const p of win.split.pills) if (p && p.out && p.visible) far = Math.max(far, p.x + p.width);
        return far;
    }
    readonly property real anchorX: place === "strip" ? M.besideX(edge, unit) : lean ? M.hangX(frame.x, frame.width, lean) : mid
    readonly property real lip: place === "strip" ? 0 : frame.y + frame.height
    readonly property real floor: win.exclusiveZone
    readonly property int toward: {
        const pill = win.split.pillOf("agents");
        return pill && pill.out && pill.visible ? pill.x + pill.width / 2 < anchorX ? -1 : 1 : 0;
    }

    function windows() {
        const ws = win.monitor ? win.monitor.activeWorkspace : null;
        if (!ws) return [];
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
    function answer() { if (called) begin(); else if (stage.item) stage.item.exit(); }
    function begin() {
        if (!called) return;
        if (busy) { Fox.refuse("busy"); return; }
        if (stage.active) { stage.item.enter(Fox.cue); return; }
        if (Fox.staged && place) { lean = Fox.cue.lean || 0; stage.active = true; return; }
        if (Fox.cue.lean) { check(); return; }
        if (Hyprland.monitors.values.length) Hyprland.refreshToplevels();
        look.restart();
    }
    function check() {
        if (!called || (Fox.staged && place)) return;
        if (Fox.cue.lean) {
            if (stage.active) return;
            place = "under";
            lean = Fox.cue.lean;
            stage.active = true;
            return;
        }
        const at = seatNow();
        if (!at || (stage.active && at !== place)) { Fox.refuse("no room"); return; }
        if (stage.active) return;
        place = at;
        lean = 0;
        stage.active = true;
    }
    Timer { id: look; interval: Theme.durInstant; onTriggered: den.check() }
    onCalledChanged: Qt.callLater(den.answer)
    onBusyChanged: if (busy && called) Fox.refuse("busy")
    Connections {
        target: Fox
        function onSeqChanged() { Qt.callLater(den.answer); }
        function onBarredChanged() { if (M.atOnce(Fox.barred)) stage.active = false; }
    }
    Connections {
        target: den.win
        function onHoveredChanged() { if (den.win.hovered) Fox.hovered(den.win.screenName, den.hoverX - den.frame.width / 2); else Fox.left(den.win.screenName); }
        function onScreenWsChanged() { if (den.called) Fox.drop(); }
        function onGrownChanged() { if (stage.active) look.restart(); }
    }
    Connections {
        target: stage.active ? Hyprland.toplevels : null
        function onValuesChanged() { Hyprland.refreshToplevels(); look.restart(); }
    }
    Loader {
        id: stage
        active: false
        x: Math.round(den.anchorX) - width / 2
        y: den.lip - (den.place === "strip" ? 0 : 1)
        sourceComponent: FoxStage { host: den; onHome: stage.active = false }
        onLoaded: item.enter(Fox.cue)
    }
}
