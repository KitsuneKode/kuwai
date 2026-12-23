// Watches user coredumps and offers a toast → optional assistant diagnosis.
// Dedupes by coredump id; never reports upstream (user confirms in assistant).
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import "appmatch.mjs" as Match
import "crashCard.mjs" as Card

Singleton {
    id: root

    readonly property string pollBin: Paths.bin + "/kuwai-crash-poll"
    readonly property string alertBin: Paths.bin + "/kuwai-crash-alert"
    readonly property string token: tokenFile.loaded ? tokenFile.text().trim() : ""
    FileView { id: tokenFile; path: Paths.runtime + "/kuwai/crash-token"; blockLoading: true; watchChanges: true; printErrors: false; onFileChanged: reload() }
    function isAlert(n) {
        const h = n && n.hints ? n.hints["x-kuwai-crash"] : undefined;
        if (typeof h !== "string" || h.length < 32) return false;
        if (h !== token) tokenFile.reload();
        return h === token;
    }

    function runDiagnose(brief) {
        if (!Settings.assistantOptIn) {
            Settings.set("seenAssistantPrompt", true);
            Island.settingsPage = "assistant";
            Island.open("settings", Screens.focusedName || "", "key", "island");
            return;
        }
        Assistant.show();
        OllamaService.enqueue(String(brief || "").slice(0, 12000));
    }

    function act(n, action) {
        const app = n.hints["x-kuwai-app"] || "";
        const does = Card.meaning(action, app !== "");
        if (does === "reopen") Apps.launch(DesktopEntries.byId(app));
        else if (does === "why") runDiagnose(n.hints["x-kuwai-brief"] || n.body);
    }

    function pollGraphics() {
        if (!graphicsProc.running) graphicsProc.running = true;
    }
    function tell(line) {
        let row;
        try { row = JSON.parse(line); } catch (e) { return; }
        if (!row || !row.brief) return;
        const app = Card.appOf(row.exe, DesktopEntries.applications.values);
        const stillOpen = !!app && !!Match.windowFor(app, Apps.world().windows);
        Quickshell.execDetached([root.alertBin, row.brief, String(row.exe || ""), String(row.signal || ""),
            app ? app.id : "", app ? app.name : "", stillOpen ? "open" : ""]);
    }
    Process {
        id: graphicsProc
        command: ["setpriv", "--pdeathsig", "KILL", "--", root.pollBin, "--gpu"]
        stdout: SplitParser { onRead: line => root.tell(line) }
    }

    function poll() {
        pollProc.running = true;
    }

    Process {
        id: pollProc
        command: [root.pollBin]
        stdout: SplitParser { onRead: line => root.tell(line) }
    }

    // systemd-coredump stores each dump in /var/lib/systemd/coredump (its
    // default Storage=external): that folder is watched, and a new file is
    // looked up 3 s after the last change (the journal entry coredumpctl
    // reads lands after the file), and once more 20 s later. Once at start
    // for one that came while the shell was down. Where the folder isn't
    // there (Storage=journal or none), the old check every 45 s.
    readonly property string coreDir: "/var/lib/systemd/coredump"
    property bool coreDirKnown: false
    property bool coreDirOk: false
    Process {
        running: true
        command: ["test", "-d", root.coreDir]
        onExited: code => { root.coreDirOk = code === 0; root.coreDirKnown = true; }
    }
    FileView {
        path: root.coreDirOk ? root.coreDir : ""
        preload: false
        watchChanges: true
        printErrors: false
        onFileChanged: { coreSettled.restart(); coreAgain.restart(); }
    }
    Timer { id: coreSettled; interval: 3000; onTriggered: root.poll() }
    Timer { id: coreAgain; interval: 20000; onTriggered: root.poll() }
    Timer {
        interval: 45000
        repeat: true
        running: root.coreDirKnown && !root.coreDirOk && !Saver.screensOff && !Saver.locked
        onTriggered: root.poll()
    }
    Component.onCompleted: root.poll()
}
