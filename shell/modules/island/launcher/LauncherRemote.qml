import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.modules.island
import "launcherKeys.mjs" as LK

Scope {
    id: remote
    function open(target) {
        const t = LK.splitTarget(target);
        if (t.kind === "app") {
            const entry = DesktopEntries.byId(t.id);
            if (!entry) { Apps.failed(t.id); return; }
            Island.used(entry.id);
            Apps.launch(entry);
        } else if (t.kind === "setting") Island.openSettings(t.id);
        else if (t.kind === "action") {
            actions.active = true;
            const a = actions.item.list.find(x => (x.was || x.name) === t.id);
            if (!a) { Apps.failed(t.id); return; }
            Island.used("action:" + t.id);
            a.run();
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const m = /^kuwai-launch:(.+)$/.exec(String(event.data || ""));
            if (m) remote.open(m[1]);
        }
    }
    LazyLoader {
        id: actions
        LauncherActions {
            launcher: QtObject {
                function enterMode(prefix) { Island.openWith(prefix); }
                function agentHere(name) { Apps.run([Paths.bin + "/kuwai-agent", name, "", ""]); }
            }
        }
    }
}
