import QtQuick

QtObject {
    id: listener

    property string every: "second"
    property bool running: true
    property bool triggeredOnStart: false
    signal triggered()

    property bool built: false
    property string held: ""
    readonly property bool live: held !== "" && Tick.awake

    function sync(next) {
        if (next === held) return;
        if (held) Tick.hold(held, false);
        held = next;
        if (held) Tick.hold(held, true);
    }
    function fireStart() { if (live && triggeredOnStart) triggered(); }
    onRunningChanged: if (built) sync(running ? every : "")
    onEveryChanged: if (built) sync(running ? every : "")
    onLiveChanged: if (live && triggeredOnStart) Qt.callLater(fireStart)
    Component.onCompleted: { built = true; sync(running ? every : ""); }
    Component.onDestruction: { built = false; if (held) Tick.hold(held, false); }

    property Connections link: Connections {
        target: Tick
        enabled: listener.held !== ""
        function onSecond() { if (listener.every === "second") listener.triggered(); }
        function onFiveSeconds() { if (listener.every === "fiveSeconds") listener.triggered(); }
        function onMinute() { if (listener.every === "minute") listener.triggered(); }
    }
}
