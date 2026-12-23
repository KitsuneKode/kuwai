pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "drives.mjs" as Logic
import "sizes.mjs" as Sizes

Singleton {
    id: root
    property var list: []
    readonly property var actions: Logic.actions(list, eject, open)
    property bool known: false
    property string busy: ""
    property var ejected: ({})
    property int retry: 0
    property real started: 0

    function see(blocks) {
        const now = Logic.usb(blocks, n => Sizes.bytes(n)), was = list;
        list = now;
        if (!known) { known = true; return; }
        const { added, gone } = Logic.changes(was, now);
        const quiet = gone.filter(d => ejected[d.path]);
        if (quiet.length || added.length) ejected = Logic.without(ejected, quiet.concat(added).map(d => d.path));
        if (!Moments.armed) return;
        const left = gone.filter(d => !quiet.includes(d));
        if (added.length) Moments.showCard(Logic.arrived(added[added.length - 1], Theme.green, open, eject), 6000);
        else if (left.length) {
            const d = left[left.length - 1];
            Moments.lastGone = { key: "drive:" + d.path, at: Date.now() };
            Moments.showCard(Logic.left(d, d.mounted ? Theme.orange : Theme.textSecondary), d.mounted ? 5000 : 3400);
        }
    }
    function ask(verb, d) {
        if (!d || job.running) return;
        busy = d.path;
        job.drive = d;
        job.verb = verb;
        job.command = [Paths.bin + "/kuwai-drive", verb, d.path, "--json"];
        job.running = true;
        if (verb === "eject") slow.restart();
    }
    function open(d) { ask("open", d); }
    function eject(d) { ask("eject", d); }
    function answer(text) {
        const d = job.drive, said = Logic.answer(text);
        busy = "";
        slow.stop();
        Moments.dropCardByKey("drive:" + d.path);
        if (!said.ok) {
            const again = job.verb;
            Moments.failed({ key: "drive", icon: d.removable ? "usb" : "hard-drive", label: "Couldn’t " + again + " " + d.title,
                             still: Logic.why(said), act: ["Try again", () => root.ask(again, d)] });
        } else if (job.verb === "open") Apps.open(said.at);
        else {
            ejected = Object.assign({}, ejected, { [d.path]: true });
            Moments.showCard(Logic.safe(d, Theme.green), 5000);
        }
    }

    Process {
        id: job
        property var drive: null
        property string verb: ""
        stdout: StdioCollector { id: jobSaid }
        onExited: root.answer(jobSaid.text)
    }
    Timer { id: slow; interval: 1200; onTriggered: if (job.running) Moments.showCard(Logic.writing(job.drive, Theme.orange), 600000) }
    Process {
        id: watch
        running: true
        command: ["setpriv", "--pdeathsig", "KILL", "--", "udevadm", "monitor", "--udev", "--subsystem-match=block"]
        stdout: SplitParser { onRead: line => { if (/ (add|remove|change) /.test(line)) later.restart(); } }
        onStarted: root.started = Date.now()
        onExited: {
            const stable = root.started > 0 && Date.now() - root.started >= Theme.panelPollMs;
            root.retry = stable ? 1 : root.retry + 1;
            if (root.retry > 6) return;
            again.interval = 1000 * Math.pow(2, root.retry - 1);
            again.restart();
        }
    }
    Timer { id: again; onTriggered: watch.running = true }
    Timer { id: later; interval: 1200; onTriggered: if (!lsblk.running) lsblk.running = true }
    Timer { interval: 2000; running: true; onTriggered: lsblk.running = true }
    Process {
        id: lsblk
        command: Logic.LIST
        stdout: StdioCollector { onStreamFinished: { const blocks = Logic.parse(text); if (blocks) root.see(blocks); } }
    }
}
