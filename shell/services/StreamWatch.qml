import QtQuick
import Quickshell.Io

Process {
    id: stream

    required property string description
    property bool wanted: true
    property int firstDelay: 5000
    property int maxDelay: 60000
    property int lastDelay: 0
    property double startedAtMs: 0
    signal disconnected()

    running: wanted && !retry.running
    readonly property Timer retry: Timer { }
    onWantedChanged: if (!wanted) {
        retry.stop();
        lastDelay = 0;
    }
    onStarted: startedAtMs = Date.now()
    onExited: {
        disconnected();
        if (!wanted) return;
        if (startedAtMs && Date.now() - startedAtMs >= 30000) lastDelay = 0;
        if (!lastDelay) console.warn("Lost " + description + " stream. Retrying.");
        lastDelay = lastDelay ? Math.min(maxDelay, lastDelay * 2) : firstDelay;
        retry.interval = lastDelay;
        retry.restart();
    }
}
