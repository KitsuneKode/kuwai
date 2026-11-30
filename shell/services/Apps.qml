pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import qs.config
import "appmatch.mjs" as Match

Singleton {
    id: root

    readonly property bool unit: Quickshell.env("KUWAI_SHELL_UNIT") === "1"
    readonly property string home: Quickshell.env("HOME") || "/"
    property real lastLaunchAt: 0
    property real lastUserLaunchAt: 0

    function safeDir(dir) {
        let d = String(dir || "").trim();
        if (d.startsWith("~/")) d = home + d.slice(1);
        else if (d === "~") d = home;
        return d.startsWith("/") ? d : home;
    }

    function command(cmd, dir) {
        if (!unit) return cmd;
        return ["systemd-run", "--user", "--collect", "--quiet", "--slice=app.slice",
                "--description=kuwai: opened from the shell",
                "--property=ExitType=cgroup", "--property=OOMScoreAdjust=500",
                "--property=StandardOutput=null", "--property=StandardError=null",
                "--working-directory=" + safeDir(dir), "--"].concat(cmd);
    }

    function run(cmd, dir) {
        if (!cmd || !cmd.length) return;
        lastLaunchAt = Date.now();
        const argv = Array.from(cmd, String);
        const scrub = { MALLOC_CONF: null };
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

    function stripFieldCodes(args) {
        const out = [];
        for (let i = 0; i < args.length; i++) {
            const a = String(args[i]);
            if (/^%[fFuUdDnNickvm]$/.test(a)) continue;
            out.push(a.replace(/%%/g, "%"));
        }
        return out;
    }

    function world() {
        return {
            tray: Tray.items,
            players: Mpris.players.values.filter(p => p).map(p => ({ desktopEntry: p.desktopEntry, identity: p.identity, canRaise: p.canRaise, player: p })),
            windows: Hyprland.toplevels.values.filter(t => t && t.lastIpcObject).map(t => ({ address: t.address, cls: t.lastIpcObject["class"] || "", initialClass: t.lastIpcObject.initialClass || "" }))
        };
    }
    function bringBack(entry) {
        const b = Match.bringBack(entry, world());
        if (b.how === "focus") { Hyprland.dispatch("hl.dsp.focus({window = 'address:0x" + String(b.window.address).replace(/^0x/, "") + "'})"); return true; }
        if (b.how === "tray") { b.item.activate(); return true; }
        if (b.how === "raise") { b.player.player.raise(); return true; }
        return false;
    }

    function launch(entry) {
        if (!entry || !entry.command || !entry.command.length) return;
        if (!entry.runInTerminal && bringBack({ id: entry.id, name: entry.name, startupClass: entry.startupClass })) { lastUserLaunchAt = Date.now(); return; }
        const cleaned = stripFieldCodes(entry.command);
        if (!cleaned.length) return;
        const cmd = entry.runInTerminal
            ? [Paths.bin + "/kuwai-term", "--title", String(entry.name || "Terminal"), "--"].concat(cleaned)
            : cleaned;
        lastUserLaunchAt = Date.now();
        run(cmd, entry.workingDirectory || "");
    }
}
