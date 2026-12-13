import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Wayland

ShellRoot {
    id: root
    readonly property string file: Quickshell.env("KUWAI_SAVER_FILE") || ""
    readonly property string want: Quickshell.env("KUWAI_SAVER_SCREEN") || ""
    readonly property bool reduceMotion: Quickshell.env("KUWAI_REDUCE_MOTION") === "1"
    readonly property int stillAfterMs: {
        const raw = Quickshell.env("KUWAI_SAVER_STILL_AFTER_MS");
        if (raw === undefined || raw === null || raw === "") return 600000;
        const n = Number(raw);
        return Number.isFinite(n) && n >= 0 ? Math.round(n) : 600000;
    }
    readonly property string sourceUrl: file ? "file://" + encodeURI(file).replace(/#/g, "%23").replace(/\?/g, "%3F") : ""
    readonly property var targetScreens: Quickshell.screens.filter(s => root.want === "*" ? true : root.want === "" ? s === Quickshell.screens[0] : s.name === root.want)
    onTargetScreensChanged: if (file !== "" && targetScreens.length === 0) Qt.quit()
    Component.onCompleted: if (file === "" || targetScreens.length === 0) Qt.quit()

    Variants {
        model: root.targetScreens
        PanelWindow {
            id: win
            required property ShellScreen modelData
            property bool revealed: false
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "kuwai.saver-film"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}
            color: "black"

            VideoOutput {
                id: out
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectCrop
                opacity: root.reduceMotion ? 1 : 0
                NumberAnimation on opacity { id: fadeIn; running: false; to: 1; duration: 1200; easing.type: Easing.OutCubic }
            }
            MediaPlayer {
                id: player
                source: root.sourceUrl
                activeAudioTrack: -1
                activeSubtitleTrack: -1
                videoOutput: out
                loops: root.reduceMotion ? 1 : MediaPlayer.Infinite
                Component.onCompleted: play()
                onPlaybackStateChanged: {
                    if (playbackState === MediaPlayer.PlayingState && !win.revealed) {
                        win.revealed = true;
                        if (!root.reduceMotion) fadeIn.start();
                    }
                }
                onPositionChanged: {
                    if (root.reduceMotion && position > 0 && playbackState === MediaPlayer.PlayingState) pause();
                }
                onErrorOccurred: (error, msg) => { console.warn("saver film: " + msg); Qt.quit(); }
            }
            Timer {
                id: stillTimer
                interval: root.stillAfterMs
                running: !root.reduceMotion && root.stillAfterMs > 0 && win.revealed && player.playbackState === MediaPlayer.PlayingState
                onTriggered: player.pause()
            }
        }
    }
}
