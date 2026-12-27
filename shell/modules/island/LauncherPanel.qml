import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "panelSize.mjs" as PanelSize
import "../../services/links.mjs" as Links
import "../../services/calc.js" as Calc
import "../../services/appmatch.mjs" as AppMatch
import "../../services/keynav.mjs" as Nav
import "../../services/switcher.mjs" as Windows
import "../../services/calcTape.mjs" as CalcTape
import "../../services/readline.mjs" as Readline
import "../../services/symbols.mjs" as Symbols
import "../../services/kuraClient.mjs" as K
import "../../services/launcherSearch.mjs" as WebSearch
import "../../services/tileMarks.mjs" as Marks
import "../../services/shortcutMeta.mjs" as SM
import "launcherModes.mjs" as Modes
import "launcher/launcherKeys.mjs" as LK
import "launcher"

FocusScope {
    id: launcher
    focus: true

    property string query: ""
    readonly property bool showing: Island.panel === "launcher"
    onShowingChanged: if (!showing) {
        if (mode === "vault") field.text = "";
        sources.fileSoon.stop(); sources.qalcSoon.stop(); sources.pkgSoon.stop(); sources.extSoon.stop();
        if (holdPill) holdPill.end();
        hands.reset();
    }
    readonly property bool todoMode: /^\s*todos?(?:\s|$)/i.test(query)
    LauncherTodos { id: todos; owner: launcher }
    LauncherCatalog { id: catalog; owner: launcher }
    property alias catalogStage: catalog.state
    LauncherSkills { id: skills; owner: launcher }
    property alias skillStage: skills.stage
    function runCatalog(r, held) { catalog.run(r, held); }
    property var tasks: []
    function taskRows(items, next, done) {
        const rows = items.map(it => {
            const pane = it.pane || {}, thread = it.t3 || {}, hook = it.hook || {};
            const project = pane.project || (thread.project !== "No project" && thread.project) || hook.project
                || String(pane.where || hook.cwd || "").split("/").filter(Boolean).pop() || "";
            const first = next && next.key === it.key;
            const status = it.word || "Working";
            const model = String(thread.model || hook.model || pane.model || "").slice(0, 96);
            return { kind: "task", key: it.key, agent: it.agent, priority: !!first, name: it.title || project || it.agent,
                sub: [status, project, it.agent, model].filter(Boolean).join(" · "), glyph: "\u{f0e7b}",
                also: "agent task project " + model.replace(/(\d)[-_](\d)/g, "$1.$2") + (first ? " return resume next away attention" : "") };
        });
        if (!next && done > 0) rows.unshift({ kind: "task", priority: true, name: "Review finished work",
            sub: done + (done === 1 ? " task finished" : " tasks finished") + " since you checked Agents",
            glyph: "\u{f0e7b}", also: "return resume next away attention" });
        return rows;
    }
    function returnToTask(key) {
        const screenName = Island.screen;
        const item = key && Agents.items.find(it => it.key === key);
        if (item) {
            Island.close();
            if (Agents.go(item)) return;
        }
        Island.open("agents", screenName, "key");
    }
    function workspaceContext(ws) {
        if (!ws || ws.id <= 0) return "";
        return ["workspace " + Windows.workspaceLabel(ws.id), ws.monitor && ws.monitor.name].filter(Boolean).join(" · ");
    }

    readonly property string home: Quickshell.env("HOME") || ""
    property var fileHits: []
    property string fileFor: ""
    property int fileGen: 0
    onQueryChanged: {
        fileGen++;
        const wantFiles = !/^\s*todos?(?:\s|$)/i.test(query) && (Modes.searchesFiles(query) || !!kuraAsk) && !webBang;
        if (!wantFiles || query.trim() === "" || fileAsk.length < 2) { fileHits = []; fileFor = ""; }
        if (!recalling) tapeSel = -1;
        hands.searchAt = -1;
        if (wantFiles) sources.fileSoon.restart(); else sources.fileSoon.stop();
        if (hasQalc && !calcHit && Calc.looksLikeMath(calcQuery)) sources.qalcSoon.restart();
        else { sources.qalcSoon.stop(); qalcOut = ""; qalcFor = ""; }
    }
    property var vaultFixture: null
    readonly property bool vaultLive: showing && mode === "vault" && !Vault.blocked && !vaultFixture
    Connections {
        target: Vault
        function onBlockedChanged() { if (Vault.blocked && launcher.mode === "vault") field.text = "pw "; }
    }
    function runVault(r, ctrl, alt) {
        if (!vaultLive || !r || !results.some(item => item.rowKey === r.rowKey)) return;
        if (r.kind === "vaultRetry") sources.retryVault();
        else Vault.request(r, Modes.vaultField(!!ctrl, !!alt));
    }
    readonly property var kuraAsk: !todoMode && Modes.modeOf(query) === "search" && !webBang ? K.peekOf(query) : null
    readonly property bool kuraOnly: !!kuraAsk && kuraAsk.only
    readonly property string fileAsk: mode === "vault" ? "" : (kuraAsk ? kuraAsk.text : query).trim()
    readonly property bool kuraLive: Island.panel === "launcher" && !!kuraAsk
    readonly property bool kuraDown: Kura.phase === "missing" || Kura.phase === "error"
    readonly property var kuraRows: Kura.peekHits.slice(0, kuraOnly ? K.PEEK_MORE : K.PEEK_LIMIT)
        .map(h => K.launcherRow(h, launcher.home, Date.now()))
    readonly property var mergedFiles: kuraDown ? fileHits
        : K.mergeFileRows(kuraRows, kuraRows.length < 3 ? fileHits : [], kuraOnly ? K.PEEK_MORE : K.PEEK_LIMIT)
    readonly property var fileRows: {
        const jump = kuraRows.length > 0 ? K.shioriJumpRow(fileAsk, kuraRows.length) : null;
        return jump ? mergedFiles.concat([jump]) : mergedFiles;
    }
    onKuraLiveChanged: Qt.callLater(syncKura)
    onKuraAskChanged: Qt.callLater(syncKura)
    onKuraDownChanged: if (kuraDown && kuraAsk) sources.fileSoon.restart()
    function syncKura() {
        if (kuraLive && kuraAsk) Kura.peek(kuraAsk.text, kuraAsk.only);
        else Kura.peekEnd();
    }
    Component.onDestruction: Kura.peekEnd()
    readonly property bool choosingModel: /^\s*>\s*models?(?:\s|$)/i.test(query)
    readonly property var agentModels: choosingModel && have.devin ? Modes.agentModels(Island.agentCatalog) : []
    readonly property bool needsCatalog: choosingModel && !!have.devin && Island.panel === "launcher"
    onNeedsCatalogChanged: if (needsCatalog) Island.listAgentModels()
    function agentHere(name, model) {
        const t = Hyprland.activeToplevel;
        const pid = t && t.lastIpcObject && t.lastIpcObject.pid ? String(t.lastIpcObject.pid) : "";
        Island.close();
        Apps.run([Paths.bin + "/kuwai-agent", name, pid, model || ""]);
    }
    property int current: 0
    readonly property int rowH: Theme.sp(50)
    readonly property int maxRows: PanelSize.launcherRows(rowH)
    readonly property int footH: Theme.sp(52) + (Settings.largerTargets ? Theme.s4 : 0)

    implicitWidth: Theme.panelM
    implicitHeight: PanelSize.launcherHeight(rowH, footH)

    function frecency(id) { return Island.frecency(id); }
    function used(id) { Island.used(id); }
    function actionKey(a) { return "action:" + (a.was || a.name); }

    property var pinOrder: []
    readonly property var installedPins: (Settings.launcherPins || []).filter(p => apps.some(a => a.id === p))
    function togglePin(entry) {
        const pins = Settings.launcherPins || [], id = entry?.id;
        if (!id) return;
        const drop = pins.includes(id);
        const next = drop ? pins.filter(p => p !== id) : [...installedPins, id];
        if (next.length > 8) { say("Unpin an app first"); return; }
        if (Settings.set("launcherPins", next)) {
            if (query) pinOrder = next;
            say((drop ? "Unpinned " : "Pinned ") + entry.name);
        }
        focusField();
    }
    readonly property var apps: DesktopEntries.applications.values.filter(e => !e.noDisplay)
    readonly property var have: Island.launcherHave
    Component.onCompleted: Island.ensureLauncherCaps()
    readonly property var actions: launcherActions.list
    readonly property alias hands: hands
    LauncherSources {
        id: sources
        launcher: launcher
    }
    LauncherActions {
        id: launcherActions
        launcher: launcher
    }

    readonly property var calcHit: {
        const h = Calc.evaluate(calcQuery, sources.fx);
        if (h && (h.pending || h.rates) && (!sources.fx || Date.now() - sources.fx.time > 12 * 3600 * 1000) && !sources.fetching)
            Qt.callLater(() => { sources.fetching = true; });
        return h;
    }
    readonly property bool hasQalc: Island.launcherHasQalc
    readonly property var bindRows: KeyBinds.index.map(x => LK.bindRow(x.e))
    property string qalcFor: ""
    property string qalcOut: ""
    readonly property string mode: Modes.modeOf(query)
    readonly property bool calcMode: mode === "calc"
    readonly property var calc: mode === "vault" ? null : sources.calc
    readonly property string calcQuery: mode === "vault" ? "" : calcMode ? CalcTape.resolve(query, Island.calcTape) : query
    readonly property var calcRow: calcHit && !calcHit.pending
        ? { kind: "calc", card: true, name: calcHit.value, sub: calcHit.expr + " =", note: calcHit.note || "" }
        : calcHit && calcHit.pending ? { kind: "calc", card: true, name: "…", sub: calcHit.expr + " =", note: calcHit.note }
        : qalcOut && qalcFor === query ? { kind: "calc", card: true, name: qalcOut, sub: calcQuery.trim().replace(/^=\s*/, "") + " =", note: "" }
        : null
    readonly property var modes: Modes.PICKER.map(id => ({ name: Modes.MODES[id].title, sub: Modes.MODES[id].sub, prefix: Modes.MODES[id].prefix, glyph: Modes.MODES[id].glyph }))

    readonly property bool pkgMode: mode === "pkg"
    readonly property string pkgQuery: pkgMode ? Modes.bodyOf(query) : ""
    property var pkgHits: []
    property var pkgBy: ({})
    property bool pkgLoaded: false
    property bool pkgDone: true
    property bool pkgFresh: false
    property string pkgNote: ""
    onPkgNoteChanged: say(pkgNote)
    onPkgQueryChanged: { pkgNote = ""; pkgLoaded = false; if (pkgMode) sources.pkgSoon.restart(); }
    function runPkg(r, held) { sources.runPkg(r, held); }
    readonly property var providers: Island.launcherProviders
    readonly property var extProvider: {
        if (todoMode || mode === "vault") return null;
        const m = query.match(/^(\w+)\s+\S/);
        return m ? providers.find(p => p.prefix === m[1]) || null : null;
    }
    readonly property string extQuery: extProvider ? query.replace(/^\w+\s+/, "") : ""
    property var extHits: []
    property bool extLoaded: false
    property bool extPinned: false
    onExtQueryChanged: { if (extPinned) return; extLoaded = false; if (extProvider) sources.extSoon.restart(); }
    readonly property bool procMode: mode === "proc"
    readonly property bool shellMode: mode === "shell"
    readonly property string shellQuery: shellMode ? Modes.bodyOf(query).trim() : ""
    readonly property var webHit: mode === "search" ? WebSearch.webSearchFor(query, Settings.searchEngine) : null
    readonly property bool webBang: !!webHit && webHit.bang !== ""
    readonly property int powerLead: 1200
    property string pickerChoice: ""
    readonly property bool pickerMode: mode === "emoji" || mode === "glyph"
    readonly property string pickTab: Modes.pickerTabOf(query, pickerChoice)
    readonly property int tabsH: pickerMode ? Theme.sp(48) : 0
    function pickTabTo(id) {
        if (!pickerMode || id === pickTab) return;
        pickerChoice = id;
        const tab = Modes.PICKER_TABS.find(t => t.id === id);
        if (tab) say(tab.label);
        const text = Modes.switchPicker(query, id);
        const at = field.cursorPosition - (field.text.length - text.length);
        field.text = text;
        field.cursorPosition = Math.max(1, Math.min(text.length, at));
    }
    onPickerModeChanged: if (!pickerMode) pickerChoice = ""
    readonly property string procQuery: procMode ? Modes.bodyOf(query) : ""
    function focusField() { field.forceActiveFocus(); }
    function enterMode(prefix) { field.text = prefix; field.cursorPosition = prefix.length; field.forceActiveFocus(); }
    property int tapeSel: -1
    property bool recalling: false
    function calcExpr(r) { return String(r.sub || "").replace(/\s*=\s*$/, ""); }
    function copyCalc(value) {
        Quickshell.execDetached(["wl-copy", "--", String(value).replace(/,(?=\d{3})/g, "")]);
        Moments.show({ kind: "copied", glyph: "copy", label: "Copied", value: String(value), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function pinCalc(r) {
        if (!r || r.kind !== "calc" || r.name === "…") return;
        Island.pinCalc(calcExpr(r), r.name);
        Island.close();
    }
    function recall(d) {
        const tape = Island.calcTape;
        if (!tape.length) return;
        const i = Math.max(-1, Math.min(tape.length - 1, tapeSel + d));
        recalling = true;
        field.text = i < 0 ? "= " : "= " + tape[i].expr;
        field.cursorPosition = field.text.length;
        recalling = false;
        tapeSel = i;
    }
    function calcKeys(event) {
        const k = event.key, ctrl = event.modifiers & Qt.ControlModifier;
        const r = results[current];
        if (ctrl && (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_P)) { if (!event.isAutoRepeat) pinCalc(r); return true; }
        if ((k === Qt.Key_Up || k === Qt.Key_Down) && !ctrl && Island.calcTape.length) { recall(k === Qt.Key_Up ? 1 : -1); return true; }
        return false;
    }
    property Item holdPill: null
    property bool holdForce: false
    readonly property Item running: runningSlot.item
    onProcQueryChanged: aimRunning()
    function aimRunning() {
        if (!running) return;
        Running.setFilter(procQuery);
        running.openKey = "";
        running.settle();
    }
    function aimList(key, what) { if (running) running.aim(key, what); }
    function runningKey(e) {
        if (!running || e.key === Qt.Key_Home || e.key === Qt.Key_End) return false;
        const tab = Nav.tabStep(e.key, e.modifiers);
        if (!tab) return running.key(e);
        running.step(tab === "next" ? Qt.Key_Down : Qt.Key_Up);
        return true;
    }
    readonly property var verbs: Modes.VERBS
    property int menuAt: -1
    function offerFile(row) {
        const path = LK.shareableFile(row);
        const target = Island.screen;
        if (!target || !path || Saver.sessionAway || Notifs.sharing || Clipboard.recSince > 0) return;
        Island.close();
        Island.phoneFile(target, path);
    }
    function fileFolder(r) { Apps.open(r.dir ? r.path : r.path.slice(0, r.path.lastIndexOf("/"))); Island.close(); }
    function copyPath(r) { Quickshell.execDetached(["wl-copy", "--", r.path]); Island.close(); }
    function kuraFolder(r) { if (r.onDisk) Kura.reveal(r.hit); }
    function kuraCopy(r) { if (r.onDisk) Kura.copyPath(r.hit); else Kura.copyText(r.hit); Island.close(); }
    readonly property var timerRow: {
        const m = /^(?:timer\s+)?(\d+(?:\.\d+)?\s*(?:h|hr|hours?|m|min|mins|minutes?|s|sec|secs|seconds?)(?:\s*\d+\s*(?:m|min|s|sec))?|\d+:\d{2})(?:\s+(.+))?$/i.exec(query.trim());
        if (!m) { const t = /^timer\s+(\d+)(?:\s+(.+))?$/i.exec(query.trim()); if (!t) return null; return { secs: +t[1] * 60, name: t[2] || "" }; }
        const secs = Timers.parse(m[1]);
        return secs > 0 ? { secs: secs, name: m[2] || "" } : null;
    }

    readonly property var remindRow: /^(remind\b|in\s+\d|tomorrow\s+\d)/i.test(query.trim()) ? Reminders.parse(query) : null
    readonly property var alarmRow: /^alarm\s+\d/i.test(query.trim()) ? Alarms.parse(query) : null
    readonly property string noteText: { const m = /^note\s+(.+)$/i.exec(query.trim()); return m ? m[1] : ""; }
    readonly property bool pomoRow: /^(pomodoro|pomo)$/i.test(query.trim())

    function score(needle, name, others) {
        return AppMatch.scoreMatch(needle, name, others);
    }

    readonly property var searchableApps: apps.map(e => ({ entry: e, fields: [e.genericName, (e.keywords || []).join(" "), e.id] }))
    property var windowSnap: []
    readonly property int windowCount: Hyprland.toplevels.values.length
    onWindowCountChanged: if (showing) snapWindows()
    function snapWindows() {
        windowSnap = Hyprland.toplevels.values.map(t => {
            const o = t.lastIpcObject || {};
            const ws = t.workspace;
            const cls = String(o.class || "");
            return { toplevel: t, title: String(t.title || ""), cls: cls, app: cls ? DesktopEntries.heuristicLookup(cls) : null, context: workspaceContext(ws),
                     wsName: ws ? "workspace " + Windows.workspaceLabel(ws.id) : "" };
        });
    }
    readonly property var results: mode === "search" ? Modes.slotRows(plainResults) : Modes.keyRows(plainResults)
    property bool settling: false
    readonly property var held: ({ rows: [] })
    readonly property var plainResults: settling ? held.rows : (held.rows = findRows())
    function ask(text) {
        settling = true;
        query = text;
        settling = false;
    }
    function findRows() {
        if (todoMode) return todos.rows;
        const q = query.trim().toLowerCase();
        const out = [];
        const section = (title, rows) => { if (rows.length) out.push({ kind: "header", name: title }, ...rows); };
        if (mode === "vault") return Modes.vaultRows(vaultFixture || sources.vaultData, query, Vault.blocked);
        if (extProvider) {
            const p = extProvider;
            if (!extLoaded) out.push({ kind: "tips", name: "", sub: "Asking " + p.title + "…", tips: [] });
            else section(p.title, extHits.map(h => ({ kind: "ext", name: h.title, sub: h.sub || (h.url ? h.url : ""), glyph: h.glyph || p.glyph || "\u{f0349}", ext: h })));
            return out;
        }
        if (calcMode) {
            if (calcRow) section("Calculator", [calcRow]);
            else out.push({ kind: "tips", name: "Try", tips: ["12 × 7", "100 + 10%", "10 km to miles", "20 usd to yen", "6 mi + 376 yd to m"],
                            sub: launcher.hasQalc ? "" : "Install libqalculate for anything else (sqrt, dates, any unit)" });
            return out;
        }
        if (mode === "modes") {
            const n = query.slice(1).trim().toLowerCase();
            if (choosingModel) {
                const needle = n.replace(/^models?\s*/, "");
                const models = agentModels.filter(m => Modes.commandMatch(needle, m.name, m.id));
                if (models.length) section("Start here · Devin", models);
                else out.push({ kind: "tips", name: "", sub: !have.devin ? "Install Devin CLI to choose a hosted model"
                    : !Island.agentCatalog ? "Checking available models…" : !agentModels.length ? "Check your Devin sign-in, then try again" : "No model matches", tips: [] });
                return out;
            }
            const hit = x => (!x.need || launcher.have[x.need]) && Modes.commandMatch(n, x.name, x.sub, x.also);
            section("Resume", tasks.filter(t => n ? hit(t) : t.priority));
            section("Modes", modes.filter(hit).map(m => ({ kind: "mode", name: m.name, sub: m.sub, glyph: m.glyph, prefix: m.prefix })));
            section("Run", actions.filter(hit).map(a => ({ kind: "action", action: a, name: a.name, sub: a.sub, glyph: a.glyph, mark: a.mark, brand: a.brand })));
            const catModes = catalog.sectionsFor(n);
            for (const g of ["Install", "Remove", "Set up", "Update"]) section(g, catModes[g]);
            section("Settings", settingRows(n));
            section("Keyboard shortcuts", n ? SM.searchIndex(KeyBinds.index, n).map(x => LK.bindRow(x.e)) : bindRows);
            return out;
        }
        if (pkgMode) {
            const n = pkgQuery.trim();
            if (pkgNote) out.push({ kind: "tips", name: "", sub: pkgNote, tips: [], note: true });
            if (n.length < 2) out.push({ kind: "tips", name: "", prefix: "+ ", sub: "Type a package name: Arch, the AUR and Flatpak", tips: ["+ firefox", "+ ripgrep", "+ obs"] });
            else if (!pkgLoaded) out.push({ kind: "tips", name: "", sub: "Searching…", tips: [] });
            else if (!pkgHits.length && pkgDone) return out;
            else {
                section("Arch", pkgHits.filter(p => !p.aur && !p.flatpak).map(sources.pkgRow));
                section("AUR", pkgHits.filter(p => p.aur).map(sources.pkgRow));
                section("Flatpak", pkgHits.filter(p => p.flatpak).map(sources.pkgRow));
                if (!pkgDone) out.push({ kind: "tips", name: "", sub: "Searching…", tips: [] });
            }
            return out;
        }
        if (shellMode) {
            if (shellQuery) section("Shell", [{ kind: "shell", name: shellQuery, sub: "Run in terminal", cmd: shellQuery, glyph: "$" }]);
            else out.push({ kind: "tips", name: "", prefix: "$ ", sub: "Run a shell command in a terminal", tips: ["htop", "git status", "df -h"] });
            return out;
        }
        if (procMode) return out;
        if (mode === "skill") {
            if (!skills.note) section("Skills", skills.rows(skills.ask, true, 80));
            return out;
        }
        if (pickerMode) {
            const tab = pickTab;
            const emo = tab === "emoji", sym = tab === "symbols";
            if (tab === "glyphs") Glyphs.wantGlyphs = true; else Glyphs.wantEmoji = true;
            const body = Modes.bodyOf(query);
            const picks = !body.trim() ? Glyphs.recentPicks().filter(p => Modes.tabOfPick(p) === tab) : [];
            const picked = new Set(picks.map(p => p.ch));
            if (!sym && (emo ? Glyphs.emojiMissing : Glyphs.glyphsMissing))
                out.push({ kind: "tips", name: "", sub: (emo ? "Emoji" : "Glyphs") + " list isn't installed yet", tips: [] });
            section("Recent", picks.map(launcher.pickRow));
            if (sym) {
                section("Symbols", Symbols.searchSymbols(body, 60).filter(x => !picked.has(x.ch)).map(launcher.symbolRow));
                return out;
            }
            const hits = Glyphs.search(emo ? Glyphs.emoji : Glyphs.glyphs, body, 60).filter(e => !picked.has(e.ch));
            const symbols = emo && body.trim() ? Symbols.searchSymbols(body, 8).map(launcher.symbolRow) : [];
            const codeFirst = Symbols.codepointQuery(body) !== null;
            if (codeFirst) section("Symbols", symbols);
            section(emo ? "Emoji" : "Glyphs", hits.map(e => ({ kind: emo ? "emoji" : "glyph", name: e.name, sub: emo ? "Emoji" : "Nerd Font glyph", ch: e.ch, glyph: e.ch })));
            if (!codeFirst) section("Symbols", symbols);
            return out;
        }
        if (kuraOnly) {
            if (fileRows.length) section(kuraAsk.text ? "Files" : "Recent", fileRows);
            else if (!kuraDown && !Kura.peekAnswered) out.push({ kind: "tips", name: "", sub: "Searching…", tips: [] });
            else if (!kuraAsk.text) out.push({ kind: "tips", name: "", sub: "Type a file, screenshot, meeting or dictation", tips: [] });
            if (q.startsWith("/")) section("Skills", skills.rows(kuraAsk.text, false, 3));
            return out;
        }
        if (!q) {
            section("Resume", tasks.filter(t => t.priority));
            const top = Modes.topApps(apps, pinOrder, id => launcher.frecency(id));
            const name = top.some(x => x.pinned) ? (top.every(x => x.pinned) ? "Pinned" : "Pinned & frequent") : "Frequent";
            if (top.length >= 3) section(name, [{ kind: "dock", name, items: top }]);
            else section(name, top);
            const frequent = actions.filter(a => !a.need || launcher.have[a.need])
                .sort((a, b) => frecency(launcher.actionKey(b)) - frecency(launcher.actionKey(a))).slice(0, 3);
            section("Actions", [commandBrowser, ...frequent.map(a => ({ kind: "action", action: a, name: a.name, sub: a.sub, glyph: a.glyph, mark: a.mark, brand: a.brand }))]);
            section("All applications", apps.slice().sort((a, b) => a.name.localeCompare(b.name))
                                            .map(e => ({ kind: "app", entry: e, name: e.name, sub: e.genericName || e.comment || "", icon: e.icon })));
            return out;
        }
        if (webBang && webHit) {
            section("Web", [{ kind: "web", name: webHit.title, sub: webHit.label + "  ·  " + webHit.bang, url: webHit.url, glyph: "\u{f059f}" }]);
            return out;
        }
        const appsHit = [], winHit = [], actHit = [];
        if (/^(?:commands?|command palette|browse commands|actions|modes)$/.test(q))
            actHit.push(Object.assign({}, commandBrowser, { rank: launcher.powerLead, lead: launcher.powerLead }));
        const resume = /^(?:return|resume|next|away|attention)$/.test(q);
        if (resume) section("Resume", tasks.filter(t => t.priority));
        for (const candidate of searchableApps) {
            const e = candidate.entry;
            const m = score(q, e.name, candidate.fields);
            if (m) appsHit.push({ kind: "app", entry: e, name: e.name, pos: m.pos, sub: e.genericName || e.comment || "", icon: e.icon, rank: AppMatch.blendFrecency(m.score, frecency(e.id), 75) });
        }
        for (const w of windowSnap) {
            const cls = w.cls;
            const app = w.app;
            const context = w.context;
            const m = /^workspace \d+$/.test(q)
                ? (w.wsName === q ? { score: launcher.powerLead, pos: [] } : null)
                : score(q, w.title, [cls, app ? app.name : "", context]);
            if (m) winHit.push({ kind: "window", toplevel: w.toplevel, name: w.title || cls, pos: m.pos, sub: [app ? app.name : cls, context].filter(Boolean).join(" · "), icon: app ? app.icon : cls.toLowerCase(), rank: m.score * 0.85 });
        }
        const power = Modes.powerHits(q);
        for (const a of actions) {
            if (a.need && !launcher.have[a.need]) continue;
            const m = score(q, a.name, [a.sub, a.also || ""]);
            const lead = a.power && power.indexOf(a.power) >= 0 ? launcher.powerLead - power.indexOf(a.power) : 0;
            if (m || lead) actHit.push({ kind: "action", action: a, name: a.name, pos: m ? m.pos : [], sub: a.sub, glyph: a.glyph, mark: a.mark, brand: a.brand, lead: lead, rank: (m ? AppMatch.blendFrecency(m.score * 0.9, frecency(launcher.actionKey(a)), 35) : 0) + lead });
        }
        const found = q.length < 2 ? [] : SM.searchIndex(KeyBinds.index, q, Modes.isChord(q) ? 0 : SM.chordQuery(q) ? 280 : appsHit.length || winHit.length || actHit.length ? 550 : 280);
        const bindHit = found.slice(0, 12).map(x => Object.assign(LK.bindRow(x.e), { score: x.score, rank: AppMatch.blendFrecency(x.score * 0.85, frecency("bind:" + x.e.aid), 35) }));
        if (Modes.isChord(q)) section("Keyboard shortcuts", bindHit.slice(0, 8));
        const known = hands.aliases.find(a => a.alias === q);
        const named = known ? hands.rowFor(known.target) : null;
        const all = [...appsHit, ...winHit, ...actHit, ...(Modes.isChord(q) ? [] : bindHit.filter(r => r.score >= 800))];
        const bestRank = all.reduce((b, r) => Math.max(b, r.rank - (r.lead || 0)), 0);
        const keep = r => r.lead > 0 || r.rank - (r.lead || 0) >= bestRank * 0.35;
        const by = rows => rows.filter(keep).sort((a, b) => b.rank - a.rank);
        if (calcRow) section("Calculator", [calcRow]);
        if (timerRow) section("Timer", [{ kind: "timer", name: "Start a " + Timers.label(timerRow.secs) + " timer" + (timerRow.name ? " · " + timerRow.name : ""), sub: "In the island, with a ring", glyph: "\u{f13ab}", secs: timerRow.secs, label: timerRow.name }]);
        if (remindRow) section("Reminder", [{ kind: "remind", name: "Remind me " + Reminders.when(remindRow.at) + " · " + remindRow.text, sub: "In the island and as a notification", glyph: "\u{f009a}" }]);
        if (alarmRow) section("Alarm", [{ kind: "alarm", name: "Alarm " + (Dates.dayOffset(alarmRow.at) === 0 ? Dates.time(alarmRow.at) : Dates.weekdayTime(alarmRow.at)) + (alarmRow.label !== "Alarm" ? " · " + alarmRow.label : ""), sub: Alarms.canWake ? "Wakes the laptop if it's asleep" : "Rings when the laptop is awake (Settings → Time & Alarms to wake it)", glyph: "\u{f0020}" }]);
        if (noteText) section("Note", [{ kind: "note", name: "Note “" + noteText + "”", sub: "Added to " + Notes.file.replace(Quickshell.env("HOME"), "~"), glyph: "\u{f0219}", text: noteText }]);
        if (pomoRow) section("Focus", [{ kind: "pomo", name: Timers.pomo ? "Stop the pomodoro" : "Start a pomodoro", sub: "25 min work · 5 min break · ×4, then 15", glyph: "\u{f13ab}" }]);
        const topTarget = LK.targetOf(named);
        const top = topTarget ? all.find(r => LK.targetOf(r) === topTarget) || named : Modes.topHit(q, all);
        if (top) section("Top hit", [top]);
        if (!resume && q.length >= 2) section("Tasks", tasks.filter(t => Modes.commandMatch(q, t.name, t.sub, t.also)).slice(0, 4));
        section("Applications", by(appsHit).filter(r => r !== top).slice(0, 8));
        section("Windows", by(winHit).filter(r => r !== top).slice(0, 5));
        const acts = by(actHit).filter(r => r !== top).slice(0, 4);
        section("Actions", acts);
        const shownAids = [top, ...acts].map(r => r && r.kind === "action" ? Marks.actionAid(r.action) : "");
        if (!Modes.isChord(q)) section("Keyboard shortcuts", bindHit.filter(r => r !== top && shownAids.indexOf(r.aid) < 0).slice(0, top && top.kind !== "bind" ? 3 : 5));
        if (q.length >= 2 && !Modes.isChord(q)) {
            const cat = catalog.sectionsFor(q);
            for (const g of ["Install", "Remove", "Set up", "Update"]) section(g, cat[g].slice(0, 6));
        }
        if (q.length >= 3 && !Modes.isChord(q)) section("Skills", skills.rows(q, false, 3));
        section("Files", fileRows);
        if (q.length >= 3) section("Settings", settingRows(q).slice(0, 3));
        if (!calcRow && !timerRow && !remindRow && !alarmRow && !noteText && !pomoRow && !appsHit.length && !Modes.isChord(q) && /^[\w.+-]{2,}$/.test(query.trim())) section("Install", [{ kind: "findpkg", name: "Find “" + query.trim() + "” to install", sub: "Arch, AUR and Flatpak", glyph: "\u{f03d7}" }]);
        if (!calcRow && !timerRow && !remindRow && !alarmRow && !noteText && !pomoRow && webHit) section("Web", [{ kind: "web", name: webHit.title, sub: webHit.label, url: webHit.url, glyph: "\u{f059f}" }]);
        return out;
    }
    readonly property var commandBrowser: ({ kind: "mode", name: "Browse commands", sub: "Type > for actions and settings", glyph: ">", prefix: ">" })
    function settingRows(q) {
        const jumps = Modes.settingsJumps(q).map(launcher.jumpRow);
        if (q.length < 3) return jumps;
        const matches = [];
        const hits = SettingsIndex.find(q, 8);
        const page = hits.find(h => !h.row && h.section.label.toLowerCase() === q);
        if (page) hits.unshift(page);
        for (const hit of hits) {
            const s = hit.section, row = hit.row;
            if (matches.some(m => m.page === s.id)) continue;
            const jump = jumps.find(j => j.page === s.id);
            if (!row && jump) { matches.push(jump); continue; }
            matches.push({ kind: "setting", name: row ? row.label : s.label,
                sub: s.elsewhere ? "Opens " + s.label : row ? ["Settings", s.label, row.group].filter(Boolean).join(" · ") : "Settings",
                glyph: s.glyph, page: s.id, control: row });
        }
        return matches.concat(jumps.filter(j => !matches.some(m => m.page === j.page)));
    }
    function jumpRow(j) { return { kind: "setting", name: j.name, sub: j.sub, glyph: j.glyph, page: j.page }; }
    function symbolRow(sym) { return { kind: "symbol", name: sym.name, sub: sym.code, ch: sym.ch, glyph: sym.ch }; }
    function pickRow(p) {
        const tab = Modes.tabOfPick(p);
        if (tab === "glyphs") { const g = Glyphs.glyphs.find(x => x.ch === p.ch); return { kind: "glyph", name: g ? g.name : p.code, sub: "Nerd Font glyph", ch: p.ch, glyph: p.ch }; }
        return { kind: p.symbol ? "symbol" : "emoji", name: p.name, sub: p.symbol ? p.code : "Emoji", ch: p.ch, glyph: p.ch };
    }
    function isRow(r) { return !!r && r.kind !== "header" && r.kind !== "tips"; }
    property int dockSel: 0
    readonly property var dockRow: results.find(r => r.kind === "dock") || null
    readonly property bool onDock: !!results[current] && results[current].kind === "dock"
    onDockRowChanged: dockSel = 0
    readonly property int firstRow: results.findIndex(r => launcher.isRow(r))
    readonly property int selectable: results.filter(r => launcher.isRow(r)).length
    readonly property var tipsRow: results.find(r => r.kind === "tips" && r.tips && r.tips.length > 0) || null
    property int tipSel: -1
    onTipsRowChanged: tipSel = -1
    function tipText(t) { return (tipsRow && tipsRow.prefix !== undefined ? tipsRow.prefix : "= ") + t.replace(/^! /, "").replace("×", "*"); }
    function tryTip(t) { field.text = tipText(t); field.cursorPosition = field.text.length; field.forceActiveFocus(); }
    readonly property string spoken: Modes.spokenOf({ rows: results, current: current, dockSel: dockSel, tipSel: selectable ? -1 : tipSel, empty: emptyText })
    readonly property string emptyText: selectable === 0 && query.trim() !== "" && !calcMode && !procMode && !results.some(r => r.kind === "tips" && !!r.sub)
        ? emptyNote || "No results for “" + query.trim() + "”" : ""
    function say(text) { if (showing && text) Announce.say(text, { key: "launcher-note" }); }
    readonly property string emptyNote: {
        if (mode === "vault") return Saver.sessionAway ? "Logins hidden while away" : Notifs.sharing ? "Hidden while sharing your screen" : "No matching logins";
        if (pkgMode && pkgLoaded && pkgDone && !pkgHits.length && pkgQuery.trim().length >= 2) return "No package matches “" + pkgQuery.trim() + "”";
        if (mode === "skill" && (skills.note || skills.ask)) return skills.note || "No skill matches “" + skills.ask + "”";
        return "";
    }
    property string chosen: ""
    property string chosenQuery: ""
    function identity(r) {
        if (!r || !isRow(r)) return "";
        return r.kind + ":" + (r.entry?.id || r.hit?.id || r.toplevel?.address || r.path || r.key || r.name);
    }
    function remember() {
        if (results[current]?.kind.startsWith("vault")) return;
        chosen = identity(results[current]);
        chosenQuery = query;
    }
    function reveal() { if (current >= 0) list.positionViewAtIndex(current, ListView.Contain); }
    onResultsChanged: {
        if (chosen && query === chosenQuery && mode === "search") {
            const at = results.findIndex(r => identity(r) === chosen);
            if (at >= 0) { current = at; Qt.callLater(reveal); return; }
        }
        chosen = "";
        current = results.findIndex(r => launcher.isRow(r));
        list.positionViewAtBeginning();
    }

    function arrive() {
        pinOrder = (Settings.launcherPins || []).slice();
        tasks = taskRows(Agents.items, Agents.next, Agents.head.done);
        snapWindows();
        if (Island.prefill) { field.text = Island.prefill; field.cursorPosition = field.text.length; Island.prefill = ""; }
        else field.text = "";
    }
    function reopened() {
        chosen = "";
        arrive();
        current = results.findIndex(r => launcher.isRow(r));
        list.positionViewAtBeginning();
        field.forceActiveFocus();
        refocusSoon.restart();
    }
    Timer { id: refocusSoon; interval: 0; onTriggered: if (Island.panel === "launcher" && !field.activeFocus) field.forceActiveFocus() }

    function openActions() {
        if (footer.quick) { footer.openQuick(); return; }
        if (current < 0 || !isRow(results[current])) return;
        reveal();
        hands.menu.openFor(list.itemAtIndex(current));
    }
    function run(r) {
        if (!r) return;
        if (r.kind.startsWith("todo")) { todos.run(r); return; }
        if (r.kind.startsWith("vault")) { runVault(r, false, false); return; }
        hands.note(r);
        if (r.kind === "bind") { hands.runBind(r, false); return; }
        if (r.kind === "skill") { skills.copy(r); Island.close(); return; }
        if (r.kind === "agentModel") { agentHere("devin", r.id); return; }
        if (r.kind === "task") { returnToTask(r.key); return; }
        if (r.kind === "ext") {
            if (r.ext.url) { if (Links.safeLink(r.ext.url)) Apps.open(r.ext.url); }
            else if (r.ext.run) Apps.run(r.ext.run);
            Island.close();
            return;
        }
        if (r.kind === "pkg") { runPkg(r, false); return; }
        if (r.kind === "catalog") { runCatalog(r, false); return; }
        if (r.kind === "emoji" || r.kind === "glyph" || r.kind === "symbol") {
            Glyphs.used(r.ch);
            Quickshell.execDetached(["sh", "-c", "sleep 0.18; exec \"$1\" paste-text \"$2\"", "sh", Paths.bin + "/kuwai-clip", r.ch]);
        } else if (r.kind === "mode") {
            enterMode(r.prefix);
            return;
        } else if (r.kind === "calc") {
            if (r.name === "…") return;
            Quickshell.execDetached(["wl-copy", "--", r.name.replace(/,(?=\d{3})/g, "")]);
            Island.tapePush(calcExpr(r), r.name);
        } else if (r.kind === "dock") {
            run(r.items[Math.max(0, Math.min(dockSel, r.items.length - 1))]);
            return;
        } else if (r.kind === "app") {
            used(r.entry.id);
            Apps.launch(r.entry);
        } else if (r.kind === "timer") {
            Timers.start(r.secs, r.label);
        } else if (r.kind === "remind") {
            Reminders.add(query);
        } else if (r.kind === "setting") {
            if (r.control?.go) Qt.callLater(() => SettingsIndex.openPlace(Array.from(r.control.go)));
            else Qt.callLater(() => Island.openSettings(r.page, r.control));
            return;
        } else if (r.kind === "alarm") {
            Alarms.add(query);
        } else if (r.kind === "note") {
            Notes.add(r.text);
        } else if (r.kind === "pomo") {
            Timers.pomo ? Timers.stopPomo() : Timers.startPomo();
        } else if (r.kind === "file") {
            Apps.open(r.path);
        } else if (r.kind === "kura") {
            if (!r.onDisk) { Kura.openInPanel(fileAsk, r.hit); return; }
            Kura.noteOpened(r.hit.path);
            Apps.open(r.hit.path);
        } else if (r.kind === "kuraAll") {
            Kura.openInPanel(r.query || fileAsk, null);
            return;
        } else if (r.kind === "shell") {
            const cmd = String(r.cmd || "").trim();
            if (cmd) Apps.run([Paths.bin + "/kuwai-term", "--title", cmd.slice(0, 48), "--", "sh", "-c", 'eval "$1"; printf "\\n[Press Enter to close]"; read -r _', "sh", cmd]);
        } else if (r.kind === "findpkg") {
            enterMode("+ " + query.trim());
            return;
        } else if (r.kind === "web") {
            if (r.url && Links.safeLink(r.url)) Apps.open(r.url);
        } else if (r.kind === "window") {
            hands.focusWindow(r);
        } else if (r.kind === "action") {
            used(launcher.actionKey(r.action));
            if (!r.action.keep) Island.close();
            r.action.run();
            return;
        }
        Island.close();
    }
    function marked(name, pos) {
        const esc = c => c === "<" ? "&lt;" : c === ">" ? "&gt;" : c === "&" ? "&amp;" : c;
        const hit = new Set(pos);
        let out = "";
        for (let i = 0; i < name.length; i++)
            out += hit.has(i) ? "<font color=\"" + Theme.accentText + "\">" + esc(name[i]) + "</font>" : esc(name[i]);
        return out;
    }
    function page(d) {
        if (!selectable) return;
        let i = current, left = launcher.maxRows;
        for (let j = current + d; j >= 0 && j < results.length && left > 0; j += d) if (isRow(results[j])) { i = j; left--; }
        current = i;
        remember();
        list.positionViewAtIndex(current, ListView.Contain);
        if (current <= 1) list.positionViewAtBeginning();
    }
    function move(d) {
        if (!selectable) {
            if (tipsRow) { const n = tipsRow.tips.length; tipSel = tipSel < 0 ? (d > 0 ? 0 : n - 1) : (tipSel + d + n) % n; }
            return;
        }
        let i = current;
        do { i = (i + d + results.length) % results.length; } while (!isRow(results[i]));
        current = i;
        remember();
        list.positionViewAtIndex(current, ListView.Contain);
        if (current <= 1) list.positionViewAtBeginning();
    }

    Item {
        id: search
        x: Theme.s4; y: 12
        width: parent.width - Theme.s4 * 2
        height: 40
        Icon {
            id: lens
            anchors.verticalCenter: parent.verticalCenter
            name: "magnifying-glass"
            size: Theme.sp(Theme.glyphM)
            color: field.activeFocus && field.text !== "" ? Theme.accentText : Theme.textTertiary
            Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.colorMs } }
        }
        TextInput {
            id: field
            anchors { left: lens.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
            focus: true
            font.family: Theme.fontText
            font.pixelSize: Theme.sp(Theme.tTitle3)
            font.variableAxes: ({ "opsz": Theme.opszFor(Theme.sp(Theme.tTitle3)), "wght": Theme.wRegular })
            color: Theme.textPrimary
            selectionColor: Qt.alpha(Theme.accent, 0.45)
            selectedTextColor: Theme.textPrimary
            cursorDelegate: SpringCaret { color: Theme.accent }
            selectByMouse: true
            Accessible.role: Accessible.EditableText
            Accessible.name: launcher.mode === "vault" ? "Search Bitwarden logins" : "Search apps, windows, actions"
            Spoken { id: choice; live: launcher.showing && field.activeFocus; text: launcher.running ? launcher.running.spoken : launcher.spoken; typed: field.text }
            onTextChanged: {
                if (launcher.mode === "vault" && !text.startsWith("pw ") && text !== "pw") text = "";
                if (text.startsWith("pw ") && Vault.blocked && text.length > 3) text = "pw ";
                launcher.ask(text);
            }
            Component.onCompleted: launcher.arrive()
            Keys.onPressed: event => {
                Island.noteKey();
                const k = event.key, ctrl = event.modifiers & Qt.ControlModifier;
                const alt = event.modifiers & Qt.AltModifier;
                if (launcher.procMode && launcher.runningKey(event)) { event.accepted = true; return; }
                if (k === Qt.Key_Escape && field.text !== "") { field.text = ""; event.accepted = true; return; }
                if (Readline.handleKey(field, event, { home: true })) return;
                if (k === Qt.Key_Menu || (ctrl && k === Qt.Key_Period) || (k === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                    if (!event.isAutoRepeat) launcher.openActions();
                    event.accepted = true;
                    return;
                }
                if (launcher.onDock && field.text === "" && (k === Qt.Key_Left || k === Qt.Key_Right)) {
                    const n = launcher.results[launcher.current].items.length;
                    launcher.dockSel = Math.max(0, Math.min(n - 1, launcher.dockSel + (k === Qt.Key_Right ? 1 : -1)));
                    event.accepted = true;
                    return;
                }
                if (alt && launcher.dockRow && field.text === "" && k >= Qt.Key_1 && k <= Qt.Key_8) {
                    const it = launcher.dockRow.items[k - Qt.Key_1];
                    if (it) { launcher.run(it); event.accepted = true; return; }
                }
                if (launcher.calcMode && launcher.calcKeys(event)) { event.accepted = true; return; }
                if (hands.press(event)) { event.accepted = true; return; }
                const tab = Nav.tabStep(k, event.modifiers);
                if (launcher.pickerMode && (tab || (alt && k >= Qt.Key_1 && k <= Qt.Key_3))) {
                    launcher.pickTabTo(tab === "next" ? Modes.stepPicker(launcher.pickTab, 1) : tab === "previous" ? Modes.stepPicker(launcher.pickTab, -1) : Modes.PICKER_TABS[k - Qt.Key_1].id);
                    event.accepted = true;
                    return;
                }
                if (k === Qt.Key_PageDown || k === Qt.Key_PageUp) launcher.page(k === Qt.Key_PageDown ? 1 : -1);
                else if (!launcher.selectable && launcher.tipSel >= 0 && (k === Qt.Key_Return || k === Qt.Key_Enter)) launcher.tryTip(launcher.tipsRow.tips[launcher.tipSel]);
                else if (k === Qt.Key_Down || tab === "next" || (ctrl && (k === Qt.Key_J || k === Qt.Key_N))) launcher.move(1);
                else if (k === Qt.Key_Up || tab === "previous" || (ctrl && (k === Qt.Key_K || k === Qt.Key_P))) launcher.move(-1);
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && launcher.mode === "vault") {
                    if (!event.isAutoRepeat) launcher.runVault(launcher.results[launcher.current], ctrl, alt);
                }
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && Modes.commitOf(launcher.results[launcher.current]) === "hold" && ["pkg", "bind", "catalog"].includes(launcher.results[launcher.current].kind)) {
                    if (!event.isAutoRepeat && launcher.holdPill) launcher.holdPill.begin();
                }
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && Modes.removable(launcher.results[launcher.current]) && (ctrl || launcher.holdForce)) {
                    if (!event.isAutoRepeat && launcher.holdPill) { launcher.holdForce = true; launcher.holdPill.begin(); }
                }
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && launcher.results[launcher.current] && launcher.results[launcher.current].kind === "kura" && (ctrl || alt)) {
                    const r = launcher.results[launcher.current];
                    if (ctrl) launcher.kuraFolder(r); else launcher.kuraCopy(r);
                }
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && launcher.results[launcher.current] && launcher.results[launcher.current].kind === "file" && (ctrl || (event.modifiers & Qt.AltModifier))) {
                    const r = launcher.results[launcher.current];
                    if (ctrl) launcher.fileFolder(r); else launcher.copyPath(r);
                }
                else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (!event.isAutoRepeat) launcher.run(launcher.results[launcher.current]); }
                else return;
                event.accepted = true;
            }
            onActiveFocusChanged: if (!activeFocus) hands.numbers = false; else hands.assigning = null
            Keys.onReleased: event => {
                if (event.key === Qt.Key_Alt) hands.numbers = false;
                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !event.isAutoRepeat && launcher.holdPill) launcher.holdPill.end();
            }
            Label {
                visible: !field.text
                anchors.verticalCenter: parent.verticalCenter
                text: Theme.textScale >= 1.5 ? "Apps, windows, > commands" : "Search apps, windows, actions    = math   > commands"
                size: Theme.tTitle3
                color: Theme.textTertiary
            }
        }
    }
    Rectangle { x: 0; y: 63; width: parent.width; height: 1; color: Theme.edge(0) }
    Item {
        id: pickerTabs
        visible: launcher.pickerMode
        x: Theme.s4; y: 64
        width: parent.width - Theme.s4 * 2
        height: launcher.tabsH
        Segmented {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(parent.width, implicitWidth)
            label: "Emoji, symbols or glyphs"
            options: Modes.PICKER_TABS.map(t => ({ id: t.id, label: t.label }))
            current: launcher.pickTab
            onPicked: id => { launcher.pickTabTo(id); field.forceActiveFocus(); }
        }
    }

    ListView {
        id: list
        visible: !hands.choosing && !launcher.procMode
        x: 8; y: 64 + launcher.tabsH
        width: parent.width - 16
        height: launcher.maxRows * launcher.rowH - launcher.tabsH
        bottomMargin: Theme.s2
        clip: true
        model: ScriptModel { values: launcher.results; objectProp: "rowKey" }
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        highlightFollowsCurrentItem: false
        Accessible.role: Accessible.List
        Accessible.name: "Results"
        property Item selRow: null
        FluidHighlight {
            parent: list.contentItem
            z: -1
            target: list.selRow && list.selRow.lit ? list.selRow : null
            instant: true
            inset: 2
            radius: Theme.r2
            fill: Theme.tint(Theme.accent, 0.18)
            edge: Qt.alpha(Theme.accent, 0.36)
        }

        delegate: LauncherRow {}

        Label {
            visible: launcher.emptyText !== ""
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - Theme.s5 * 2)
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            text: launcher.emptyText
            size: Theme.tBody
            color: Theme.textTertiary
        }
    }
    Loader {
        id: runningSlot
        active: launcher.procMode && launcher.showing
        visible: active && !hands.choosing
        x: list.x; y: list.y + Theme.s2
        width: list.width
        onLoaded: launcher.aimRunning()
        sourceComponent: RunningView {
            embedded: true
            home: field
            maxHeight: list.height - Theme.s2
            onTyped: text => { launcher.focusField(); if (text !== "") field.insert(field.cursorPosition, text); }
        }
    }
    LauncherHands {
        id: hands
        anchors.fill: list
        host: launcher
        view: list
        input: field
    }
    ScrollFade { flickable: list }
    ScrollHint { flickable: list; inside: true }
    Loader {
        active: launcher.calcMode && Island.calcTape.length > 0
        x: list.x
        y: list.y + Math.min(list.height, list.contentHeight) + Theme.s2
        width: list.width
        height: Math.max(0, list.height - Math.min(list.height, list.contentHeight) - Theme.s2)
        sourceComponent: CalcTape {
            tape: Island.calcTape
            selected: launcher.tapeSel
            onCopied: entry => launcher.copyCalc(entry.value)
            onStepped: by => launcher.recall(by)
        }
    }

    Rectangle { x: 0; y: parent.height - launcher.footH; width: parent.width; height: 1; color: Theme.edge(0) }
    LauncherFooter {
        id: footer
        anchors { left: parent.left; right: parent.right; leftMargin: Theme.s4; rightMargin: Theme.s4; bottom: parent.bottom; bottomMargin: Theme.s5 }
        host: launcher
        hints: hands.hints || Modes.hints({ query: launcher.query, row: launcher.results[launcher.current] || null, onDock: launcher.onDock,
            tips: !launcher.selectable && !!launcher.tipsRow, textScale: Theme.textScale, tape: Island.calcTape.length > 0,
            opened: running ? running.stopBy : "", held: hands.numbers, numbers: launcher.selectable > 1, last: launcher.query === "" && !!hands.last })
    }
}
