pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "powerActions.mjs" as Actions

Singleton {
    id: root

    property var answer: Actions.reading("")
    readonly property string offered: Actions.onLock(answer).join(" ")
    property string notice: ""
    property string asked: ""
    property var asker: null

    property bool staged: false
    function refresh() {
        if (staged) Qt.callLater(settle);
        else if (!probe.running) probe.running = true;
    }
    function request(id, from) {
        if (asked !== "" || Goodbye.kind !== "") return;
        notice = "";
        if (id === "screens") { Idle.darken(); return; }
        asker = from || null;
        asked = id;
        refresh();
    }
    function settle() {
        const id = asked, from = asker;
        if (id === "") return;
        asked = "";
        asker = null;
        notice = "";
        const v = Actions.verdict(id, answer, { updating: Updates.running, review: Updates.restartReview });
        if (v.step === "say") notice = v.say;
        else if (v.step === "go") act(id, "");
        else if (from) from.confirmPower(v);
    }
    function act(id, ticket) {
        const a = Actions.action(id);
        if (!a || !a.bye || !Saver.locked) return;
        if (Updates.running) { notice = Actions.verdict(id, answer, { updating: true }).say; return; }
        going = id;
        Goodbye.run(a.bye, Actions.command(id, Paths.bin, ticket), true);
    }
    function forget() {
        asked = "";
        asker = null;
        notice = "";
    }

    property string going: ""
    Connections { target: Goodbye; function onRefused() { root.notice = Actions.refused(root.going); } }
    Timer { interval: Theme.hoverLeaveMs; running: root.asked !== ""; onTriggered: root.notice = "Checking…" }
    Process {
        id: probe
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-sleep", "can"]
        stdout: StdioCollector { id: reply }
        onExited: code => {
            root.answer = Actions.reading(code === 0 ? reply.text : "");
            root.settle();
        }
    }
}
