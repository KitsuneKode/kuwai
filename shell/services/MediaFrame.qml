pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import "mediaFrame.mjs" as Logic

Singleton {
    id: root

    readonly property var player: Media.staged ? null : Media.active
    readonly property bool stopped: !!player && player.playbackState === MprisPlaybackState.Stopped
    readonly property string key: Logic.trackKey(player, stopped)
    readonly property bool needsWindow: !!key && open && !Logic.hasArt(player) && failedKey !== key
    readonly property var window: needsWindow && settled && player ? Logic.sourceWindow(player, Hyprland.toplevels.values) : null
    readonly property string address: window ? Logic.windowAddress(window) : ""
    readonly property var gate: ({ locked: Saver.locked, screensOff: Saver.screensOff, saver: Saver.showing, sharing: Notifs.sharing, recording: Clipboard.recSince > 0 })
    readonly property bool open: Logic.allowed(gate)

    property bool settled: false
    property var still: null
    property string stillKey: ""
    property string stillAddress: ""
    property string failedKey: ""
    property var claimant: null
    property string claimKey: ""
    property string claimAddress: ""
    property int generation: 0
    property var attempted: new Set()

    readonly property bool wanted: Logic.wantsCapture({ key: key, settled: settled, gate: gate, player: player, window: window, stillKey: stillKey, failedKey: failedKey })
    readonly property string url: needsWindow && !!still && stillKey === key && !!address && stillAddress === address ? String(still.url) : ""

    onKeyChanged: {
        settled = false;
        if (stillKey !== key) drop();
        failedKey = "";
        attempted.clear();
        release(claimant);
        if (key) settle.restart();
        else settle.stop();
    }
    Component.onCompleted: if (key) settle.restart()
    onNeedsWindowChanged: if (needsWindow && settled) Hyprland.refreshToplevels()
    onAddressChanged: {
        if (still && stillAddress !== address) drop();
        if (claimant && claimAddress !== address) release(claimant);
    }

    function drop() { still = null; stillAddress = ""; stillKey = ""; }
    function size(w, h) { return Logic.stillSize(w, h); }
    function claim(item) {
        if (!item) return false;
        if (claimant) return claimant === item;
        if (!wanted || !address || attempted.has(address)) return false;
        claimKey = key;
        claimAddress = address;
        claimant = item;
        giveUp.restart();
        return true;
    }
    function begin(item) {
        if (claimant !== item || !wanted || !address || claimAddress !== address || claimKey !== key || attempted.has(address)) return false;
        attempted.add(address);
        generation++;
        return true;
    }
    function release(item) {
        if (!item || claimant !== item) return;
        giveUp.stop();
        claimKey = "";
        claimAddress = "";
        claimant = null;
    }
    function store(item, result) {
        if (!item || claimant !== item) return;
        const fits = Logic.stillFits({ key: claimKey, address: claimAddress }, { key: key, address: address }) && open && !Logic.privateWindow(window);
        if (!fits) { release(item); return; }
        if (!result || !result.url) { fail(item); return; }
        stillAddress = claimAddress;
        still = result;
        stillKey = key;
        release(item);
    }
    function fail(item) {
        if (!item || claimant !== item) return;
        failedKey = claimKey;
        release(item);
    }

    Timer {
        id: settle; interval: Logic.SETTLE_MS
        onTriggered: {
            if (root.needsWindow) Hyprland.refreshToplevels();
            root.settled = true;
        }
    }
    Timer { id: giveUp; interval: Logic.GIVE_UP_MS; onTriggered: root.fail(root.claimant) }
}
