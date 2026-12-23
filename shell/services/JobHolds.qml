import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Scope {
    id: jobs
    required property bool available
    required property bool working
    required property string policy
    property var watchers: ({})
    property bool workHeld: false
    property real deadline: 0
    readonly property bool active: workHeld || Object.values(watchers).some(w => w && w.ready)
    readonly property string title: workHeld ? "Work in progress" : Object.values(watchers).some(w => w && w.kind === "release") ? "Release checks" : "Running a task"
    readonly property bool holdsLock: policy !== "awake"
    readonly property bool autoWork: working && policy === "work"

    function track(kind, pid, start) {
        if (!available || !/^(command|tests|release)$/.test(kind) || (policy === "manual" && kind !== "command")) return false;
        if (!/^[1-9][0-9]{0,8}$/.test(pid) || !/^[0-9]{1,20}$/.test(start)) return false;
        const key = pid + "-" + start;
        if (watchers[key]) return true;
        if (Object.keys(watchers).length >= 16) return false;
        const w = observer.createObject(jobs, { key, kind, pid, start });
        if (!w) return false;
        watchers = Object.assign({}, watchers, { [key]: w });
        w.running = true;
        return true;
    }
    function remove(w) {
        if (watchers[w.key] === w) {
            const next = Object.assign({}, watchers);
            delete next[w.key];
            watchers = next;
        }
        w.destroy();
    }
    function cancel() {
        const old = watchers;
        watchers = ({});
        workHeld = false;
        for (const w of Object.values(old)) if (w) w.running = false;
    }
    onAutoWorkChanged: workHeld = autoWork && available
    onAvailableChanged: if (!available) cancel()
    onPolicyChanged: {
        cancel();
        workHeld = available && policy === "work" && working;
    }
    onActiveChanged: {
        if (active && holdsLock) { deadline = Date.now() + expiry.interval; expiry.restart(); }
        else { deadline = 0; expiry.stop(); }
    }
    Timer { id: expiry; interval: 2 * 60 * 60 * 1000; onTriggered: jobs.cancel() }
    Component {
        id: observer
        Process {
            id: watcher
            required property string key
            required property string kind
            required property string pid
            required property string start
            property bool ready: false
            command: ["setpriv", "--pdeathsig", "KILL", "--", "python3", "-I", Paths.root + "/lib/kuwai_job_hold.py", "watch", pid, start]
            stdout: SplitParser { onRead: line => { if (line === "alive") watcher.ready = true; } }
            onExited: jobs.remove(watcher)
        }
    }
}
