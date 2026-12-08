import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/machine.mjs" as Machine

Column {
    id: machine
    spacing: 18

    property var hwInfo: PanelCache.get("machine-hw")
    property string backupText: PanelCache.get("machine-backups") || ""
    readonly property var hw: Machine.hardware(hwInfo)
    readonly property var snaps: Machine.snapshots(backupText)
    readonly property var recent: snaps.slice(0, 3)
    property real now: Date.now()
    property string busy: ""
    property string outcome: ""
    property bool outcomeBad: false
    property string profilePath: ""

    function refreshBackups() { if (!lister.running) lister.running = true; }
    function run(kind, argv, okText, failText) {
        if (worker.running) return;
        busy = kind;
        outcome = "";
        worker.okText = okText;
        worker.failText = failText;
        worker.command = argv;
        worker.running = true;
    }
    function backUp() { run("backup", [Paths.bin + "/kuwai-backup", "now"], "Snapshot taken", "Couldn’t take a snapshot"); }
    function restore(name) {
        run("restore:" + name, [Paths.bin + "/kuwai-backup", "restore", String(name)],
            "Restored. What was there is saved as a snapshot; Hyprland files apply after a reload", "Couldn’t restore that snapshot");
    }
    function exportProfile() {
        const file = Paths.stateHome + "/kuwai/profiles/machine-" + Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss") + ".json";
        profilePath = "";
        worker.pendingPath = file;
        run("profile", [Paths.bin + "/kuwai-profile", "export", file], "Machine profile saved", "Couldn’t save the machine profile");
    }

    property var suite: PanelCache.get("machine-suite") || []
    property string suiteBusy: ""
    property string suiteOutcome: ""
    property bool suiteBad: false
    function refreshSuite() { if (!suiteProbe.running) suiteProbe.running = true; }
    function suiteRun(kind, argv, okText, failText) {
        if (suiteWorker.running) return;
        suiteBusy = kind;
        suiteOutcome = "";
        suiteWorker.okText = okText;
        suiteWorker.failText = failText;
        suiteWorker.command = argv;
        suiteWorker.running = true;
    }
    function suiteInstall(item) {
        const started = Updates.change("add", item.pkg);
        suiteBad = !started;
        suiteOutcome = started ? "Installing " + item.name + " in Software Update" : "Software Update is busy. Try again when it’s done";
    }

    Component.onCompleted: { hwProbe.running = true; lister.running = true; suiteProbe.running = true; }

    Connections {
        target: Updates
        function onRunningChanged() { if (!Updates.running) machine.refreshSuite(); }
    }
    Process {
        id: suiteProbe
        command: [Paths.bin + "/kuwai-suite", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(text);
                    if (Array.isArray(list)) { machine.suite = list; PanelCache.put("machine-suite", list); }
                } catch (e) {}
            }
        }
    }
    Process {
        id: suiteWorker
        property string okText: ""
        property string failText: ""
        onExited: (code, status) => {
            machine.suiteBad = code !== 0;
            machine.suiteOutcome = code === 0 ? okText : failText;
            machine.suiteBusy = "";
            machine.refreshSuite();
        }
    }

    Process {
        id: hwProbe
        command: [Paths.bin + "/kuwai-hw", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const info = JSON.parse(text);
                    if (info && typeof info === "object") { machine.hwInfo = info; PanelCache.put("machine-hw", info); }
                } catch (e) {}
            }
        }
    }
    Process {
        id: lister
        command: [Paths.bin + "/kuwai-backup", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() === "") return;
                machine.backupText = text;
                machine.now = Date.now();
                PanelCache.put("machine-backups", text);
            }
        }
    }
    Process {
        id: worker
        property string okText: ""
        property string failText: ""
        property string pendingPath: ""
        onExited: (code, status) => {
            const ok = code === 0;
            machine.outcomeBad = !ok;
            machine.outcome = ok ? okText : failText;
            if (ok && machine.busy === "profile") machine.profilePath = pendingPath;
            pendingPath = "";
            machine.busy = "";
            machine.refreshBackups();
        }
    }

    SettingsGroup {
        title: "Hardware"
        SettingsRow {
            label: "Hardware"
            detail: machine.hw ? machine.hw.form + " · " + machine.hw.cpu + " processor" : "Reading this computer…"
            Icon {
                name: machine.hw && machine.hw.form === "Laptop" ? "laptop" : "desktop"
                size: Theme.sp(Theme.glyphM)
                color: Theme.textSecondary
            }
        }
        SettingsRow {
            visible: !!machine.hw
            label: "Graphics"
            detail: machine.hw ? machine.hw.graphics : ""
            Chip {
                visible: !!machine.hw && machine.hw.gsp !== ""
                text: machine.hw ? machine.hw.gsp : ""
                tone: machine.hw && machine.hw.gsp.indexOf("GSP") >= 0 ? Theme.green : Theme.orange
            }
        }
        SettingsRow {
            visible: !!machine.hw
            label: "External displays"
            detail: machine.hw ? machine.hw.displays : ""
            Chip {
                visible: !!machine.hw && machine.hw.ddc
                text: "Brightness over DDC/CI"
                tone: Theme.textSecondary
            }
        }
    }

    SettingsGroup {
        title: "Desktop suite & apps"
        SettingsRow {
            label: "Colours"
            detail: "Give the apps that follow your theme its current palette"
            Button {
                height: Theme.sp(30); size: Theme.tSub
                text: machine.suiteBusy === "sync" ? "Syncing…" : "Sync all palettes"
                label: "Sync the current palette into every app that follows it"
                enabled: machine.suiteBusy === ""
                onClicked: machine.suiteRun("sync", [Paths.bin + "/kuwai-suite", "sync-palettes"], "Palettes synced", "Couldn’t sync the palettes")
            }
        }
        SettingsRow {
            visible: machine.suite.length === 0
            label: "Suite"
            detail: "Checking what’s installed…"
        }
        Repeater {
            model: machine.suite
            SettingsRow {
                id: suiteRow
                required property var modelData
                readonly property var acts: modelData.actions || []
                label: modelData.name
                detail: [modelData.summary, modelData.detail].filter(x => x).join(" · ")
                Row {
                    spacing: Theme.s1
                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        text: suiteRow.modelData.installed ? "Installed" : "Not installed"
                        tone: suiteRow.modelData.installed ? Theme.green : Theme.textTertiary
                    }
                    Button {
                        visible: suiteRow.acts.indexOf("install") >= 0
                        height: Theme.sp(30); size: Theme.tSub
                        text: "Install"
                        label: "Install " + suiteRow.modelData.name + " with Software Update"
                        enabled: !Updates.running
                        onClicked: machine.suiteInstall(suiteRow.modelData)
                    }
                    Button {
                        visible: suiteRow.acts.indexOf("set-default") >= 0
                        height: Theme.sp(30); size: Theme.tSub
                        text: machine.suiteBusy === "files" ? "Setting…" : "Set as default"
                        label: "Open folders in " + suiteRow.modelData.name
                        enabled: machine.suiteBusy === ""
                        onClicked: machine.suiteRun("files", [Paths.bin + "/kuwai-suite", "set-files", "luciole"], "Luciole now opens folders", "Couldn’t make Luciole open folders")
                    }
                    Button {
                        visible: suiteRow.acts.indexOf("sync") >= 0
                        height: Theme.sp(30); size: Theme.tSub
                        kind: "quiet"
                        text: "Sync colours"
                        label: "Give " + suiteRow.modelData.name + " the current palette"
                        enabled: machine.suiteBusy === ""
                        onClicked: machine.suiteRun("sync", [Paths.bin + "/kuwai-suite", "sync-palettes"], "Palettes synced", "Couldn’t sync the palettes")
                    }
                }
            }
        }
        SettingsRow {
            visible: machine.suiteOutcome !== ""
            label: machine.suiteOutcome
            Icon {
                name: machine.suiteBad ? "warning" : "check"
                size: Theme.sp(Theme.glyphS)
                color: machine.suiteBad ? Theme.orange : Theme.green
            }
        }
    }

    SettingsGroup {
        title: "Backups"
        SettingsRow {
            label: "Backups"
            detail: (machine.snaps.length ? "Last " + Machine.whenText(machine.snaps[0].at, machine.now) + " · " : "") + "Daily and before every update"
            Button {
                height: Theme.sp(30); size: Theme.tSub
                text: machine.busy === "backup" ? "Backing up…" : "Back up now"
                enabled: machine.busy === ""
                onClicked: machine.backUp()
            }
        }
        SettingsRow {
            visible: machine.snaps.length === 0
            label: "Snapshots"
            detail: "None yet"
        }
        Repeater {
            model: machine.recent
            SettingsRow {
                id: snapRow
                required property var modelData
                label: Machine.whenText(modelData.at, machine.now) || modelData.name
                detail: [Machine.whyText(modelData.why), modelData.size].filter(x => x).join(" · ")
                HoldPill {
                    implicitHeight: Theme.sp(30); size: Theme.tSub
                    text: machine.busy === "restore:" + snapRow.modelData.name ? "Restoring…" : "Hold to restore"
                    settledText: "Restoring"
                    fillTone: Theme.blueFill
                    enabled: machine.busy === ""
                    Accessible.name: "Hold to restore the snapshot from " + snapRow.label
                    onConfirmed: machine.restore(snapRow.modelData.name)
                }
            }
        }
        SettingsRow {
            label: "Machine profile"
            detail: machine.profilePath !== "" ? "Saved: " + machine.profilePath.split("/").pop() : "Packages, services and settings, without keys"
            Row {
                spacing: Theme.s1
                Button {
                    visible: machine.profilePath !== ""
                    height: Theme.sp(30); size: Theme.tSub
                    kind: "quiet"
                    icon: "folder-open"
                    text: "Show"
                    label: "Show the saved machine profile in its folder"
                    onClicked: Apps.run([Paths.bin + "/kuwai-reveal", machine.profilePath])
                }
                Button {
                    height: Theme.sp(30); size: Theme.tSub
                    text: machine.busy === "profile" ? "Exporting…" : "Export"
                    label: "Export the machine profile"
                    enabled: machine.busy === ""
                    onClicked: machine.exportProfile()
                }
            }
        }
        SettingsRow {
            visible: machine.outcome !== ""
            label: machine.outcome
            Icon {
                name: machine.outcomeBad ? "warning" : "check"
                size: Theme.sp(Theme.glyphS)
                color: machine.outcomeBad ? Theme.orange : Theme.green
            }
        }
    }

    SettingsGroup {
        title: "Privacy & security"
        SettingsRow {
            label: "Secrets and keys"
            detail: "Screenshots, shell files and SSH keys that may expose a secret"
            Button {
                height: Theme.sp(30); size: Theme.tSub
                text: "Review"
                label: "Review secrets and keys in System, Security"
                onClicked: Island.openSystem("security")
            }
        }
    }
}
