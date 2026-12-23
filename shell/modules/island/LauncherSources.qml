import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import "../../services/procrows.mjs" as ProcRows
import "../../services/calc.js" as Calc
import "../../services/appmatch.mjs" as AppMatch
import "../../services/appChange.mjs" as Change
import "../../services/sizes.mjs" as Sizes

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
    property var iconMemo: ({})
    function procIcon(p) {
        const logo = ProcRows.logo(ProcRows.title(p)) || ProcRows.logo(p.exe || p.name);
        if (logo) return String(Qt.resolvedUrl("../../assets/" + logo));
        for (const k of ProcRows.iconKeys(p)) {
            if (!(k in iconMemo)) {
                const e = DesktopEntries.heuristicLookup(k);
                iconMemo[k] = e && e.icon && ProcRows.sameApp(AppMatch.entryKeys(e), k) ? e.icon : NotifAdapters.iconSource(k.toLowerCase()) ? k.toLowerCase() : "";
            }
            if (iconMemo[k]) return iconMemo[k];
        }
        return "";
    }
    function procRow(p) {
        return { kind: "proc", proc: p, name: ProcRows.title(p), sub: ProcRows.sub(p), icon: procIcon(p), mark: ProcRows.mark(p), end: ProcRows.endKind(p) };
    }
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
    function runPkg(r, held) {
        const p = r.pkg;
        if (p.aur && !p.installed) { Updates.requestInstall(p.name); return; }
        const entry = p.installed && p.app && !held ? DesktopEntries.byId(p.app) : null;
        if (entry) { Island.close(); Apps.launch(entry); return; }
        if (p.installed && !held) return;
        const pic = Change.pictureOf(p, launcher.pkgHits);
        const seen = { id: p.flatpak ? p.id : p.name, title: p.name, icon: pic.icon ? NotifAdapters.iconSource(pic.icon) : "", app: pic.app, size: p.size || 0 };
        const done = p.flatpak ? Updates.change(p.installed ? "flatpak-remove" : "flatpak-add", p.installed ? p.id : p.repo + ":" + p.id, seen)
                               : Updates.change(p.installed ? "remove" : "add", p.name, seen);
        if (!done)
            launcher.pkgNote = Updates.running ? "An update is running: " + (p.installed ? "remove " : "install ") + p.name + " when it's done" : "Not enough free space to install " + p.name;
    }
    function pkgRow(p) {
        const where = p.flatpak ? "Flatpak · " + p.repo : p.aur ? (p.installed ? "AUR" : "AUR · ↵ reads its build files first") : p.repo;
        const weight = p.size ? " · " + Sizes.bytes(p.size) : p.aur && p.votes !== undefined ? " · " + p.votes + (p.votes === 1 ? " vote" : " votes") : "";
        const pic = Change.pictureOf(p, launcher.pkgHits);
        const entry = pic.app ? DesktopEntries.byId(pic.app) : null;
        return { kind: "pkg", pkg: p, name: p.name, icon: entry ? entry.icon : pic.icon,
                 sub: (p.installed ? "Installed · " : "") + where + (p.version ? " · " + p.version : "") + weight + (p.desc ? " · " + p.desc : ""),
                 glyph: p.installed ? "\u{f012c}" : "\u{f03d7}" };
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
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-pkgs", "search", "--stream", launcher.pkgQuery.trim()]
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
    property Timer procSoon: Timer { interval: 180; onTriggered: procs.refresh() }
    Timer { interval: 2500; repeat: true; running: launcher.showing && launcher.procMode && !launcher.procStaged && !launcher.holding && !procEnd.running; onTriggered: procs.refresh() }
    property Process procs: Process {
        property string requested: ""
        function refresh() {
            if (!launcher.showing || !launcher.procMode || launcher.procStaged || launcher.holding) return;
            if (running) { procSoon.restart(); return; }
            requested = launcher.procQuery;
            command = [Paths.bin + "/kuwai-procs", requested];
            running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (launcher.procStaged || !launcher.showing || !launcher.procMode || launcher.holding || procs.requested !== launcher.procQuery) return;
                try { launcher.procHits = JSON.parse(text) || []; } catch (e) { launcher.procHits = []; }
                launcher.procLoaded = true;
            }
        }
    }
    property Process procEnd: Process {
        property string who: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let r = {};
                try { r = JSON.parse(text); } catch (e) {}
                const why = String(r.why || "");
                launcher.procNote = r.ok && r.gone !== false ? "Ended " + procEnd.who
                    : r.ok ? procEnd.who + " is still running · hold Ctrl+↵ to force"
                    : "Couldn't end " + procEnd.who + (/session/.test(why) ? " · your session needs it" : /not yours/.test(why) ? " · it isn't yours"
                        : /another one|already/.test(why) ? " · it already ended" : /launcher/.test(why) ? " · it runs this launcher" : "");
                procSoon.restart();
            }
        }
    }
    function endProc(r, force, held) {
        if (!r || r.kind !== "proc" || procEnd.running) return;
        const p = r.proc, how = ProcRows.endKind(p);
        if (how === "none") {
            const note = r.name + (p.protected ? " · your session needs it" : p.pid ? " · it isn't yours" : " · its owner is hidden");
            if (launcher.procNote === note) launcher.say(note); else launcher.procNote = note;
            return;
        }
        if ((how === "hold" || force) && !held) return;
        procEnd.who = r.name;
        launcher.endedPid = p.pid;
        procEnd.command = [Paths.bin + "/kuwai-procs", "--end", String(p.pid)].concat(p.start ? ["--start", String(p.start)] : []).concat(force ? ["--force"] : []);
        procEnd.running = true;
    }
}
