import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import "../../services/calc.js" as Calc

Item {
    id: sources
    required property var launcher
    readonly property var vaultData: Vault.copying ? { status: "copying" } : vault.item ? vault.item.snapshot : null
    function retryVault() { if (vault.item) vault.item.retry(); }
    Loader {
        id: vault
        active: sources.launcher.vaultLive
        onActiveChanged: if (!active && Vault.copying) Vault.cancel()
        sourceComponent: Item {
            id: session
            property var snapshot: null
            Connections {
                target: sources.launcher
                function onQueryChanged() { if (Vault.copying) Vault.cancel(); }
            }
            function retry() {
                if (inventory.running) return;
                snapshot = null;
                inventory.running = true;
            }
            Connections {
                target: Vault
                function onCopied() { if (sources.launcher.vaultLive) Island.close(); }
                function onFailed() { session.snapshot = { status: "failed" }; }
            }
            Process {
                id: inventory
                command: [Paths.bin + "/kuwai-vault", "list", "--json"]
                running: true
                stdout: StdioCollector {
                    onStreamFinished: {
                        try { session.snapshot = JSON.parse(text); }
                        catch (e) { session.snapshot = { status: "error" }; }
                    }
                }
            }
        }
    }
    Connections {
        target: Kura
        function onPeekAnsweredChanged() { sources.fillFiles(); }
        function onPeekHitsChanged() { sources.fillFiles(); }
    }
    function fillFiles() {
        if (launcher.kuraLive && Kura.peekAnswered && launcher.kuraRows.length < 3 && launcher.fileAsk.length >= 2 && launcher.fileFor !== launcher.fileAsk)
            fileSoon.restart();
    }
    readonly property string fxPath: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/kuwai/fx.json"
    property var fx: null
    FileView {
        id: fxFile
        path: sources.fxPath
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { const d = JSON.parse(text()); if (d && d.rates) sources.fx = { time: (d.time_last_update_unix || 0) * 1000, rates: d.rates }; } catch (e) {} }
    }
    Process {
        id: fxFetch
        command: ["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && curl -sf --max-time 6 --max-filesize 512K --proto =https https://open.er-api.com/v6/latest/USD -o \"$1.tmp\" && mv -f \"$1.tmp\" \"$1\"", "sh", sources.fxPath]
    }
    property alias fetching: fxFetch.running
    readonly property var calc: {
        const q = launcher.query.trim().replace(/×/g, "*").replace(/÷/g, "/").replace(/,/g, ".");
        if (!/^[\d\s+\-*/().%^]+$/.test(q) || !/\d/.test(q) || !/[+\-*/%^]/.test(q)) return null;
        try {
            const v = Function('"use strict"; return (' + q.replace(/\^/g, "**") + ");")();
            if (typeof v !== "number" || !isFinite(v)) return null;
            return { expr: q, value: Math.round(v * 1e10) / 1e10 };
        } catch (e) { return null; }
    }
    property Timer fileSoon: Timer {
        interval: Theme.durFast + Theme.s5
        onTriggered: {
            if (launcher.todoMode || launcher.webBang || launcher.mode !== "search" || launcher.fileAsk.length < 2) return;
            if (!launcher.kuraDown && (!Kura.peekAnswered || launcher.kuraRows.length >= 3)) return;
            files.gen = ++launcher.fileGen;
            files.ask = launcher.fileAsk;
            files.running = false;
            files.running = true;
        }
    }
    property Process files: Process {
        property int gen: 0
        property string ask: ""
        command: ["sh", "-c", "cd \"$HOME\" && timeout 1.5 fd --hidden --ignore-case --max-results 8 --max-depth 6 --exclude node_modules --exclude .cache --exclude .git --exclude .local/share/Steam --exclude .npm --exclude .cargo --exclude .rustup --exclude '**/kuwai-data/*.json' -- \"$1\" 2>/dev/null", "sh", launcher.fileAsk]
        stdout: StdioCollector {
            onStreamFinished: {
                if (files.gen !== launcher.fileGen) return;
                launcher.fileFor = files.ask;
                launcher.fileHits = text.split("\n").filter(x => x).map(rel => {
                    const isDir = rel.endsWith("/");
                    const clean = rel.replace(/\/$/, "");
                    const cut = clean.lastIndexOf("/");
                    return { kind: "file", path: launcher.home + "/" + clean, dir: isDir, name: cut >= 0 ? clean.slice(cut + 1) : clean,
                             sub: "~/" + (cut >= 0 ? clean.slice(0, cut) : ""), glyph: isDir ? "\u{f024b}" : "\u{f0214}" };
                });
            }
        }
    }
    property Timer qalcSoon: Timer { interval: 140; onTriggered: { qalc.running = false; launcher.qalcFor = launcher.query; qalc.running = true; } }
    property Process qalc: Process {
        command: ["sh", "-c", "timeout 1.5 qalc -t -- \"$1\" 2>/dev/null", "sh", launcher.calcQuery.trim().replace(/^=\s*/, "")]
        stdout: StdioCollector {
            onStreamFinished: {
                launcher.qalcOut = Calc.qalcAnswer(launcher.qalcFor, text);
            }
        }
    }
    property Timer pkgSoon: Timer {
        interval: 350
        onTriggered: {
            if (launcher.pkgQuery.trim().length < 2) { launcher.pkgHits = []; return; }
            pkgSearch.running = false;
            launcher.pkgFresh = true;
            launcher.pkgDone = false;
            pkgSearch.running = true;
        }
    }
    function mergePkgs(by) {
        const repo = by.repo || [];
        const names = {};
        for (const p of repo) names[p.name] = true;
        return repo.concat((by.aur || []).filter(p => !names[p.name])).concat(by.flatpak || []);
    }
    function takePkgLine(line) {
        let ev = null;
        try { ev = JSON.parse(line); } catch (e) { return; }
        if (ev && ev.done) { launcher.pkgDone = true; launcher.pkgLoaded = true; return; }
        if (!ev || !ev.source || !Array.isArray(ev.rows)) return;
        const by = launcher.pkgFresh ? {} : Object.assign({}, launcher.pkgBy);
        launcher.pkgFresh = false;
        by[ev.source] = ev.rows;
        launcher.pkgBy = by;
        launcher.pkgHits = sources.mergePkgs(by);
        launcher.pkgLoaded = true;
    }
    property Process pkgSearch: Process {
        command: [Paths.bin + "/kuwai-pkgs", "search", "--stream", launcher.pkgQuery.trim()]
        stdout: SplitParser { onRead: line => sources.takePkgLine(line) }
        onExited: {
            launcher.pkgDone = true;
            if (launcher.pkgFresh && !launcher.pkgHits.length) launcher.pkgNote = "Couldn't search packages";
            launcher.pkgFresh = false;
            launcher.pkgLoaded = true;
        }
    }
    property Timer extSoon: Timer {
        interval: 250
        onTriggered: {
            if (!launcher.extProvider) return;
            extRun.running = false;
            extRun.command = [Paths.bin + "/kuwai-ext", "query", launcher.extProvider.name, launcher.extQuery];
            extRun.running = true;
        }
    }
    property Process extRun: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                try { launcher.extHits = JSON.parse(text) || []; } catch (e) { launcher.extHits = []; }
                launcher.extLoaded = true;
            }
        }
    }
}
