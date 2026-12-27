import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/gamePolicy.mjs" as Games

Item {
    id: bar
    property var fixture: null
    readonly property var game: fixture || GameSession.game
    readonly property var output: fixture ? fixture.output : Outputs.dev(Outputs.inUse)
    readonly property int outputs: fixture ? fixture.outputs || 1 : Outputs.present.length
    readonly property real level: fixture ? fixture.level || 0 : Outputs.inUseVolume
    property var prefs: fixture || ({})
    property bool confirming: false
    property date now: new Date()
    readonly property bool ready: !!game.on
    readonly property bool candidate: !!game.token
    readonly property string battery: fixture ? fixture.battery || "" : Battery.present ? Battery.pct + "%" : ""
    readonly property string steamIcon: /^steam_app_\d+$/.test(game.app || "") ? NotifAdapters.iconSource(game.app.replace("app", "icon")) : ""
    readonly property string art: fixture ? fixture.icon || "" : steamIcon || (game.app ? NotifAdapters.iconForApp(game.app) : "")
    readonly property string said: fixture ? fixture.said || "" : GameSession.said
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
        Outputs.play(Outputs.present[next].name);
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
        spacing: Theme.s4

        Item {
            width: parent.width
            height: Math.max(mark.height, words.implicitHeight)
            Item {
                id: mark
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.sp(44)
                height: width
                IconImage { id: picture; anchors.fill: parent; visible: status === Image.Ready; source: bar.art; asynchronous: true; mipmap: true }
                Ui.MarkTile { anchors.fill: parent; visible: !picture.visible; size: Math.round(width); icon: "game-controller"; tone: bar.ready ? "blue" : "graphite" }
            }
            Column {
                id: words
                anchors { left: mark.right; leftMargin: Theme.s3; right: aside.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                Label {
                    id: title
                    width: parent.width
                    elide: Text.ElideRight
                    size: Theme.tHeadline
                    weight: Theme.wSemibold
                    text: bar.candidate ? Games.gameName(bar.game, "") : "No game in front"
                    HoverHandler { id: titleHover }
                    Tip { text: title.text; shown: titleHover.hovered && title.truncated }
                }
                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    size: Theme.tSub
                    color: Theme.textSecondary
                    text: bar.candidate ? Games.gameState(bar.game) : "Open a game, or make one fullscreen"
                }
            }
            Row {
                id: aside
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Theme.s1
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    tabular: true
                    size: Theme.tSub
                    text: Qt.formatTime(bar.now, "hh:mm") + (bar.battery ? "  ·  " + bar.battery : "")
                    color: Theme.textSecondary
                }
                Ui.Button { kind: "quiet"; icon: "x"; label: "Close game bar"; onClicked: GameSession.opened = false }
            }
        }

        Item {
            visible: bar.candidate
            width: parent.width
            height: Math.max(mode.implicitHeight, modeWords.implicitHeight)
            Column {
                id: modeWords
                anchors { left: parent.left; right: automatic.visible ? automatic.left : mode.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                Label { text: "Game mode"; weight: Theme.wMedium }
                Label { width: parent.width; wrapMode: Text.Wrap; size: Theme.tSub; color: Theme.textSecondary; text: "Full speed, quiet notifications, no effects" }
            }
            Ui.Button {
                id: automatic
                visible: bar.candidate && bar.game.choice !== "auto"
                anchors { right: mode.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                kind: "quiet"
                text: "Automatic"
                label: "Let kuwai decide for this game"
                onClicked: GameSession.action("auto")
            }
            Toggle {
                id: mode
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                on: bar.ready
                label: "Game mode"
                onToggled: GameSession.action("toggle")
            }
        }

        Column {
            width: parent.width
            spacing: Theme.s1
            Slider {
                width: parent.width
                enabled: !!bar.output
                icon: bar.output && bar.output.muted ? "speaker-slash" : "speaker-high"
                label: "Volume"
                value: Math.max(0, bar.level)
                dim: !!bar.output && !!bar.output.muted
                valueText: !bar.output || bar.level < 0 ? "–" : bar.output.muted ? "Muted" : Math.round(100 * bar.level) + "%"
                onMoved: value => { if (!bar.fixture) Outputs.setVolume(Outputs.inUse, value); }
            }
            Item {
                width: parent.width
                height: Math.max(outputName.implicitHeight, change.visible ? change.implicitHeight : 0)
                Label {
                    id: outputName
                    anchors { left: parent.left; right: change.visible ? change.left : parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    size: Theme.tSub
                    color: Theme.textSecondary
                    text: bar.output ? bar.output.title : "No sound output"
                    HoverHandler { id: outputHover }
                    Tip { text: outputName.text; shown: outputHover.hovered && outputName.truncated }
                }
                Ui.Button {
                    id: change
                    visible: bar.outputs > 1
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    kind: "quiet"
                    text: "Next output"
                    onClicked: bar.cycleOutput()
                }
            }
        }

        Grid {
            id: tiles
            readonly property real cell: (width - Theme.s2) / 2
            visible: bar.ready
            width: parent.width
            columns: width < Theme.sp(340) ? 1 : 2
            spacing: Theme.s2
            Ui.Tile { width: tiles.columns > 1 ? tiles.cell : tiles.width; icon: "camera"; label: "Screenshot"; onClicked: GameSession.capture(false) }
            Ui.Tile {
                visible: !!bar.prefs.capture
                width: tiles.columns > 1 ? tiles.cell : tiles.width
                icon: "record"
                on: GameSession.recording
                label: on ? "Stop recording" : "Record 30 seconds"
                onClicked: GameSession.capture(true)
            }
            Ui.Tile { visible: !!bar.prefs.available; width: tiles.columns > 1 ? tiles.cell : tiles.width; icon: "activity"; label: "Frame rate"; on: !!bar.prefs.hud; onClicked: bar.read("hud") }
            Ui.Tile { visible: !!bar.prefs.available; width: tiles.columns > 1 ? tiles.cell : tiles.width; icon: "gauge"; label: bar.prefs.limit ? bar.prefs.limit + " fps at most" : "No frame limit"; on: !!bar.prefs.limit; onClicked: bar.read("limit") }
        }

        Label {
            visible: bar.ready && !bar.confirming && bar.said !== ""
            width: parent.width
            wrapMode: Text.Wrap
            size: Theme.tSub
            color: Theme.textSecondary
            text: bar.said
        }
        Label {
            visible: bar.ready && !bar.confirming && text !== "" && (bar.said === "" || !!bar.prefs.failed)
            width: parent.width
            wrapMode: Text.Wrap
            size: Theme.tSub
            color: Theme.textTertiary
            text: bar.prefs.failed ? "Couldn’t read this game’s settings. Close the bar and open it again."
                : bar.prefs.available ? "Frame rate and limit change the next time you start the game." : editor.running ? "" : "Install MangoHud to see the frame rate and set a limit."
        }

        Row {
            visible: bar.ready && !bar.game.big && !bar.confirming
            Ui.Button { text: "Quit game"; onClicked: { bar.confirming = true; cancelQuit.restart(); } }
        }
        Column {
            visible: bar.ready && bar.confirming
            width: parent.width
            spacing: Theme.s4
            Label { width: parent.width; wrapMode: Text.Wrap; text: "Quit the game? What you haven’t saved is lost." }
            Row {
                spacing: Theme.s2
                Ui.Button { text: "Quit game"; kind: "danger"; onClicked: { GameSession.action("quit"); bar.confirming = false; } }
                Ui.Button { text: "Keep playing"; onClicked: bar.confirming = false }
            }
        }

        Ui.Button {
            visible: !bar.candidate && !!bar.prefs.steam
            text: "Open Steam Big Picture"
            onClicked: { GameSession.opened = false; Apps.run(["steam", "-gamepadui"]); }
        }
    }
}
