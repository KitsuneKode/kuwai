import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "firmware.mjs" as Firmware
import "jobs.mjs" as Jobs

Scope {
    id: root

    property bool running: false
    property bool unplugged: false
    property var firmware: []
    property real firmwareAt: 0
    property string firmwareBusy: ""
    property string firmwareNote: ""
    property bool firmwareFailed: false
    property bool firmwareRestart: false
    onUnpluggedChanged: if (!unplugged) checkFirmware(false)
    function checkFirmware(force) {
        if (fwChecker.running || running || !Firmware.due(firmwareAt, Date.now(), unplugged, !!force)) return;
        fwChecker.running = true;
    }
    Process {
        id: fwChecker
        command: Firmware.checkArgs()
        stdout: StdioCollector { onStreamFinished: root.firmware = Firmware.parse(text) }
        onExited: root.firmwareAt = Date.now()
    }
    function updateFirmware(id) {
        const args = Firmware.applyArgs(Paths.bin + "/kuwai-job", id);
        if (!args.length || firmwareBusy !== "" || running || unplugged || !firmware.some(d => d.id === id)) return false;
        firmwareBusy = id;
        firmwareNote = "";
        firmwareFailed = false;
        firmwareRestart = false;
        fwStarter.command = args;
        fwStarter.running = true;
        return true;
    }
    function watchFirmware() { if (!fwWatcher.running) fwWatcher.running = true; }
    Process {
        id: fwStarter
        stdout: StdioCollector {
            onStreamFinished: {
                if (Firmware.started(text)) { root.watchFirmware(); return; }
                root.firmwareBusy = "";
                root.firmwareFailed = true;
                root.firmwareNote = "Couldn't start the firmware update. Try again when you're ready.";
            }
        }
    }
    Process {
        id: fwWatcher
        command: [Paths.bin + "/kuwai-job", "status", "firmware"]
        stdout: StdioCollector {
            onStreamFinished: {
                const job = Jobs.parse(text);
                if (Jobs.running(job)) { root.firmwareBusy = job.label; fwAgain.restart(); return; }
                root.firmwareBusy = "";
                if (!Jobs.unseen(job)) return;
                const out = Firmware.outcome(job, root.firmware);
                root.firmwareNote = out.note;
                root.firmwareFailed = !out.ok;
                root.firmwareRestart = out.restart;
                fwAck.running = true;
                root.checkFirmware(true);
            }
        }
    }
    Timer { id: fwAgain; interval: 1000; onTriggered: root.watchFirmware() }
    Process { id: fwAck; command: [Paths.bin + "/kuwai-job", "ack", "firmware"] }
}
