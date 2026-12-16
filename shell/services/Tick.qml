pragma Singleton

import QtQuick
import Quickshell

Singleton {
    id: root

    property int secondListeners: 0
    property int fiveSecondListeners: 0
    property int minuteListeners: 0
    readonly property bool awake: !Saver.sessionAway

    signal second()
    signal fiveSeconds()
    signal minute()

    function hold(every, on) {
        const step = on ? 1 : -1;
        if (every === "second") secondListeners = Math.max(0, secondListeners + step);
        else if (every === "fiveSeconds") fiveSecondListeners = Math.max(0, fiveSecondListeners + step);
        else if (every === "minute") minuteListeners = Math.max(0, minuteListeners + step);
    }
    function untilMinute() { return 60000 - (Date.now() % 60000) + 50; }

    Timer { id: secondTimer; interval: 1000; repeat: true; running: root.secondListeners > 0 && root.awake; onTriggered: root.second() }
    Timer { id: fiveSecondTimer; interval: 5000; repeat: true; running: root.fiveSecondListeners > 0 && root.awake; onTriggered: root.fiveSeconds() }
    Timer {
        id: minuteTimer
        repeat: true
        running: root.minuteListeners > 0 && root.awake
        interval: root.untilMinute()
        onRunningChanged: if (running) interval = root.untilMinute()
        onTriggered: { root.minute(); interval = root.untilMinute(); }
    }
}
