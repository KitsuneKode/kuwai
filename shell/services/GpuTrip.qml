pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "gpuTrip.mjs" as Trip

Singleton {
    id: root

    property var trip: Trip.kept(file.text())
    property bool due: false
    readonly property bool clear: due && !Saver.sessionAway && !Alerts.quiet && !Alerts.banner

    function keep(next) {
        trip = next;
        file.setText(JSON.stringify(next) + "\n");
    }
    function turned(plug) {
        settle.stop();
        due = false;
        keep(Trip.turn(trip, plug, Date.now()));
        if (plug === "out" && !trip.told) settle.restart();
    }
    function nameOf(command) {
        const entry = DesktopEntries.heuristicLookup(command);
        return entry && entry.name ? entry.name : command;
    }
    function tell(report) {
        if (!report || !clear || trip.told || !Battery.onBattery) return;
        const names = report.apps.map(nameOf).filter((n, i, all) => all.indexOf(n) === i);
        due = false;
        keep({ told: true, inAt: 0 });
        Alerts.say(Trip.words(report, { names, next: PowerMode.gpuNext }));
    }

    onClearChanged: if (clear && !looker.running) looker.running = true

    Component.onCompleted: if (Battery.present && !Battery.onBattery && trip.told && !trip.inAt) keep(Trip.turn(trip, "in", Date.now()))

    FileView { id: file; path: Paths.runtime + "/kuwai-gpu-trip.json"; blockLoading: true; printErrors: false }
    Connections { target: Battery; function onPlugNews(plug) { root.turned(plug); } }
    Timer { id: settle; interval: Trip.WAIT_MS; onTriggered: root.due = Battery.onBattery }
    Process {
        id: looker
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-power-probe", "--trip"]
        stdout: StdioCollector { id: said }
        onExited: {
            const report = Trip.read(said.text);
            if (report) root.tell(report);
            else root.due = false;
        }
    }
}
