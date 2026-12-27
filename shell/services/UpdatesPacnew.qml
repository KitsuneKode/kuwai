import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    required property string bin
    property var pacnew: []
    property var pacnewChoice: ({})
    property string pacnewResult: ""
    property bool pacnewBusy: false
    readonly property int pacnewChosen: Object.keys(pacnewChoice).length
    function loadPacnew() { if (!pacnewLister.running) pacnewLister.running = true; }
    function choosePacnew(path, action) {
        const c = Object.assign({}, pacnewChoice);
        if (c[path] === action) delete c[path]; else c[path] = action;
        pacnewChoice = c;
    }
    function applyPacnew() {
        const items = Object.keys(pacnewChoice).map(p => ({ path: p, action: pacnewChoice[p] }));
        if (!items.length || pacnewBusy) return;
        pacnewBusy = true;
        pacnewResult = "";
        pacnewApplier.command = [root.bin.replace(/kuwai-update$/, "kuwai-pacnew"), "apply", JSON.stringify(items)];
        pacnewApplier.running = true;
    }
    Process {
        id: pacnewLister
        running: true
        command: [root.bin.replace(/kuwai-update$/, "kuwai-pacnew"), "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                let l = [];
                try { l = JSON.parse(text); } catch (e) {}
                root.pacnew = l;
                const c = {};
                for (const it of l) if (it.rec === "keep" || it.rec === "take") c[it.path] = it.rec;
                root.pacnewChoice = c;
            }
        }
    }
    Process {
        id: pacnewApplier
        stdout: StdioCollector {
            onStreamFinished: {
                let r = {};
                try { r = JSON.parse(text); } catch (e) {}
                root.pacnewBusy = false;
                const failed = r.failed || [];
                root.pacnewResult = r.ok ? (r.done || 0) + " configuration files reviewed"
                    : failed.length ? failed.length + " choices couldn’t be applied. Review the files again."
                    : "The changes weren’t applied. Check your password and try again.";
                root.loadPacnew();
            }
        }
    }
}
