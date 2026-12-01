import QtQuick
import QtMultimedia
import qs.config

Item {
    id: playback
    property string mediaPath
    property bool playing: false
    property bool fadeIn: false

    function apply() {
        if (!mediaPath) player.stop();
        else if (playing) player.play();
        else if (player.playbackState === MediaPlayer.PlayingState) player.pause();
    }

    onPlayingChanged: apply()
    Component.onCompleted: apply()

    VideoOutput {
        id: out
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
        opacity: player.hasVideo && player.playbackState !== MediaPlayer.StoppedState ? 1 : 0
        Behavior on opacity {
            enabled: playback.fadeIn && !Theme.reduceMotion
            NumberAnimation { duration: Theme.ambientFadeMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        }
    }
    MediaPlayer {
        id: player
        source: playback.mediaPath ? "file://" + encodeURI(playback.mediaPath).replace(/#/g, "%23").replace(/\?/g, "%3F") : ""
        videoOutput: out
        activeAudioTrack: -1
        loops: MediaPlayer.Infinite
        onSourceChanged: playback.apply()
    }
}
