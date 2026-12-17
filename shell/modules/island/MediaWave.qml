import QtQuick
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.services

Item {
    id: wave

    required property var host
    width: 40; height: 24
    PwObjectTracker { objects: peak.enabled && PwState.defaultSink ? [PwState.defaultSink] : [] }
    PwNodePeakMonitor { id: peak; node: PwState.defaultSink; enabled: wave.visible && Media.playing && !Theme.reduceMotion && !Saver.showing && !Saver.locked && !Saver.screensOff }
    readonly property real level: peak.enabled ? (peak.peaks && peak.peaks.length ? Math.max(...peak.peaks) : (peak.peak || 0)) : 0
    property real shown: 0
    property var jitter: Array(6).fill(1)
    property int tick: 0
    Timer {
        running: peak.enabled; interval: Theme.meterFrameMs; repeat: true
        onTriggered: {
            wave.tick++;
            const next = wave.level;
            const moved = Math.abs(next - wave.shown) > 0.005;
            if (!Theme.reduceMotion && wave.tick % 3 === 0 && (next > 0.005 || moved))
                wave.jitter = wave.jitter.map(() => 0.7 + Math.random() * 0.5);
            if (moved) wave.shown = next;
        }
    }
    Row {
        anchors.centerIn: parent
        spacing: 3
        Repeater {
            model: 6
            Rectangle {
                required property int index
                readonly property real shape: [0.45, 0.8, 1, 0.7, 0.9, 0.5][index]
                readonly property real jitter: wave.jitter[index]
                anchors.verticalCenter: parent.verticalCenter
                width: 3; radius: 1.5
                readonly property real liveH: Math.max(3, 22 * Math.min(1, wave.shown * shape * jitter * 1.8))
                readonly property real pauseH: Math.max(4, 20 * shape * 0.45)
                height: peak.enabled ? liveH : pauseH
                color: wave.host.tint
                opacity: Media.playing ? 1 : 0.55
                Behavior on height { enabled: !Media.playing; NumberAnimation { duration: Theme.waveSettleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                Behavior on color { ColorAnimation { duration: Theme.artMs } }
            }
        }
    }
}
