import QtQuick
import Quickshell.Services.Mpris
import qs.services
import "lockSamples.mjs" as Samples

QtObject {
    property bool sample: false
    readonly property var player: sample ? Samples.PLAYER : Media.active && (Media.active.playbackState === MprisPlaybackState.Playing || Media.active.playbackState === MprisPlaybackState.Paused) ? Media.active : null
}
