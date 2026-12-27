import QtQuick
import qs.config
import qs.components.ui
import qs.services
import "../../../services/tileMarks.mjs" as Marks
import "../launcherModes.mjs" as Modes
import "launcherKeys.mjs" as LK

ContextMenu {
    id: rowMenu
    required property var host
    property Item row: null
    property var what: ({})
    readonly property bool dock: what.kind === "dock"
    readonly property var subject: dock ? what.items[host.dockSel] : what
    readonly property var app: dock ? subject?.entry : what.kind === "app" ? what.entry : null
    readonly property bool pinned: !!app && (Settings.launcherPins || []).includes(app.id)
    readonly property bool full: !!app && !pinned && host.installedPins.length >= 8
    readonly property bool vault: what.kind === "vault"
    readonly property bool file: what.kind === "file"
    readonly property bool kura: what.kind === "kura"
    readonly property bool todo: what.kind === "todoDone" || what.kind === "todoReopen"
    readonly property string aim: LK.targetOf(subject)
    readonly property var copied: LK.copyOf(subject)
    readonly property bool boundHere: subject?.kind === "bind" || (subject?.kind === "action" && !!KeyBinds.byAid[Marks.actionAid(subject.action)])
    target: row || host
    bounds: host
    title: vault ? "Bitwarden" : app?.name || what.name || ""
    trigger.enabled: false

    function openFor(item, x, y) {
        if (!item || item.header || item.tips) return;
        what = item.modelData;
        row = item;
        popup(x, y);
    }
    onRowChanged: if (!row) close()

    ContextMenuItem {
        text: rowMenu.vault ? "Copy password" : rowMenu.dock && rowMenu.app ? "Open " + rowMenu.app.name : Modes.verbOf(rowMenu.what) || "Open"
        glyph: rowMenu.what.kind === "todoDone" ? "\u{f012c}" : rowMenu.what.kind === "todoReopen" ? "\u{f054c}" : "\u{f03cc}"
        shortcut: Modes.commitOf(rowMenu.what) === "hold" ? "Hold ↵" : "↵"
        onTriggered: rowMenu.row?.activate()
    }
    ContextMenuItem {
        visible: Modes.removable(rowMenu.what)
        text: "Remove"
        glyph: "\u{f0a7a}"
        shortcut: "Hold Ctrl+↵"
        variant: "destructive"
        onTriggered: { rowMenu.host.current = rowMenu.row.index; rowMenu.host.holdForce = true; rowMenu.host.focusField(); }
    }
    ContextMenuItem { visible: rowMenu.vault; text: "Copy username"; shortcut: "Alt+↵"; onTriggered: rowMenu.host.runVault(rowMenu.what, false, true) }
    ContextMenuItem { visible: rowMenu.vault; text: "Copy code"; shortcut: "Ctrl+↵"; onTriggered: rowMenu.host.runVault(rowMenu.what, true, false) }
    ContextMenuItem {
        visible: !!LK.shareableFile(rowMenu.what) && !Saver.sessionAway && !Notifs.sharing && Clipboard.recSince <= 0
        text: "Send to phone…"
        onTriggered: rowMenu.host.offerFile(rowMenu.what)
    }
    ContextMenuItem {
        visible: rowMenu.what.kind === "worktree"
        text: rowMenu.what.projectWindow ? "Return to project" : "Open project…"
        shortcut: "Ctrl+↵"
        onTriggered: rowMenu.host.openProject(rowMenu.what)
    }
    ContextMenuItem {
        visible: rowMenu.what.kind === "worktree"
        text: "Review project…"
        onTriggered: rowMenu.host.openProject(rowMenu.what, true)
    }
    ContextMenuItem {
        visible: rowMenu.what.kind === "worktree" && !!rowMenu.what.focusable
        text: "Open terminal"
        onTriggered: rowMenu.host.openTree(rowMenu.what)
    }
    ContextMenuItem { visible: rowMenu.file; text: "Open enclosing folder"; glyph: "\u{f024b}"; shortcut: "Ctrl+↵"; onTriggered: rowMenu.host.fileFolder(rowMenu.what) }
    ContextMenuItem { visible: !!rowMenu.app; text: "Open another window"; glyph: "\u{f05af}"; shortcut: "Ctrl+↵"; onTriggered: rowMenu.host.hands.another(rowMenu.subject) }
    ContextMenuItem { visible: !!rowMenu.app; text: "Open in an empty workspace"; glyph: "\u{f0570}"; shortcut: "Ctrl+0"; onTriggered: rowMenu.host.hands.inWorkspace(rowMenu.subject, 0) }
    ContextMenuItem { visible: rowMenu.what.kind === "window"; text: "Close window"; glyph: "\u{f0156}"; shortcut: "Ctrl+Shift+W"; onTriggered: rowMenu.host.hands.closeWindow(rowMenu.what) }
    ContextMenuItem {
        visible: !!rowMenu.app
        shortcut: "Ctrl+Shift+P"
        text: rowMenu.pinned ? "Unpin from launcher" : rowMenu.full ? "Unpin an app first" : "Pin to launcher"
        enabled: !rowMenu.full
        glyph: "\u{f0403}"
        onTriggered: rowMenu.host.togglePin(rowMenu.app)
    }
    ContextMenuItem { visible: rowMenu.aim !== ""; text: rowMenu.host.hands.aliases.some(a => a.target === rowMenu.aim) ? "Change alias…" : "Add alias…"; glyph: "\u{f0cb6}"; shortcut: "Ctrl+Shift+A"; onTriggered: rowMenu.host.hands.assign("alias", rowMenu.subject) }
    ContextMenuItem { visible: rowMenu.aim !== ""; text: rowMenu.boundHere || KeyBinds.ownFor(rowMenu.aim) ? "Change shortcut…" : "Add shortcut…"; glyph: "\u{f030c}"; shortcut: "Ctrl+Shift+K"; onTriggered: rowMenu.host.hands.assign("keys", rowMenu.subject) }
    ContextMenuItem { visible: rowMenu.todo; text: "Focus for 25 minutes"; glyph: "\u{f13ab}"; onTriggered: { Timers.start(1500, rowMenu.what.name); Island.close(); } }
    ContextMenuItem { visible: rowMenu.todo; text: "Remind me…"; glyph: "\u{f009a}"; onTriggered: rowMenu.host.enterMode("remind me in 30m to " + rowMenu.what.name) }
    ContextMenuItem { visible: rowMenu.todo || rowMenu.what.kind === "todoRetry"; text: "Open inbox"; glyph: "\u{f0219}"; onTriggered: { Notes.open(); Island.close(); } }
    ContextMenuItem { visible: rowMenu.what.kind === "calc" && rowMenu.what.name !== "…"; text: "Pin result"; shortcut: "Ctrl+↵"; glyph: "\u{f0403}"; onTriggered: rowMenu.host.pinCalc(rowMenu.what) }
    ContextMenuItem { visible: rowMenu.what.kind === "note"; text: "Open inbox"; glyph: "\u{f0219}"; onTriggered: { Notes.open(); Island.close(); } }
    ContextMenuItem { visible: rowMenu.todo || (!!rowMenu.copied.text && !rowMenu.file && !rowMenu.kura); text: rowMenu.todo ? "Copy task" : "Copy " + rowMenu.copied.what; glyph: "\u{f018f}"; shortcut: "Ctrl+C"; onTriggered: rowMenu.host.hands.copyRow(rowMenu.subject) }
    ContextMenuItem { visible: rowMenu.file; text: "Copy path"; glyph: "\u{f018f}"; shortcut: "Alt+↵"; onTriggered: rowMenu.host.copyPath(rowMenu.what) }
    ContextMenuItem { visible: rowMenu.kura && !!rowMenu.what.onDisk; text: "Show in folder"; glyph: "\u{f024b}"; shortcut: "Ctrl+↵"; onTriggered: rowMenu.host.kuraFolder(rowMenu.what) }
    ContextMenuItem { visible: rowMenu.kura; text: rowMenu.what.onDisk ? "Copy path" : "Copy text"; glyph: "\u{f018f}"; shortcut: "Alt+↵"; onTriggered: rowMenu.host.kuraCopy(rowMenu.what) }
}
