pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.config
import "appmatch.mjs" as Match
import "appsLaunch.mjs" as AppsLaunch

Singleton {
    id: root

    readonly property bool unit: Quickshell.env("KUWAI_SHELL_UNIT") === "1"
    readonly property string home: Quickshell.env("HOME") || "/"
    property real lastLaunchAt: 0
    property real lastUserLaunchAt: 0

    function safeDir(dir) {
        return AppsLaunch.safeDir(dir, home);
    }

    function command(cmd, dir, wait) {
        if (!unit) return cmd;
        return ["systemd-run", "--user", "--collect", "--quiet", "--expand-environment=no", "--slice=app.slice",
                "--description=kuwai: opened from the shell"].concat(wait ? ["--property=Type=exec"] : []).concat([
                "--property=ExitType=cgroup", "--property=OOMScoreAdjust=500",
                "--property=OOMPolicy=continue",
                "--property=UnsetEnvironment=ELECTRON_RUN_AS_NODE ELECTRON_NO_ASAR ELECTRON_NO_ATTACH_CONSOLE ELECTRON_ENABLE_LOGGING ELECTRON_ENABLE_STACK_DUMPING ELECTRON_LOG_FILE NODE_OPTIONS KUWAI_ROOT KUWAI_SHELL_ROOT",
                "--property=StandardOutput=null", "--property=StandardError=null",
                "--property=WorkingDirectory=" + AppsLaunch.workingDirectoryProp(dir, home), "--"]).concat(cmd);
    }

    function run(cmd, dir) {
        if (!cmd || !cmd.length) return;
        lastLaunchAt = Date.now();
        const argv = Array.from(cmd, String);
        const scrub = { QV4_JIT_CALL_THRESHOLD: null, KUWAI_ROOT: null, KUWAI_SHELL_ROOT: null, MALLOC_CONF: null, __GL_SHADER_DISK_CACHE_PATH: null, ELECTRON_RUN_AS_NODE: null, ELECTRON_NO_ASAR: null, ELECTRON_NO_ATTACH_CONSOLE: null, ELECTRON_ENABLE_LOGGING: null, ELECTRON_ENABLE_STACK_DUMPING: null, ELECTRON_LOG_FILE: null, NODE_OPTIONS: null };
        if (unit || !dir) Quickshell.execDetached({ command: command(argv, dir), environment: scrub });
        else Quickshell.execDetached({ command: argv, workingDirectory: safeDir(dir), environment: scrub });
    }

    function open(target) {
        if (!target) return;
        lastUserLaunchAt = Date.now();
        run(["xdg-open", String(target)]);
    }

    function openText(path, title) {
        if (!path) return;
        lastUserLaunchAt = Date.now();
        run([Paths.bin + "/kuwai-term", "--title", String(title || "Notes"), "--",
             "sh", "-c", 'f="$1"; mkdir -p "$(dirname "$f")" && [ -e "$f" ] || : > "$f"; set -- ${VISUAL:-${EDITOR:-nvim}}; exec "$@" "$f"', "sh", String(path)]);
    }

    function stripFieldCodes(args, meta) {
        return AppsLaunch.cleanExecArgs(args, meta);
    }

    function world() {
        return {
            tray: Tray.items,
            players: Mpris.players.values.filter(p => p).map(p => ({ desktopEntry: p.desktopEntry, identity: p.identity, canRaise: p.canRaise, player: p })),
            windows: Hyprland.toplevels.values.filter(t => t && t.lastIpcObject).map(t => ({ address: t.address, cls: t.lastIpcObject["class"] || "", initialClass: t.lastIpcObject.initialClass || "", workspace: t.lastIpcObject.workspace?.name }))
        };
    }
    function bringBack(entry) {
        const b = Match.bringBack(entry, world());
        if (b.how === "focus") {
            const addr = String(b.window.address || "").replace(/^0x/i, "");
            if (!/^[0-9a-fA-F]+$/.test(addr)) return "";
            if (Match.entryKeys(entry).includes("obsidian") && b.window.workspace !== "special:notes")
                Hyprland.dispatch("hl.dsp.window.move({window = 'address:0x" + addr + "', workspace = 'special:notes'})");
            Hyprland.dispatch("hl.dsp.focus({window = 'address:0x" + addr + "'})");
            return "focus";
        }
        if (b.how === "tray") { b.item.activate(); return "tray"; }
        if (b.how === "raise") { b.player.player.raise(); return "raise"; }
        return "";
    }

    property var backing: null
    Timer {
        id: backCheck
        interval: 2000
        onTriggered: {
            const b = root.backing;
            root.backing = null;
            if (b && !Match.windowFor(b.who, root.world().windows)) root.start(b.entry);
        }
    }

    function failed(name, entry) {
        Moments.failed({ key: "open", label: "Couldn’t open " + (name || "the app"), icon: "app-window",
                         still: entry ? "Everything else is as you left it" : "It has nothing to start. Reinstalling it usually helps",
                         act: entry ? ["Try again", () => root.start(entry)] : undefined });
    }

    Component {
        id: starter
        Process {
            property string name
            property var entry: null
            onExited: code => { if (code !== 0) root.failed(name, entry); destroy(); }
        }
    }

    function start(entry) {
        const name = String(entry.name || "");
        const cleaned = stripFieldCodes(entry.command, { name: entry.name, icon: entry.icon, id: entry.id });
        if (!cleaned.length) { failed(name); return; }
        const cmd = entry.runInTerminal
            ? [Paths.bin + "/kuwai-term", "--title", String(entry.name || "Terminal"), "--"].concat(cleaned)
            : cleaned;
        const dir = entry.workingDirectory || "";
        lastUserLaunchAt = Date.now();
        if (!unit) { run(cmd, dir); return; }
        lastLaunchAt = lastUserLaunchAt;
        const scrub = { QV4_JIT_CALL_THRESHOLD: null, KUWAI_ROOT: null, KUWAI_SHELL_ROOT: null, MALLOC_CONF: null, __GL_SHADER_DISK_CACHE_PATH: null, ELECTRON_RUN_AS_NODE: null, ELECTRON_NO_ASAR: null, ELECTRON_NO_ATTACH_CONSOLE: null, ELECTRON_ENABLE_LOGGING: null, ELECTRON_ENABLE_STACK_DUMPING: null, ELECTRON_LOG_FILE: null, NODE_OPTIONS: null };
        const p = starter.createObject(root, { name: name, entry: entry, command: command(cmd, dir, true), environment: scrub });
        if (!p) { run(cmd, dir); return; }
        p.running = true;
    }

    function launch(entry) {
        if (!entry || !entry.command || !entry.command.length) return;
        if (!entry.runInTerminal) {
            const who = { id: entry.id, name: entry.name, startupClass: entry.startupClass };
            const how = bringBack(who);
            if (how) {
                lastUserLaunchAt = Date.now();
                if (how !== "focus") { backing = { who: who, entry: entry }; backCheck.restart(); }
                return;
            }
        }
        start(entry);
    }
}
