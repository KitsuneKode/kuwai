pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root

    readonly property string bin: Paths.bin + "/kuwai-boot"
    property var targets: []
    property bool busy: false

    function refresh() { if (!lister.running) lister.running = true; }

    function restartInto(t) {
        if (busy || !t) return;
        if (Quickshell.env("KUWAI_DRYRUN") === "1") { Goodbye.run("reboot", [root.bin, "reboot", t.id]); return; }
        busy = true;
        preparer.target = t;
        preparer.command = [root.bin, "prepare", t.id];
        preparer.running = true;
    }

    Process {
        id: lister
        command: [root.bin, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim()) return;
                let found = [];
                try {
                    const d = JSON.parse(text);
                    found = (Array.isArray(d.targets) ? d.targets : []).slice(0, 3).map(t => ({ id: String(t.id), title: String(t.title) }));
                } catch (e) {
                    found = [];
                }
                if (JSON.stringify(found) !== JSON.stringify(root.targets)) root.targets = found;
            }
        }
    }

    Process {
        id: preparer
        property var target: null
        onExited: code => {
            root.busy = false;
            if (code === 0) Leaving.start("reboot", [root.bin, "reboot", preparer.target.id]);
            else {
                const t = preparer.target;
                Moments.failed({ key: "boot", label: Tr.t("Didn’t restart into {name}", { name: t.title }), still: Tr.t("Nothing changed, your apps are still open"), icon: "power", act: [Tr.t("Try again"), () => root.restartInto(t)] });
            }
        }
    }
}
