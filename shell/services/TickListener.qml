import QtQuick

QtObject {
    id: listener

    property string every: "second"
    property bool running: true
    property bool triggeredOnStart: false
    signal triggered()

    property bool held: false
    readonly property bool live: held && Tick.awake

    function sync() {
        if (running === held) return;
        held = running;
        Tick.hold(every, held);
    }
    function fireStart() { if (live && triggeredOnStart) triggered(); }
    onRunningChanged: sync()
    onLiveChanged: if (live && triggeredOnStart) Qt.callLater(fireStart)
    Component.onCompleted: sync()
    Component.onDestruction: if (held) { held = false; Tick.hold(every, false); }

    property Connections link: Connections {
        target: Tick
        enabled: listener.held
        function onSecond() { if (listener.every === "second") listener.triggered(); }
        function onFiveSeconds() { if (listener.every === "fiveSeconds") listener.triggered(); }
        function onMinute() { if (listener.every === "minute") listener.triggered(); }
    }
}
