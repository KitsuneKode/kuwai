import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import "../../../services/launcherCatalog.mjs" as Catalog
import "../../../services/links.mjs" as Links

Item {
    id: cat
    required property var owner
    property var shippedItems: []
    property var userItems: []
    property var state: ({})
    property bool loaded: false

    readonly property string shippedPath: Paths.root + "/shell/config/launcherCatalog.json"
    readonly property string userPath: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/kuwai/launcher-catalog.json"

    FileView {
        path: cat.shippedPath
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: cat.shippedItems = Catalog.parseCatalog(text(), false)
        onLoadFailed: cat.shippedItems = []
    }
    FileView {
        path: cat.userPath
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: cat.userItems = Catalog.parseCatalog(text(), true)
        onLoadFailed: cat.userItems = []
    }

    function refresh() {
        if (!probe.running) probe.running = true;
    }

    Connections {
        target: cat.owner
        function onShowingChanged() {
            if (cat.owner.showing) cat.refresh();
        }
    }
    Connections {
        target: Updates
        function onRunningChanged() {
            if (!Updates.running && cat.loaded) cat.refresh();
        }
    }

    Process {
        id: probe
        command: [Paths.bin + "/kuwai-catalog-state"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (parsed && typeof parsed === "object") {
                        cat.state = parsed;
                        cat.loaded = true;
                    }
                } catch (e) {}
            }
        }
    }

    function sectionsFor(query) {
        return Catalog.buildCatalogSections(shippedItems, userItems, state, query);
    }

    function run(row, held) {
        if (!row || row.kind !== "catalog") return false;
        if (row.checked) {
            owner.say(row.group === "Install" ? "Already installed" : "Already set up");
            return false;
        }
        const a = row.action || {};
        if (row.destructive && !held) return false;
        if (a.type === "pkg-add") {
            const seen = { id: a.pkg, title: row.title || a.pkg, icon: "", app: "" };
            if (!Updates.change("add", a.pkg, seen))
                owner.say(Updates.running ? "Wait for the current update to finish" : "Not enough free space to install " + (row.title || a.pkg));
            return true;
        }
        if (a.type === "pkg-remove") {
            const seen = { id: a.pkg, title: row.title || a.pkg, icon: "", app: "" };
            if (!Updates.change("remove", a.pkg, seen))
                owner.say("Wait for the current update to finish");
            return true;
        }
        if (a.type === "aur-add") {
            Updates.requestInstall(a.pkg);
            return true;
        }
        if (a.type === "flatpak-add") {
            const seen = { id: a.id || a.ref, title: row.title || a.id, icon: "", app: "" };
            if (!Updates.change("flatpak-add", a.ref, seen))
                owner.say(Updates.running ? "Wait for the current update to finish" : "Not enough free space to install " + (row.title || a.id));
            return true;
        }
        if (a.type === "flatpak-remove") {
            const seen = { id: a.id, title: row.title || a.id, icon: "", app: "" };
            if (!Updates.change("flatpak-remove", a.id, seen))
                owner.say("Wait for the current update to finish");
            return true;
        }
        if (a.type === "panel") {
            Qt.callLater(() => Island.open(a.panel, Island.screen, "key"));
            return true;
        }
        if (a.type === "kuwai") {
            Island.close();
            Apps.run([Paths.bin + "/kuwai", ...(a.args || [])]);
            return true;
        }
        if (a.type === "terminal-kuwai") {
            Island.close();
            Apps.run([Paths.bin + "/kuwai-term", "--title", row.name.slice(0, 48), "--", Paths.bin + "/kuwai", ...(a.args || [])]);
            return true;
        }
        if (a.type === "run") {
            Island.close();
            Apps.run(a.argv || []);
            return true;
        }
        if (a.type === "url") {
            if (Links.safeLink(a.url)) { Apps.open(a.url); Island.close(); }
            return true;
        }
        return false;
    }
}
