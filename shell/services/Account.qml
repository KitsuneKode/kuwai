pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "account.mjs" as A

Singleton {
    id: root

    readonly property string bin: Paths.bin + "/kuwai-account"
    property bool pinned: false
    property bool loaded: false
    property bool failed: false
    property int watchers: 0
    property var info: ({ user: Quickshell.env("USER") || "", realName: "", face: "", groups: [], fingerprint: {}, keyring: {}, autologin: {}, disk: {} })
    readonly property string user: info.user || Quickshell.env("USER") || String(Quickshell.env("HOME") || "").split("/").pop()
    readonly property string name: A.displayName(info)
    readonly property string face: info.face || ""
    property int faceStamp: 0
    readonly property var finger: info.fingerprint || ({})

    property var pictures: []
    property bool picturesLoaded: false
    property string draft: ""
    property int countdown: 0
    property bool capturing: false
    property bool choosing: false
    property bool savingPicture: false
    property string pictureNote: ""
    property bool pictureBad: false

    property bool savingName: false
    property string nameNote: ""
    property bool nameBad: false

    property bool pwOpen: false
    property bool pwBusy: false
    property var pwOutcome: null
    property var stagedForm: null

    property string enrolling: ""
    property int enrollStage: 0
    property int enrollStages: 0
    property string enrollWord: ""
    property string fingerNote: ""
    property bool fingerBad: false
    property bool fingerBusy: false

    signal passwordAnswered(string state)

    Component.onCompleted: load()

    function open() {
        watchers += 1;
        load();
    }
    function close() {
        watchers = Math.max(0, watchers - 1);
        if (watchers > 0) return;
        cancelDraft();
        cancelEnroll();
        nameNote = ""; pictureNote = ""; fingerNote = "";
        pwOutcome = null;
        pwOpen = false;
    }
    function load() {
        if (pinned || reader.running) return;
        reader.running = true;
    }
    readonly property bool away: Saver.showing || Saver.locked || Saver.screensOff
    function coolPictures() {
        if (watchers > 0 || pinned || !picturesLoaded) return;
        pictures = [];
        picturesLoaded = false;
    }
    onAwayChanged: if (away) coolPictures()
    Timer {
        interval: Theme.panelForgetMs
        running: root.watchers === 0 && !root.pinned && root.picturesLoaded
        onTriggered: root.coolPictures()
    }
    function loadPictures() {
        if (pinned || lister.running) return;
        lister.running = true;
    }

    function setName(n) {
        const v = String(n || "").trim();
        if (pinned || savingName || v === String(info.realName || "")) return;
        const problem = A.nameProblem(v);
        if (problem) { nameNote = problem; nameBad = true; return; }
        savingName = true;
        nameNote = ""; nameBad = false;
        namer.command = [bin, "name", v];
        namer.running = true;
    }

    function browse() {
        if (pinned || chooser.running) return;
        choosing = true;
        chooser.running = true;
    }
    function pick(path) {
        if (!path) return;
        draft = path;
        pictureNote = ""; pictureBad = false;
    }
    function takePhoto() {
        if (pinned || capturing || countdown > 0) return;
        pictureNote = ""; pictureBad = false;
        countdown = 3;
        tick.restart();
    }
    function cancelDraft() {
        tick.stop();
        countdown = 0;
        if (draft || camera.running) cleaner.running = true;
        draft = "";
    }
    function savePicture(x, y, side) {
        if (pinned || !draft || savingPicture) return;
        savingPicture = true;
        saver.command = [bin, "picture", draft, String(x), String(y), String(side)];
        saver.running = true;
    }
    function removePicture() {
        if (pinned || savingPicture) return;
        savingPicture = true;
        saver.command = [bin, "picture", "--remove"];
        saver.running = true;
    }

    function changePassword(current, next) {
        if (pinned || pwBusy || !current || !next) return false;
        pwBusy = true;
        pwOutcome = null;
        pw.payload = current + "\n" + next + "\n";
        pw.stdinEnabled = true;
        pw.running = true;
        return true;
    }
    function dismissPassword() { pwOutcome = null; }

    function enroll(which) {
        if (pinned || enrolling || fingerBusy || !which) return;
        enrolling = which;
        enrollStage = 0;
        enrollStages = finger.stages || 0;
        enrollWord = "";
        fingerNote = ""; fingerBad = false;
        enroller.command = ["setpriv", "--pdeathsig", "TERM", "--", bin, "finger", "enroll", which];
        enroller.running = true;
    }
    function cancelEnroll() {
        if (enroller.running) enroller.signal(15);
        else if (!pinned) enrolling = "";
    }
    function deleteFinger(which) {
        if (pinned || enrolling || fingerBusy) return;
        fingerBusy = true;
        fingerNote = ""; fingerBad = false;
        deleter.command = [bin, "finger", "delete", which];
        deleter.running = true;
    }

    function parse(text) {
        try { return JSON.parse(String(text || "").trim().split("\n").pop()); } catch (e) { return null; }
    }
    function pictureFailed(why) {
        pictureBad = true;
        pictureNote = why === "no-camera" ? "No camera was found"
                    : why === "busy" ? "The camera is in use by another app"
                    : why === "unreadable" ? "That file isn't a picture kuwai can read"
                    : why === "denied" ? "Not allowed: the password prompt was refused"
                    : "Couldn't save the picture. Try again.";
    }

    Process {
        id: reader
        command: [root.bin, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.pinned) return;
                const o = root.parse(text);
                root.failed = !o || !!o.error;
                if (o && !o.error) root.info = o;
                root.loaded = true;
            }
        }
    }
    Process {
        id: lister
        command: [root.bin, "pictures"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.pinned) return;
                const o = root.parse(text);
                root.pictures = Array.isArray(o) ? o : [];
                root.picturesLoaded = true;
            }
        }
    }
    Process {
        id: namer
        stdout: StdioCollector {
            onStreamFinished: {
                root.savingName = false;
                const o = root.parse(text);
                if (o && o.ok) {
                    root.info = Object.assign({}, root.info, { realName: o.name });
                    root.nameNote = ""; root.nameBad = false;
                } else {
                    root.nameBad = true;
                    root.nameNote = o && o.why === "denied" ? "Not allowed: the password prompt was refused"
                                  : o && o.why === "cancelled" ? ""
                                  : o && o.why === "unavailable" ? "Your name can't be changed here: the accounts service isn't running"
                                  : "Couldn't change your name. Try again.";
                }
            }
        }
    }
    Process {
        id: chooser
        command: [root.bin, "choose"]
        stdout: StdioCollector { onStreamFinished: { root.choosing = false; root.pick(text.trim()); } }
    }
    Timer {
        id: tick
        interval: 1000
        repeat: true
        onTriggered: {
            root.countdown -= 1;
            if (root.countdown > 0) return;
            stop();
            root.capturing = true;
            camera.running = true;
        }
    }
    Process {
        id: camera
        command: ["setpriv", "--pdeathsig", "KILL", "--", root.bin, "camera"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.capturing = false;
                const o = root.parse(text);
                if (o && o.ok) root.pick(o.path);
                else root.pictureFailed(o ? o.why : "");
            }
        }
    }
    Process { id: cleaner; command: [root.bin, "clean"] }
    Process {
        id: saver
        stdout: StdioCollector {
            onStreamFinished: {
                root.savingPicture = false;
                const o = root.parse(text);
                if (!o || !o.ok) { root.pictureFailed(o ? o.why : ""); return; }
                root.draft = "";
                root.info = Object.assign({}, root.info, { face: o.face || "" });
                root.faceStamp += 1;
                root.pictureBad = o.accounts !== "ok" && o.accounts !== "unavailable";
                root.pictureNote = root.pictureBad ? "Saved for kuwai; the system's copy kept the old one" : "";
            }
        }
    }
    Process {
        id: pw
        property string payload: ""
        command: [root.bin, "password"]
        onStarted: {
            write(payload);
            payload = "";
            stdinEnabled = false;
        }
        onExited: payload = ""
        stdout: StdioCollector {
            onStreamFinished: {
                root.pwBusy = false;
                const o = A.outcome(root.parse(text));
                root.pwOutcome = o;
                if (o.state === "done") root.pwOpen = false;
                root.passwordAnswered(o.state);
            }
        }
    }
    Process {
        id: enroller
        stdout: SplitParser {
            onRead: line => {
                let o = null;
                try { o = JSON.parse(line); } catch (e) { return; }
                if (o.event === "start") { root.enrollStages = o.stages || root.enrollStages; root.enrollWord = ""; }
                else if (o.event === "stage") { root.enrollStage = o.stage; root.enrollStages = o.stages || root.enrollStages; root.enrollWord = ""; }
                else if (o.event === "retry") root.enrollWord = A.retryWord(o.why, root.finger.scan || "press");
                else if (o.event === "end" || o.ok === false) {
                    const e = A.enrollEnd(o.result || o.why || "");
                    root.fingerNote = e.text; root.fingerBad = !e.ok;
                    if (Array.isArray(o.enrolled)) root.info = Object.assign({}, root.info, { fingerprint: Object.assign({}, root.finger, { enrolled: o.enrolled }) });
                }
            }
        }
        onExited: root.enrolling = ""
    }
    Process {
        id: deleter
        stdout: StdioCollector {
            onStreamFinished: {
                root.fingerBusy = false;
                const o = root.parse(text);
                if (o && o.ok) root.info = Object.assign({}, root.info, { fingerprint: Object.assign({}, root.finger, { enrolled: o.enrolled || [] }) });
                else { root.fingerBad = true; root.fingerNote = A.enrollEnd(o ? o.why : "").text || "Couldn't remove it"; }
            }
        }
    }
}
