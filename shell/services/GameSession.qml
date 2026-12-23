pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.config

Singleton {
    id: root

    property var game: ({})
    readonly property bool active: !!game.on
    readonly property bool playing: active && !Saver.away
    property bool opened: false
    readonly property bool boost: playing && PowerMode.daemonUp && !PowerMode.pinned && !UPower.onBattery
        && !Quickshell.env("KUWAI_SANDBOX_SESSION") && SessionState.values.gaming_services !== "off"
    property var allowed: []
    function here(name) { return active && game.screen === name; }
    function action(what) {
        const token = String(game.token || "");
        if (!/^[a-f0-9]+$/.test(token) || !["on", "off", "auto", "toggle", "quit"].includes(what)) return;
        Quickshell.execDetached(["hyprctl", "eval", 'kuwai.game("' + what + '","' + token + '")']);
    }
    function toggle() {
        if (game.token) action("toggle");
        else if (SessionState.values.mode === "gaming") Quickshell.execDetached(["hyprctl", "eval", "kuwai.mode_toggle('gaming')"]);
        else opened = !opened;
    }
    readonly property bool recording: clip.running
    property string clipToken: ""
    property string clipScreen: ""
    function capture(video) {
        if (!playing || !game.token || still.running) return;
        if (video && clip.running) { clip.running = false; return; }
        opened = false;
        clipToken = game.token;
        clipScreen = game.screen;
        still.video = video;
        still.restart();
    }
    Timer {
        id: still
        property bool video: false
        interval: Theme.enterMs
        onTriggered: {
            if (!root.playing || root.clipToken !== root.game.token || root.clipScreen !== root.game.screen || root.opened) return;
            if (video) {
                clip.command = ["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-game-capture", "clip", root.game.screen, root.game.token];
                clip.running = true;
            } else Apps.run([Paths.bin + "/kuwai-game-capture", "shot", root.game.screen, root.game.token]);
        }
    }
    Process { id: clip }
    onGameChanged: if (clipToken !== game.token || clipScreen !== game.screen || !game.on) clip.running = false
    onPlayingChanged: if (!playing) {
        clip.running = false;
        if (Saver.away) opened = false;
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const s = String(event.data || "");
            if (s === "kuwai-game-bar") {
                if (!Saver.away) root.opened = !root.opened;
                return;
            }
            if (!s.startsWith("kuwai-game:")) return;
            try {
                const next = JSON.parse(s.slice("kuwai-game:".length));
                if (root.game.token !== next.token || root.game.screen !== next.screen) root.opened = false;
                root.game = next;
            } catch (_) { root.game = {}; root.opened = false; }
        }
    }
    Process {
        command: ["hyprctl", "eval", "kuwai.game()"]
        running: true
    }
    FileView {
        path: Paths.stateHome + "/kuwai/game-allow"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.allowed = text().split("\n").map(s => s.trim().toLowerCase()).filter(Boolean)
        onLoadFailed: root.allowed = []
    }
    Process {
        command: ["setpriv", "--pdeathsig", "TERM", "--", "powerprofilesctl", "launch", "--profile", "performance",
                  "--appid", "kuwai", "--reason", "Game in front", "setpriv", "--pdeathsig", "KILL", "--", "sleep", "infinity"]
        running: root.boost
    }
}
