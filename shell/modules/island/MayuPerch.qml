import QtQuick
import Quickshell.Hyprland
import qs.config
import qs.services
import "../../components/mayu.mjs" as M
import "../../components/mayuShape.mjs" as Shapes

Item {
    id: perch
    required property var win
    readonly property var frame: win.frame
    readonly property real unit: win.restH / (M.STRIP_THREAD + Shapes.TALL + 1)
    readonly property bool called: Mayu.cue !== null && Mayu.screen === win.screenName
    readonly property bool busy: win.panelHere || win.notchMenuOpen || win.cardHere || win.voxWords || win.voxSat.out || win.recSat.out || win.dropShelf.visible || !win.outNow
    property string place: Mayu.staged ? Mayu.staged.place || "" : ""
    readonly property real mid: frame.x + frame.width / 2
    readonly property real edge: {
        let far = frame.x + frame.width;
        for (const p of win.split.pills) if (p && p.out && p.visible) far = Math.max(far, p.x + p.width);
        return far;
    }
    readonly property real anchorX: place === "strip" ? M.besideX(edge, unit) : M.hangX(mid, frame.width / 2, unit)
    readonly property real lip: place === "strip" ? 0 : frame.y + frame.height
    readonly property real floor: win.exclusiveZone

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
        return M.seat({ lip: frame.y + frame.height, mid: mid, half: frame.width / 2, edge: edge, wide: win.width,
            stripH: floor, strip: floor > 0, unit: unit, windows: windows() });
    }
    function begin() {
        if (!called) return;
        if (busy) { Mayu.refuse("busy"); return; }
        if (stage.active) { stage.item.enter(Mayu.cue); return; }
        if (Mayu.staged && place) { stage.active = true; return; }
        if (Hyprland.monitors.values.length) Hyprland.refreshToplevels();
        look.restart();
    }
    function check() {
        if (!called || (Mayu.staged && place)) return;
        const at = seatNow();
        if (!at || (stage.active && at !== place)) { Mayu.refuse("no room"); return; }
        if (stage.active) return;
        place = at;
        stage.active = true;
    }
    Timer { id: look; interval: Theme.durInstant; onTriggered: perch.check() }
    onCalledChanged: { if (called) begin(); else if (stage.item) stage.item.exit(); }
    onBusyChanged: if (busy && called) Mayu.refuse("busy")
    Connections {
        target: Mayu
        function onSeqChanged() { Qt.callLater(perch.begin); }
        function onBarredChanged() { if (M.atOnce(Mayu.barred)) stage.active = false; }
    }
    Connections {
        target: perch.win
        function onHoveredChanged() { if (perch.win.hovered) Mayu.hovered(perch.win.screenName); }
        function onScreenWsChanged() { if (perch.called) Mayu.drop(); }
        function onGrownChanged() { if (stage.active) look.restart(); }
    }
    Connections {
        target: stage.active ? Hyprland.toplevels : null
        function onValuesChanged() { Hyprland.refreshToplevels(); look.restart(); }
    }
    Loader {
        id: stage
        active: false
        sourceComponent: MayuStage { perch: perch; onLeft: stage.active = false }
        onLoaded: item.enter(Mayu.cue)
    }
}
