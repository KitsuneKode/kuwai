import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/machine.mjs" as Machine
import "../../services/links.mjs" as Links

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

    property var webApps: Machine.webApps(PanelCache.get("machine-webapps"))
    property bool webAdding: false
    property string webBusy: ""
    property string webOutcome: ""
    property bool webBad: false
    function refreshWebApps() { if (!webLister.running) webLister.running = true; }
    function webRun(kind, argv, okText, failText) {
        if (webWorker.running) return;
        webBusy = kind;
        webOutcome = "";
        webWorker.okText = okText;
        webWorker.failText = failText;
        webWorker.command = argv;
        webWorker.running = true;
    }
    function addWebApp() {
        const name = Machine.webAppName(webName.text);
        const url = Machine.webAppUrl(webUrl.text);
        webName.bad = name === "";
        webUrl.bad = url === "" || !Links.safeLink(url);
        if (webName.bad) { webName.take(); return; }
        if (webUrl.bad) { webUrl.take(); return; }
        webRun("add", [Paths.bin + "/kuwai-webapp", "install", name, url], name + " added", "Couldn’t add " + name);
    }
    function removeWebApp(app) {
        webRun("remove:" + app.slug, [Paths.bin + "/kuwai-webapp", "remove", String(app.slug)], app.name + " removed", "Couldn’t remove " + app.name);
    }
    function openWebApp(app) {
        const entry = DesktopEntries.byId(app.id);
        if (entry) Apps.launch(entry);
        else if (Links.safeLink(app.url)) Apps.open(app.url);
    }

    property var doctor: PanelCache.get("machine-doctor")
    property bool doctorBusy: false
    property bool doctorOpen: false
    readonly property var doctorFindings: doctor && doctor.items ? doctor.items.filter(i => i.level !== "ok") : []
    function runDoctor() {
        if (doctorProbe.running) return;
        doctorBusy = true;
        doctorProbe.running = true;
    }

    Component.onCompleted: { hwProbe.running = true; lister.running = true; suiteProbe.running = true; webLister.running = true; }

    Process {
        id: webLister
        command: [Paths.bin + "/kuwai-webapp", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(text);
                    if (Array.isArray(list)) { machine.webApps = Machine.webApps(list); PanelCache.put("machine-webapps", list); }
                } catch (e) {}
            }
        }
    }
    Process {
        id: webWorker
        property string okText: ""
        property string failText: ""
        onExited: (code, status) => {
            const ok = code === 0;
            machine.webBad = !ok;
            machine.webOutcome = ok ? okText : failText;
            if (ok && machine.webBusy === "add") { webName.clear(); webUrl.clear(); machine.webAdding = false; }
            machine.webBusy = "";
            machine.refreshWebApps();
        }
    }
    Process {
        id: doctorProbe
        command: [Paths.bin + "/kuwai-doctor"]
        environment: ({ NO_COLOR: "1", KUWAI_DOCTOR_NO_SMOKE: "1" })
        stdout: StdioCollector {
            onStreamFinished: {
                const report = Machine.doctorReport(text);
                report.at = Date.now();
                machine.doctor = report;
                machine.doctorOpen = report.issues > 0;
                machine.now = Date.now();
                PanelCache.put("machine-doctor", report);
            }
        }
        onRunningChanged: if (!running) machine.doctorBusy = false
    }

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
            label: "Colors"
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
                        text: "Sync colors"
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
        title: "Health check"
        SettingsRow {
            label: "Health check"
            detail: machine.doctorBusy ? "Checking Hyprland, the shell, notifications and services…"
                : machine.doctor && machine.doctor.summary ? machine.doctor.summary + (machine.doctor.at ? " · " + Machine.whenText(machine.doctor.at, machine.now) : "")
                : machine.doctor ? "Couldn’t finish the check"
                : "Hyprland, the shell, notifications and services"
            Row {
                spacing: Theme.s1
                Button {
                    visible: !!machine.doctor && machine.doctorFindings.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.sp(Theme.rowMark); size: Theme.tSub
                    kind: "quiet"
                    text: machine.doctorOpen ? "Hide" : "Details"
                    label: machine.doctorOpen ? "Hide what the health check found" : "Show what the health check found"
                    onClicked: machine.doctorOpen = !machine.doctorOpen
                }
                Button {
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.sp(Theme.rowMark); size: Theme.tSub
                    text: machine.doctorBusy ? "Checking…" : machine.doctor ? "Run again" : "Run check"
                    label: "Run the health check"
                    enabled: !machine.doctorBusy
                    onClicked: machine.runDoctor()
                }
            }
        }
        Item {
            visible: machine.doctorOpen && machine.doctorFindings.length > 0
            width: parent.width
            height: visible ? findings.height + Theme.s3 * 2 : 0
            Column {
                id: findings
                x: Theme.rowInset + Theme.s1
                y: Theme.s3
                width: parent.width - 2 * x
                spacing: Theme.s2
                Repeater {
                    model: machine.doctorFindings.slice(0, 8)
                    Row {
                        id: finding
                        required property var modelData
                        width: findings.width
                        spacing: Theme.s2
                        Icon {
                            y: Theme.s1 / 2
                            name: finding.modelData.level === "bad" ? "x-circle" : "warning"
                            size: Theme.sp(Theme.glyphS)
                            color: finding.modelData.level === "bad" ? Theme.red : Theme.orange
                        }
                        Column {
                            width: finding.width - Theme.sp(Theme.glyphS) - finding.spacing
                            spacing: Theme.s1 / 2
                            Label {
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: finding.modelData.text
                                size: Theme.tSub
                            }
                            Label {
                                visible: (finding.modelData.more || []).length > 0
                                width: parent.width
                                wrapMode: Text.Wrap
                                maximumLineCount: 4
                                elide: Text.ElideRight
                                text: (finding.modelData.more || []).join("\n")
                                size: Theme.tFootnote
                                color: Theme.textSecondary
                            }
                            Label {
                                visible: finding.modelData.fix !== ""
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: finding.modelData.fix
                                size: Theme.tFootnote
                                color: Theme.textTertiary
                            }
                        }
                    }
                }
                Label {
                    visible: machine.doctorFindings.length > 8
                    width: parent.width
                    text: (machine.doctorFindings.length - 8) + " more in kuwai doctor"
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
            }
        }
    }

    SettingsGroup {
        title: "Web apps"
        SettingsRow {
            label: "Web apps"
            detail: machine.webApps.length ? (machine.webApps.length === 1 ? "1 site" : machine.webApps.length + " sites") + " in their own window" : "Sites that open in their own window, like an app"
            Button {
                height: Theme.sp(Theme.rowMark); size: Theme.tSub
                kind: machine.webAdding ? "quiet" : "secondary"
                icon: machine.webAdding ? "" : "plus"
                text: machine.webAdding ? "Cancel" : "Add web app"
                label: machine.webAdding ? "Stop adding a web app" : "Add a web app"
                onClicked: {
                    machine.webAdding = !machine.webAdding;
                    if (machine.webAdding) Qt.callLater(() => webName.take());
                    else { webName.bad = false; webUrl.bad = false; }
                }
            }
        }
        Item {
            visible: machine.webAdding
            width: parent.width
            height: visible ? webForm.height + Theme.s3 * 2 : 0
            Column {
                id: webForm
                x: Theme.rowInset + Theme.s1
                y: Theme.s3
                width: parent.width - 2 * x
                spacing: Theme.s2
                Field {
                    id: webName
                    width: parent.width
                    placeholder: "Name"
                    name: "Web app name"
                    maximumLength: 64
                    onEdited: bad = false
                    onAccepted: webUrl.take()
                }
                Field {
                    id: webUrl
                    width: parent.width
                    placeholder: "Address, like linear.app"
                    name: "Web app address"
                    maximumLength: 2048
                    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                    onEdited: bad = false
                    onAccepted: machine.addWebApp()
                }
                Item {
                    width: parent.width
                    height: Math.max(webHint.implicitHeight, webAdd.height)
                    Label {
                        id: webHint
                        anchors { left: parent.left; right: webAdd.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                        wrapMode: Text.Wrap
                        text: webName.bad ? "Give it a name with a letter or a number" : webUrl.bad ? "Only web addresses (http or https)" : "Opens in its own window from the launcher"
                        size: Theme.tFootnote
                        color: webName.bad || webUrl.bad ? Theme.orange : Theme.textTertiary
                    }
                    Button {
                        id: webAdd
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        height: Theme.sp(Theme.rowMark); size: Theme.tSub
                        kind: "primary"
                        text: machine.webBusy === "add" ? "Adding…" : "Add"
                        label: "Add this web app"
                        enabled: machine.webBusy === "" && webName.text.trim() !== "" && webUrl.text.trim() !== ""
                        onClicked: machine.addWebApp()
                    }
                }
            }
        }
        Repeater {
            model: machine.webApps
            SettingsRow {
                id: webRow
                required property var modelData
                label: modelData.name
                detail: modelData.host || "No address"
                Row {
                    spacing: Theme.s1
                    Button {
                        anchors.verticalCenter: parent.verticalCenter
                        height: Theme.sp(Theme.rowMark); size: Theme.tSub
                        kind: "quiet"
                        icon: "arrow-square-out"
                        text: "Open"
                        label: "Open " + webRow.modelData.name
                        onClicked: machine.openWebApp(webRow.modelData)
                    }
                    HoldPill {
                        anchors.verticalCenter: parent.verticalCenter
                        implicitHeight: Theme.sp(Theme.rowMark); size: Theme.tSub
                        text: machine.webBusy === "remove:" + webRow.modelData.slug ? "Removing…" : "Hold to remove"
                        settledText: "Removed"
                        enabled: machine.webBusy === ""
                        Accessible.name: "Hold to remove the web app " + webRow.modelData.name
                        onConfirmed: machine.removeWebApp(webRow.modelData)
                    }
                }
            }
        }
        SettingsRow {
            visible: machine.webOutcome !== ""
            label: machine.webOutcome
            Icon {
                name: machine.webBad ? "warning" : "check"
                size: Theme.sp(Theme.glyphS)
                color: machine.webBad ? Theme.orange : Theme.green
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
            detail: machine.profilePath !== "" ? "Saved: " + machine.profilePath.split("/").pop() : "Apps, screens, settings and shortcuts, without passwords"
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
