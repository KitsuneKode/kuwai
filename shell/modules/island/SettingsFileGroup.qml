import QtQuick
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui
import qs.services

SettingsGroup {
    id: group
    required property var settings
    title: "Your settings"
    readonly property var changed: Settings.changedOn("")
    property var files: []
    property string chosen: ""
    property string exported: ""
    property string trouble: ""
    property var preview: null
    property var done: null
    function run(kind, args) {
        if (work.running) return;
        trouble = "";
        work.kind = kind;
        work.command = [Paths.bin + "/kuwai-settings"].concat(args);
        work.running = true;
    }
    function look() { run("files", ["files"]); }
    function counted(n) { return n === 1 ? "1 setting" : n + " settings"; }
    function heard(kind, code, text) {
        let got = null;
        try { got = JSON.parse(text); } catch (e) {}
        if (code !== 0 || got === null) {
            trouble = kind === "export" ? "Couldn’t save the file" : kind === "files" ? "" : "Couldn’t read that file. Nothing changed";
            chosen = "";
            return;
        }
        if (kind === "files") files = got;
        else if (kind === "export") { exported = got.path; done = null; Qt.callLater(look); }
        else if (kind === "preview") preview = got;
        else { done = got; chosen = ""; preview = null; }
    }
    Component.onCompleted: look()
    property Process worker: Process {
        id: work
        property string kind: ""
        stdout: StdioCollector { id: said }
        onExited: code => group.heard(kind, code, said.text)
    }

    SettingsRow {
        label: "Changed settings"
        detail: group.changed.length ? group.counted(group.changed.length) + " not at the default" : "Everything is at its default"
        Button { visible: group.changed.length > 0; height: Theme.sp(Theme.rowMark); size: Theme.tSub; text: "Show"; label: "Show changed settings"; onClicked: group.settings.searchText = "changed" }
    }
    SettingsRow {
        label: "Export settings"
        detail: group.exported ? "Saved as " + group.exported.replace(/^.*\//, "") : "Every choice in one file. Not your passwords, screens or shortcuts"
        Button { visible: group.exported !== ""; height: Theme.sp(Theme.rowMark); size: Theme.tSub; text: "Show file"; onClicked: Apps.open(group.exported.replace(/\/[^/]*$/, "")) }
        Button { height: Theme.sp(Theme.rowMark); size: Theme.tSub; text: "Export"; enabled: !work.running; onClicked: group.run("export", ["export"]) }
    }
    SettingsRow {
        label: "Import settings"
        detail: group.trouble ? group.trouble
            : group.done ? "Imported. " + (group.done.later ? "Keyboard, mouse and window choices apply after you log in again. " : "") + "Your old settings are kept"
            : group.files.length ? "Choose a file" : "Put an exported file in Documents or Downloads"
        Button {
            visible: !!group.done && !!group.done.before
            height: Theme.sp(Theme.rowMark); size: Theme.tSub; text: "Put mine back"
            onClicked: group.run("import", ["import", group.done.before])
        }
        Button { height: Theme.sp(Theme.rowMark); size: Theme.tSub; text: "Look again"; onClicked: group.look() }
    }
    Repeater {
        model: group.files.length
        SettingsRow {
            id: file
            required property int index
            readonly property var from: group.files[index] || ({ path: "", name: "", folder: "", at: 0 })
            readonly property bool ready: asked && group.preview.changes + group.preview.later > 0
            readonly property bool asked: group.chosen === from.path && !!group.preview
            lead: Component { Icon { name: "file-text"; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary } }
            label: from.name
            detail: !asked ? from.folder + ", " + Dates.shortDate(new Date(from.at))
                : group.preview.changes + group.preview.later === 0 ? "Same as what you have now"
                : "Changes " + group.counted(group.preview.changes + group.preview.later) + (group.preview.skipped ? ". " + group.preview.skipped + " it can’t use are left out" : "")
            Button {
                height: Theme.sp(Theme.rowMark); size: Theme.tSub
                primary: file.ready
                text: file.ready ? "Import" : "Check"
                label: text + " " + file.from.name
                onClicked: {
                    if (file.ready) { group.run("import", ["import", file.from.path]); return; }
                    group.preview = null;
                    group.chosen = file.from.path;
                    group.run("preview", ["import", file.from.path, "--dry-run"]);
                }
            }
        }
    }
    SettingsRow {
        label: "Reset all settings"
        detail: "Your pins, names and lists stay. You can undo it"
        Button { height: Theme.sp(Theme.rowMark); size: Theme.tSub; text: "Reset all"; enabled: group.changed.length > 0; onClicked: Settings.resetAll(group.changed) }
    }
}
