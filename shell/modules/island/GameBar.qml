import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Item {
    id: bar
    property var fixture: null
    readonly property var game: fixture || GameSession.game
    readonly property var output: fixture ? fixture.output : Outputs.dev(Outputs.inUse)
    readonly property real level: fixture ? fixture.level || 0 : Outputs.inUseVolume
    property var prefs: fixture || ({})
    property bool confirming: false
    property date now: new Date()
    readonly property bool ready: !!game.on
    readonly property bool candidate: !!game.token
    readonly property string battery: fixture ? fixture.battery || "" : Battery.present ? Battery.pct + "%" : ""
    implicitWidth: Theme.sp(Theme.panelS)
    implicitHeight: body.implicitHeight + Theme.s4 * 2

    function read(what) {
        if (fixture || editor.running) return;
        editor.command = [Paths.bin + "/kuwai-game", what, "--", game.app || "desktop"];
        editor.running = true;
    }
    function cycleOutput() {
        if (fixture || !Outputs.present.length) return;
        const next = (Outputs.present.findIndex(d => d.name === Outputs.inUse) + 1) % Outputs.present.length;
        Outputs.choose(Outputs.present[next].name);
    }
    Component.onCompleted: read("status")
    TickListener { every: "minute"; onTriggered: bar.now = new Date() }
    Process {
        id: editor
        stdout: StdioCollector {
            onStreamFinished: {
                try { bar.prefs = JSON.parse(text); } catch (_) { bar.prefs = { failed: true }; }
            }
        }
    }
    Timer { id: cancelQuit; interval: Theme.panelPollMs; onTriggered: bar.confirming = false }
    Column {
        id: body
        x: Theme.s4
        y: Theme.s4
        width: parent.width - Theme.s4 * 2
        spacing: Theme.s3
        Row {
            width: parent.width
            spacing: Theme.s2
            Icon { id: controller; name: "game-controller"; size: Theme.sp(Theme.tTitle2); color: bar.ready ? Theme.accentText : Theme.textSecondary; anchors.verticalCenter: parent.verticalCenter }
            Label {
                id: title
                width: parent.width - controller.width - time.width - closeButton.width - parent.spacing * 3
                anchors.verticalCenter: parent.verticalCenter
                size: Theme.tHeadline
                weight: Theme.wSemibold
                text: bar.ready ? "Game mode" : "Game bar"
            }
            Label {
                id: time
                anchors.verticalCenter: parent.verticalCenter
                tabular: true
                text: Qt.formatTime(bar.now, "hh:mm") + (bar.battery ? "  ·  " + bar.battery : "")
                color: Theme.textSecondary
            }
            Ui.Button { id: closeButton; kind: "quiet"; icon: "x"; label: "Close game bar"; onClicked: GameSession.opened = false }
        }
        Label {
            width: parent.width
            color: Theme.textSecondary
            wrapMode: Text.Wrap
            text: bar.candidate ? bar.game.app + "  ·  " + bar.game.screen : "Open a game or go fullscreen to set a game preference."
            maximumLineCount: 2
            elide: Text.ElideRight
            HoverHandler { id: appHover }
            Tip { text: parent.text; shown: appHover.hovered && parent.truncated }
        }
        Ui.Button {
            visible: !bar.candidate && !!bar.prefs.steam
            text: "Steam Big Picture"
            onClicked: { GameSession.opened = false; Apps.run(["steam", "-gamepadui"]); }
        }
        Row {
            visible: bar.candidate
            spacing: Theme.s2
            Ui.Button { text: bar.ready ? "Turn off" : "Turn on"; onClicked: GameSession.action("toggle") }
            Ui.Button { text: bar.game.choice === "auto" ? "Automatic" : "Use automatic"; enabled: bar.game.choice !== "auto"; kind: "quiet"; onClicked: GameSession.action("auto") }
        }
        Row {
            width: parent.width
            spacing: Theme.s2
            Ui.Button {
                width: parent.width - minus.width - plus.width - volume.width - parent.spacing * 3
                text: bar.output ? bar.output.title : "No sound output"
                label: text
                elideText: true
                enabled: !!bar.output
                onClicked: bar.cycleOutput()
            }
            Ui.Button { id: minus; kind: "quiet"; icon: "minus"; label: "Volume down"; enabled: !!bar.output; onClicked: Outputs.setVolume(Outputs.inUse, bar.level - 0.05) }
            Label {
                id: volume
                width: Theme.sp(58)
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                tabular: true
                text: !bar.output || bar.level < 0 ? "—" : bar.output.muted ? "Muted" : Math.round(100 * bar.level) + "%"
            }
            Ui.Button { id: plus; kind: "quiet"; icon: "plus"; label: "Volume up"; enabled: !!bar.output; onClicked: Outputs.setVolume(Outputs.inUse, bar.level + 0.05) }
        }
        Label {
            visible: bar.ready
            size: Theme.tSub
            width: parent.width
            wrapMode: Text.Wrap
            color: Theme.textSecondary
            text: bar.prefs.failed ? "Couldn’t read performance preferences." : bar.prefs.available ? "Next launch with MangoHud" : editor.running ? "Checking performance controls…" : "MangoHud unavailable"
        }
        Row {
            visible: bar.ready && !!bar.prefs.available
            spacing: Theme.s2
            Ui.Button { text: bar.prefs.limit ? bar.prefs.limit + " fps" : "No FPS limit"; onClicked: bar.read("limit") }
            Ui.Button { text: bar.prefs.hud ? "Stats on" : "Stats off"; onClicked: bar.read("hud") }
        }
        Row {
            visible: bar.ready && !bar.confirming
            spacing: Theme.s2
            Ui.Button { text: "Screenshot"; onClicked: GameSession.capture(false) }
            Ui.Button { text: GameSession.recording ? "Stop clip" : "Clip 30 s"; label: "Record the next 30 seconds of this screen without audio"; enabled: !!bar.prefs.capture; onClicked: GameSession.capture(true) }
            Ui.Button { text: "Quit"; visible: !bar.game.big; kind: "quiet"; onClicked: { bar.confirming = true; cancelQuit.restart(); } }
        }
        Row {
            visible: bar.ready && bar.confirming
            spacing: Theme.s2
            Ui.Button { text: "Cancel"; onClicked: bar.confirming = false }
            Ui.Button { text: "Quit game"; kind: "danger"; onClicked: { GameSession.action("quit"); bar.confirming = false; } }
        }
    }
}
