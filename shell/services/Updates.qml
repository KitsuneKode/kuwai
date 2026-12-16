pragma Singleton

// System updates: the one place that knows about them (the island's Updates
// panel, the alert, the System panel's row and the live activity all read
// this). The work is bin/kuwai-update's; this keeps its answers and runs it.
//
//   Arch packages   one group, updated together (Arch doesn't do partial
//                   upgrades): include or leave out; one you hold stays put (--ignore)
//   AUR packages    each one shows what changed in its build files since the
//                   version you have; it can be selected only once you've
//                   approved that exact change (or you trust the package).
//                   Nothing is skipped silently.
//
// Checks: 2 minutes after login, then every 3 hours, and when the panel opens
// on a check older than 20 minutes. A check never needs root (checkupdates
// uses its own copy of the databases).

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.config
import "sizes.mjs" as Sizes
import "restartNotice.mjs" as RestartNotice
import "firmware.mjs" as Firmware
import "jobs.mjs" as Jobs
import "updatesPreflight.mjs" as Preflight

Singleton {
    id: root

    readonly property string bin: Paths.bin + "/kuwai-update"

    // ── What's pending ───────────────────────────────────────────────────
    property var data: null
    property bool checking: false
    property string checkError: ""
    readonly property var repo: data && data.repo ? data.repo : []
    readonly property var repoExtra: data && data.repoExtra ? data.repoExtra : []
    readonly property var aur: data && data.aur ? data.aur : []
    readonly property bool aurReadOnly: !!(data && data.aurReadOnly)
    readonly property var news: data && data.news ? data.news : []
    readonly property var flatpak: data && data.flatpak && Settings.updatesFlatpak ? data.flatpak : []
    readonly property var manualNews: news.filter(n => n.manual)
    property var held: ({})
    function isHeld(name) { return !!held[name]; }
    readonly property var repoLive: repo.filter(p => !held[p.name])
    readonly property var aurLive: aur.filter(p => !held[p.name])
    readonly property int heldCount: repo.length + aur.length - repoLive.length - aurLive.length
    readonly property int total: data ? repoLive.length + aurLive.length + flatpak.length : -1
    function setHeld(name, on) {
        const h = Object.assign({}, held);
        if (on) h[name] = { version: "", at: Math.floor(Date.now() / 1000) }; else delete h[name];
        held = h;
        holder.createObject(root, { command: [bin, on ? "hold" : "unhold", name] }).running = true;
    }
    Component {
        id: holder
        Process {
            id: hp
            stdout: StdioCollector {
                onStreamFinished: { try { const d = JSON.parse(text); if (d && d.held) root.held = d.held; } catch (e) {} }
            }
            onExited: hp.destroy(1000)
        }
    }
    // The set as names@versions: has the person seen *this* set yet? The notch
    // shows the count only while it's new to them (opening Software Update
    // marks it seen); a different set brings it back.
    readonly property string setKey: total > 0 ? repoLive.concat(aurLive).map(p => p.name + "@" + (p.new || ""))
        .concat(flatpak.map(p => p.id + "@" + (p.new || p.version || ""))).join(",") : ""
    property string viewedKey: ""
    readonly property bool fresh: total > 0 && setKey !== viewedKey
    FileView {
        id: viewedFile
        path: Paths.stateHome + "/kuwai/updates-viewed"
        printErrors: false
        onLoaded: root.viewedKey = text().trim()
    }
    function markViewed() {
        if (!setKey || setKey === viewedKey) return;
        viewedKey = setKey;
        viewedFile.setText(setKey + "\n");
    }
    readonly property real checkedAt: data ? data.checkedAt * 1000 : 0
    property string bootId: ""
    property var restartSaved: null
    readonly property var restartPending: RestartNotice.pending(restartSaved, bootId)
    readonly property string restartReasons: RestartNotice.reasons(restartPending)
    readonly property string restartSummary: RestartNotice.summary(restartPending)
    FileView {
        path: "/proc/sys/kernel/random/boot_id"
        printErrors: false
        onLoaded: root.bootId = text().trim()
    }
    FileView {
        path: Paths.stateHome + "/kuwai/restart-pending.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { root.restartSaved = JSON.parse(text()); } catch (e) { root.restartSaved = null; } }
        onLoadFailed: root.restartSaved = null
    }

    function check() {
        if (checking || running) return;
        checking = true;
        checkError = "";
        localChanged = false;
        checker.running = true;
    }
    function checkIfStale() { if (localChanged || Date.now() - checkedAt > 20 * 60 * 1000) check(); }
    readonly property bool autoCheck: Settings.updatesCheckHours > 0
    property bool localChanged: false
    Process {
        id: checker
        command: Settings.updatesFlatpak ? [root.bin, "check"] : [root.bin, "check", "--no-flatpak"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.checking = false;
                try {
                    const d = JSON.parse(text);
                    if (d.error) { root.checkError = d.error; root.afterCheck(false); return; }
                    root.data = d;
                    root.channelChoice = "";
                    root.afterCheck(!d.repoError);
                    // Approvals written by an earlier session still count.
                    const a = Object.assign({}, root.approvedSha);
                    for (const p of d.aur) if (p.approved) a[p.name] = p.approved;
                    root.approvedSha = a;
                    root.trusted = d.aur.filter(p => p.trusted).map(p => p.name).concat(root.trusted.filter(n => !d.aur.some(p => p.name === n)));
                } catch (e) { root.checkError = "Couldn't read the update check"; root.afterCheck(false); }
            }
        }
    }
    // A check that failed (offline just after login, a mirror down) is tried
    // again soon (1, 2, 5, then every 15 minutes) instead of waiting for the
    // next scheduled one hours later with an empty or stale list.
    property int retries: 0
    Timer {
        id: retry
        interval: [60, 120, 300, 900][Math.min(3, root.retries)] * 1000
        onTriggered: { root.retries++; root.check(); }
    }
    function afterCheck(ok) {
        if (ok) { retries = 0; retry.stop(); } else if (autoCheck) retry.restart();
        pacQuiet = true;          // what's installed now is what this check saw
        if (!pacStat.running) pacStat.running = true;
        checkFirmware(false);
    }

    property bool unplugged: UPower.onBattery
    property var firmware: []
    property real firmwareAt: 0
    property string firmwareBusy: ""
    property string firmwareNote: ""
    property bool firmwareFailed: false
    property bool firmwareRestart: false
    onUnpluggedChanged: if (!unplugged) checkFirmware(false)
    function checkFirmware(force) {
        if (fwChecker.running || running || !Firmware.due(firmwareAt, Date.now(), unplugged, !!force)) return;
        fwChecker.running = true;
    }
    Process {
        id: fwChecker
        command: Firmware.checkArgs()
        stdout: StdioCollector { onStreamFinished: root.firmware = Firmware.parse(text) }
        onExited: root.firmwareAt = Date.now()
    }
    function updateFirmware(id) {
        const args = Firmware.applyArgs(Paths.bin + "/kuwai-job", id);
        if (!args.length || firmwareBusy !== "" || running || unplugged || !firmware.some(d => d.id === id)) return false;
        firmwareBusy = id;
        firmwareNote = "";
        firmwareFailed = false;
        firmwareRestart = false;
        fwStarter.command = args;
        fwStarter.running = true;
        return true;
    }
    function watchFirmware() { if (!fwWatcher.running) fwWatcher.running = true; }
    Process {
        id: fwStarter
        stdout: StdioCollector {
            onStreamFinished: {
                if (Firmware.started(text)) { root.watchFirmware(); return; }
                root.firmwareBusy = "";
                root.firmwareFailed = true;
                root.firmwareNote = "Couldn't start the firmware update. Try again when you're ready.";
            }
        }
    }
    Process {
        id: fwWatcher
        command: [Paths.bin + "/kuwai-job", "status", "firmware"]
        stdout: StdioCollector {
            onStreamFinished: {
                const job = Jobs.parse(text);
                if (Jobs.running(job)) { root.firmwareBusy = job.label; fwAgain.restart(); return; }
                root.firmwareBusy = "";
                if (!Jobs.unseen(job)) return;
                const out = Firmware.outcome(job, root.firmware);
                root.firmwareNote = out.note;
                root.firmwareFailed = !out.ok;
                root.firmwareRestart = out.restart;
                fwAck.running = true;
                root.checkFirmware(true);
            }
        }
    }
    Timer { id: fwAgain; interval: 1000; onTriggered: root.watchFirmware() }
    Process { id: fwAck; command: [Paths.bin + "/kuwai-job", "ack", "firmware"] }
    // Packages changed outside the panel (sysup or paru in a terminal, pacman
    // by hand): check again, so the list isn't the one from before. pacman's
    // local and sync folders change on every transaction and sync; a stat
    // every 2 minutes is the whole cost (skipped while pacman holds its lock).
    // The same tick catches a check that's overdue after sleep: a Timer's
    // interval doesn't count suspended time, Date.now() does.
    property string pacStamp: ""
    property bool pacQuiet: false
    property bool pacPending: false
    function touchPac() {
        if (pacStat.running) pacPending = true;
        else pacDebounce.restart();
    }
    Process {
        id: pacStat
        command: ["sh", "-c", "[ -e /var/lib/pacman/db.lck ] && echo busy || stat -c %Y /var/lib/pacman/local /var/lib/pacman/sync"]
        stdout: StdioCollector {
            onStreamFinished: {
                const st = text.trim().replace(/\s+/g, " ");
                const quiet = root.pacQuiet;
                const more = root.pacPending;
                root.pacQuiet = false;
                root.pacPending = false;
                if (st === "busy") {
                    pacRetry.restart();
                    return;
                }
                if (!st) return;
                const changed = root.pacStamp !== "" && st !== root.pacStamp;
                root.pacStamp = st;
                if (changed && !quiet && !root.running) {
                    if (root.autoCheck) root.check();
                    else root.localChanged = true;
                }
                if (more) pacDebounce.restart();
            }
        }
    }
    FileView { path: "/var/lib/pacman"; preload: false; watchChanges: true; printErrors: false; onFileChanged: root.touchPac() }
    FileView { path: "/var/lib/pacman/local"; preload: false; watchChanges: true; printErrors: false; onFileChanged: root.touchPac() }
    FileView { path: "/var/lib/pacman/sync"; preload: false; watchChanges: true; printErrors: false; onFileChanged: root.touchPac() }
    Timer { id: pacDebounce; interval: 2500; onTriggered: if (!pacStat.running) pacStat.running = true }
    Timer { id: pacRetry; interval: 5000; onTriggered: if (!pacStat.running) pacStat.running = true }
    Component.onCompleted: { pacQuiet = true; pacStat.running = true; }
    readonly property bool away: Saver.sessionAway
    onAwayChanged: if (!away && Settings.updatesCheckHours > 0 && checkedAt > 0 && Date.now() - checkedAt > Settings.updatesCheckHours * 3600 * 1000) check()
    Timer {
        interval: 120 * 1000; running: !root.away; repeat: true
        onTriggered: {
            if (Settings.updatesCheckHours > 0 && root.checkedAt > 0 && Date.now() - root.checkedAt > Settings.updatesCheckHours * 3600 * 1000) root.check();
        }
    }
    // The last answer, at once on start (the check itself takes seconds).
    FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/kuwai/updates.json"
        printErrors: false
        onLoaded: { if (!root.data) { try { root.data = JSON.parse(text()); } catch (e) {} } }
    }
    Timer { interval: 120 * 1000; running: root.autoCheck; onTriggered: root.check() }

    // ── AUR review ───────────────────────────────────────────────────────
    property var reviews: ({})          // name → kuwai-update review JSON
    property string reviewing: ""
    property var approvedSha: ({})      // name → the commit you approved
    property var trusted: []
    property var excluded: ({})         // name → true: you switched it off for this run
    property bool includeRepo: true
    property var autoApproved: []       // approved by the setting (shown as such)
    property var flatpakOff: ({})       // Flatpak apps switched off for this run
    function setFlatpakOff(id, off) { const e = Object.assign({}, flatpakOff); if (off) e[id] = true; else delete e[id]; flatpakOff = e; }
    // Review in the background as soon as a check finds AUR changes, so the
    // panel (and the auto-approve setting) has answers before you open it.
    property int reviewEpoch: 0
    onDataChanged: {
        root.reviewEpoch++;
        root.reviews = ({});
        root.reviewQueue = root.aurReadOnly ? [] : aur.filter(p => root.trusted.indexOf(p.name) < 0).map(p => p.name);
        root.nextReview();
    }

    function reviewOf(name) { return reviews[name] || null; }
    // Your saved approvals and trusted packages, at once on start (the
    // cached check can predate them).
    Process {
        running: true
        command: [root.bin, "state"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const st = JSON.parse(text);
                    root.trusted = st.trusted || [];
                    root.held = st.held || ({});
                    root.approvedSha = Object.assign({}, st.approved || {}, root.approvedSha);
                } catch (e) {}
            }
        }
    }
    // "trusted" · "approved" · "routine" (looked at: only versions changed) · "review" · "loading"
    function aurState(name) {
        if (root.aurReadOnly) return "readonly";
        if ((root.mutationCurrent && root.mutationCurrent.name === name) || root.mutationQueue.some(j => j.name === name)) return "loading";
        if (trusted.indexOf(name) >= 0) return "trusted";
        const r = reviews[name];
        if (r && approvedSha[name] && approvedSha[name] === r.head) return "approved";
        if (!r && approvedSha[name]) return "review";      // a fresh check must resolve this recipe again
        if (reviewing === name) return "loading";
        return "review";
    }
    function selectable(name) { const s = aurState(name); return s === "trusted" || s === "approved"; }
    function selected(name) { return selectable(name) && !excluded[name]; }
    function setExcluded(name, off) { const e = Object.assign({}, excluded); if (off) e[name] = true; else delete e[name]; excluded = e; }

    property var reviewQueue: []
    function review(name, refresh) {
        if (root.aurReadOnly || reviewing === name || reviewQueue.indexOf(name) >= 0) return;
        if (reviews[name] && !reviews[name].error && !refresh) return;
        const remaining = Object.assign({}, reviews); delete remaining[name]; root.reviews = remaining;
        reviewQueue = [...reviewQueue, name];
        nextReview();
    }
    function nextReview() {
        if (reviewing || reviewer.running || !reviewQueue.length) return;
        reviewing = reviewQueue[0];
        reviewQueue = reviewQueue.slice(1);
        reviewer.epoch = root.reviewEpoch;
        reviewer.command = [bin, "review", reviewing];
        reviewer.running = true;
    }
    function acceptReview(payload, epoch) {
        if (epoch !== root.reviewEpoch) return;
        const name = root.reviewing;
        const r = Object.assign({}, root.reviews);
        try { r[name] = JSON.parse(payload); } catch (e) { r[name] = { error: "Couldn't read the review" }; }
        root.reviews = r;
        // Settings → Updates: a change that only moves versions and
        // checksums (nothing flagged, not new to you) is approved as read.
        const rv = r[name];
        // …and only for packages the AUR community has established
        // (≥ 100 votes or popular, maintained, not flagged, a year old).
        if (Settings.updatesAutoRoutine && rv && !rv.error && rv.routine && !rv.firstTime && !(rv.flags && rv.flags.length) && rv.head
                && rv.community && rv.community.established) {
            root.approve(name, true);
        }
    }
    Process {
        id: reviewer
        property int epoch: 0
        stdout: StdioCollector { id: reviewOutput }
        onExited: (code, status) => {
            root.acceptReview(code === 0 ? reviewOutput.text : JSON.stringify({ error: "Review failed; retry when the package source is available." }), reviewer.epoch);
            root.reviewing = "";
            Qt.callLater(root.nextReview);
        }
    }
    property var mutationQueue: []
    property var mutationCurrent: null
    property string mutationError: ""
    function enqueueMutation(job) {
        root.mutationQueue = [...root.mutationQueue, job];
        nextMutation();
    }
    function nextMutation() {
        if (mutator.running || root.mutationCurrent || !root.mutationQueue.length) return;
        root.mutationCurrent = root.mutationQueue[0];
        root.mutationQueue = root.mutationQueue.slice(1);
        root.mutationError = "";
        mutator.command = [bin, ...root.mutationCurrent.args];
        mutator.running = true;
    }
    function finishMutation(code) {
        const job = root.mutationCurrent;
        if (!job) return;
        if (code !== 0) { root.mutationError = "Couldn't save " + job.name + ". Try again."; if (root.installPending === job.name) root.installPending = ""; }
        else if (job.op === "approve") {
            if (root.reviews[job.name] && root.reviews[job.name].head === job.sha) {
                const a = Object.assign({}, root.approvedSha); a[job.name] = job.sha; root.approvedSha = a;
                root.setExcluded(job.name, false);
                if (job.automatic) root.autoApproved = [...root.autoApproved.filter(n => n !== job.name), job.name];
                if (root.installPending === job.name) { root.installPending = ""; root.installNew(job.name); }
            }
        } else if (job.op === "unapprove") {
            const a = Object.assign({}, root.approvedSha); delete a[job.name]; root.approvedSha = a;
        } else if (job.op === "trust") {
            root.trusted = job.on ? [...root.trusted.filter(n => n !== job.name), job.name] : root.trusted.filter(n => n !== job.name);
        }
        root.mutationCurrent = null;
    }
    Process {
        id: mutator
        onExited: (code, status) => { root.finishMutation(code); Qt.callLater(root.nextMutation); }
    }
    property string installAsk: ""
    property string installPending: ""
    function requestInstall(name) {
        if (aurReadOnly || !/^[a-z0-9@._+-]{1,100}$/.test(String(name || ""))) return;
        installAsk = name;
        Island.open("updates", Island.screen, "pointer");
    }
    function approveAndInstall(name) {
        if (running || aurReadOnly) return;
        if (selectable(name)) { installNew(name); return; }
        installPending = name;
        approve(name);
    }
    function installNew(name) {
        if (running || lowSpace || aurReadOnly) return false;
        return begin([bin, "start", "--aur", name], { repo: false, aur: [name], flatpak: [], add: [], remove: [] });
    }
    function change(op, name) {
        const names = Array.isArray(name) ? name.slice() : [name];
        const flat = op === "flatpak-add" || op === "flatpak-remove";
        const ok = flat ? n => /^(?:[A-Za-z0-9][A-Za-z0-9_.-]{0,39}:)?[A-Za-z][A-Za-z0-9_-]*(?:\.[A-Za-z0-9_-]+){2,}$/.test(String(n || ""))
                        : n => /^[a-z0-9@._+-]{1,100}$/.test(String(n || ""));
        if (running || !names.length || ["add", "remove", "flatpak-add", "flatpak-remove"].indexOf(op) < 0
            || ((op === "add" || op === "flatpak-add") && lowSpace) || !names.every(ok)) return false;
        const p = { repo: false, aur: [], flatpak: [], add: op === "add" ? names : [], remove: op === "remove" ? names : [] };
        if (op === "flatpak-add") p.flatpakAdd = names;
        if (op === "flatpak-remove") p.flatpakRemove = names;
        const started = begin([bin, "start", "--" + op, ...names], p);
        Island.open("updates", Island.screen, "pointer");
        return started;
    }
    readonly property var orphansLeft: result && result.orphans ? result.orphans : []
    function removeOrphans() { return change("remove", orphansLeft); }
    readonly property var channelInfo: data && data.channel ? data.channel : ({ channel: "latest", days: 7, pin: "" })
    property string channelChoice: ""
    readonly property bool steady: channelChoice !== "" ? channelChoice === "steady" : channelInfo.channel === "steady"
    readonly property bool handedOff: !!(data && data.handedOff)
    function setSteady(on) {
        if (channelProc.running || running) return;
        channelChoice = on ? "steady" : "latest";
        channelProc.command = [bin, "channel", channelChoice];
        channelProc.running = true;
    }
    Process {
        id: channelProc
        onExited: (code, status) => { if (code !== 0) root.channelChoice = ""; root.localChanged = true; root.check(); }
    }
    function approve(name, automatic) {
        if (root.aurReadOnly) return;
        const r = reviews[name];
        if (!r || !r.head || r.error) return;
        enqueueMutation({ op: "approve", name: name, sha: r.head, automatic: !!automatic, args: ["approve", name, r.head] });
    }
    function unapprove(name) { if (root.aurReadOnly) return; enqueueMutation({ op: "unapprove", name: name, args: ["unapprove", name] }); }
    function setTrusted(name, on) { if (root.aurReadOnly) return; enqueueMutation({ op: "trust", name: name, on: on, args: ["trust", name, on ? "on" : "off"] }); }

    // ── The run ──────────────────────────────────────────────────────────
    readonly property var chosenAur: aurLive.filter(p => selected(p.name)).map(p => p.name)
    readonly property var chosenFlatpak: flatpak.filter(p => !flatpakOff[p.id]).map(p => p.id)
    readonly property int chosenCount: (includeRepo ? repoLive.length : 0) + chosenAur.length + chosenFlatpak.length
    readonly property int runnableCount: repoLive.length + (aurReadOnly ? 0 : aurLive.length) + flatpak.length
    readonly property int waitingReview: aurReadOnly ? 0 : aurLive.filter(p => !selectable(p.name)).length
    readonly property bool checkedLowPower: !!(data && data.power && !data.power.ac && data.power.battery !== null && data.power.battery < 30)
    readonly property bool lowPower: Battery.info.kind !== "none" ? Battery.info.kind === "battery" && Battery.info.pct < 30 : checkedLowPower
    readonly property bool lowSpace: !!(data && data.freeBytes < 3 * Sizes.GB)
    readonly property var preflightBlockers: Preflight.blockers({ lowSpace: lowSpace, lowPower: lowPower })
    readonly property bool blocked: preflightBlockers.length > 0
    readonly property string blockedLine: Preflight.blockedLine(preflightBlockers)
    readonly property var preflightNotes: total > 0 ? Preflight.notes({
        news: manualNews,
        handedOff: handedOff && repo.length > 0,
        systemName: Omarchy.label,
        kernel: !!(data && data.kernel) && includeRepo
    }) : []

    property bool running: false
    // True for a run this process started, or a rejoined one that reported
    // "done". A restart that only finds a dead job must not invent a
    // "stopped before finishing" result.
    property bool ownedRun: false
    // The job is known to exist (the starter said so, status saw it, or the
    // feed spoke). Until then the watchdog waits: it used to ask "is it
    // running?" before systemd-run had registered the unit, hear "no", and
    // call a run that went on to finish fine "stopped before finishing" (it
    // then stopped reading the feed, so the real result and the notch's
    // "updated" never landed).
    property bool jobSeen: false
    property string phase: ""           // check · repo · build · install · after
    property string phaseLabel: ""
    property var phasesSeen: []
    property real progress: 0           // 0–1 within the run, for the island's ring
    property string currentLine: ""
    property var log: []
    property var result: null
    property string runError: ""
    property var plan: ({ repo: false, aur: [], flatpak: [], add: [], remove: [] })

    function run() {
        if (running || chosenCount === 0 || blocked) return;
        plan = { repo: includeRepo && repoLive.length > 0, aur: chosenAur.slice(), flatpak: chosenFlatpak.slice(), add: [], remove: [] };
        const args = [bin, "start"];
        if (plan.repo) args.push("--repo");
        if (plan.aur.length) args.push("--aur", ...plan.aur);
        if (plan.flatpak.length) args.push("--flatpak", ...plan.flatpak);
        if (Settings.updatesPruneCache) args.push("--prune-cache");
        // Its own background job (systemd user unit kuwai-update, sleep and
        // shutdown held off): restarting or crashing the shell can't touch it.
        begin(args, plan);
    }
    // Everything, now: Arch, every AUR package at its newest commit without a
    // review (for this run only; you chose it), every Flatpak app.
    function runAll() {
        if (running || runnableCount === 0 || blocked) return;
        plan = { repo: repoLive.length > 0, aur: aurReadOnly ? [] : aurLive.map(p => p.name), flatpak: flatpak.map(p => p.id), add: [], remove: [] };
        if (!plan.repo && !plan.aur.length && !plan.flatpak.length) return;
        const args = [bin, "start"];
        if (plan.repo) args.push("--repo");
        if (plan.aur.length) args.push("--aur", ...plan.aur);
        if (plan.flatpak.length) args.push("--flatpak", ...plan.flatpak);
        args.push("--unreviewed");
        if (Settings.updatesPruneCache) args.push("--prune-cache");
        begin(args, plan);
    }
    property var pendingStart: null
    property var lastStart: null
    property var helperSeen: null
    readonly property var helperInfo: helperSeen || (data && data.helper ? data.helper : ({ state: "ok", trust: "release" }))
    readonly property bool helperStale: helperInfo.state !== "ok" && helperState !== "done"
    function needsHelper(args) {
        return args.indexOf("--aur") >= 0 || args.indexOf("--repo-add") >= 0
            || (steady && !handedOff && (args.indexOf("--repo") >= 0 || args.indexOf("--add") >= 0));
    }
    function begin(args, p) {
        if (helperStale && needsHelper(args)) { pendingStart = { args: args, plan: p }; return false; }
        pendingStart = null;
        lastStart = { args: args, plan: p };
        plan = p;
        starter.command = args;
        resetRun();
        ownedRun = true;
        running = true;
        starter.running = true;
        return true;
    }
    function updateUpdater() {
        if (helperProc.running) return;
        if (helperInfo.trust === "mismatch") {
            helperState = "failed";
            helperError = "Your copy of kuwai-update-root differs from the signed release on this computer. Run 'kuwai update install-helper --trust-clone' in a terminal if you edited it on purpose.";
            return;
        }
        helperState = "working";
        helperError = "";
        helperProc.command = [bin, "install-helper"].concat(helperInfo.trust === "clone" ? ["--trust-clone"] : []);
        helperProc.running = true;
    }
    function resetRun() { jobSeen = false; cancelling = false; log = []; result = null; runError = ""; phase = ""; phaseLabel = "Starting"; phasesSeen = []; progress = 0.02; currentLine = ""; }
    property bool cancelling: false
    function cancel() {
        if (!running || cancelling) return;
        cancelling = true;
        if (!jobSeen) {
            starter.running = false;
            result = { ok: false, cancelled: true };
            finishRun();
            return;
        }
        canceller.command = [bin, "cancel"];
        canceller.running = true;
    }
    Process {
        id: canceller
        stdout: StdioCollector {
            onStreamFinished: {
                let r = null;
                try { r = JSON.parse(text); } catch (e) {}
                root.cancelling = false;
                if (r && r.cancelled) {
                    if (root.running) {
                        root.result = { ok: false, cancelled: true };
                        root.finishRun();
                    }
                    return;
                }
                if (r && r.error) root.currentLine = r.error;
            }
        }
    }
    Timer {
        id: startGuard
        running: root.running && !root.jobSeen
        interval: 15000
        onTriggered: {
            if (!root.running || root.jobSeen) return;
            starter.running = false;
            root.running = false;
            root.ownedRun = false;
            root.runError = "The update didn't answer in time.";
            root.result = { ok: false, skipped: [], installed: [], built: [] };
        }
    }
    Process {
        id: starter
        stdout: StdioCollector {
            onStreamFinished: {
                let r = null;
                try { r = JSON.parse(text); } catch (e) {}
                if (r && r.started) { root.jobSeen = true; follower.running = true; return; }
                // One is already running (started elsewhere, or before a shell
                // restart): join it and show its progress. It used to become a
                // "Finished, with things to look at" card while it ran on.
                if (r && /already running/i.test(r.error || "")) {
                    root.resetRun();
                    root.running = true;
                    root.ownedRun = true;
                    root.jobSeen = true;
                    follower.running = false;
                    follower.running = true;
                    return;
                }
                root.running = false;
                root.runError = r && r.error ? r.error : "Couldn't start the update.";
                root.result = { ok: false, skipped: [], installed: [], built: [] };
            }
        }
    }
    // On start: an update already running (started before a shell restart)?
    // Rejoin it: the feed replays from the top, so the panel rebuilds itself.
    Process {
        running: true
        command: [root.bin, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                let up = false;
                try { up = JSON.parse(text).running; } catch (e) {}
                if (up) { root.plan = { repo: true, aur: [], flatpak: [], add: [], remove: [] }; root.resetRun(); root.running = true; root.jobSeen = true; follower.running = true; }
                else root.checkMissedDone = true;
            }
        }
    }
    // A run that ended while no shell was watching (a restart in its last
    // seconds): its "done" is still in the feed. Shown once, if it ended in
    // the last 15 minutes and isn't the one already shown (updates-shown).
    readonly property string shownPath: Paths.stateHome + "/kuwai/updates-shown"
    property bool checkMissedDone: false
    property bool shownReady: false
    property string shownLog: ""
    FileView {
        id: shownFile
        path: root.shownPath
        atomicWrites: true
        printErrors: false
        onLoaded: { root.shownLog = text().trim(); root.shownReady = true; }
        onLoadFailed: root.shownReady = true
    }
    Process {
        id: missedDone
        running: root.checkMissedDone && root.shownReady
        onExited: root.checkMissedDone = false
        command: ["sh", "-c", 'f="$1"; [ -f "$f" ] && [ $(( $(date +%s) - $(stat -c %Y "$f") )) -lt 900 ] && tail -n 3 "$f"', "kuwai-missed",
                  Paths.runtime + "/kuwai/update.jsonl"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.running) return;
                const lines = text.trim().split("\n");
                for (let i = lines.length - 1; i >= 0; i--) {
                    let ev = null;
                    try { ev = JSON.parse(lines[i]); } catch (e) { continue; }
                    if (ev.e !== "done") continue;
                    if (ev.cancelled || !ev.log || root.shownLog === ev.log) return;
                    root.ownedRun = true;
                    root.result = ev;
                    if (ev.error) root.runError = ev.error;
                    root.running = true;
                    root.finishRun();
                    return;
                }
            }
        }
    }
    // Watchdog: the job ended without saying "done" (killed, crashed).
    Timer {
        interval: 4000; repeat: true
        // While a run is shown, whether or not its feed is still being read:
        // a feed that ended without "done" left the island saying "updating"
        // for good (the check only ran while the feed did).
        running: root.running && root.jobSeen
        onTriggered: if (!alive.running && !settle.running && !confirm.running) alive.running = true
    }
    Process {
        id: alive
        command: [root.bin, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (!JSON.parse(text).running && root.running) {
                        // Give the feed a moment to deliver its last lines.
                        settle.restart();
                    }
                } catch (e) {}
            }
        }
    }
    // Gone twice, 1.5 s apart, before it's believed (and the feed has had
    // that long to deliver its last lines).
    Timer {
        id: settle
        interval: 1500
        onTriggered: if (root.running) {
            if (root.result) root.finishRun();
            else confirm.running = true;
        }
    }
    Process {
        id: confirm
        command: [root.bin, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                let gone = false;
                try { gone = !JSON.parse(text).running; } catch (e) {}
                if (!gone || !root.running) return;
                if (root.result) root.finishRun();
                else recoverLastEvent.running = true;
            }
        }
    }
    Process {
        id: recoverLastEvent
        command: ["tail", "-n", "20", Paths.runtime + "/kuwai/update.jsonl"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.running) return;
                const lines = text.trim().split("\n");
                for (let i = lines.length - 1; i >= 0; i--) {
                    try {
                        const ev = JSON.parse(lines[i]);
                        if (ev.e === "done") {
                            root.ownedRun = true;
                            root.result = ev;
                            if (ev.error) root.runError = ev.error;
                            else if (!ev.ok && ev.msg) root.runError = ev.msg;
                            root.finishRun();
                            return;
                        }
                    } catch (e) {}
                }
                if (!root.ownedRun) {
                    root.running = false;
                    root.result = null;
                    root.runError = "";
                    follower.running = false;
                    return;
                }
                if (!root.result) root.runError = root.runError || "The update job stopped before finishing (see the log).";
                root.finishRun();
            }
        }
    }
    // A cancel at the password prompt changed nothing: no result card (it
    // stayed until "Done" and came back every time the panel opened); the
    // list says so in one line instead, for a few minutes.
    property real cancelledAt: 0
    function finishRun() {
        follower.running = false;
        running = false;
        cancelling = false;
        progress = 1;
        if (result && result.cancelled) {
            cancelledAt = Date.now();
            result = null;
            runError = "";
            ownedRun = false;
        } else if (!result) {
            // Ended without saying how (killed, crashed): say exactly that.
            result = { ok: false, unknown: true, skipped: [], installed: [], built: [] };
        }
        reviews = ({});
        excluded = ({});
        if (result && result.needsHelper) {
            helperSeen = result.needsHelper;
            helperState = "";
            if (lastStart) pendingStart = lastStart;
        }
        // The notch says how it went, for a moment (it said nothing: the
        // run vanished from the stage the turn it ended).
        if (result && ownedRun) {
            if (result.log) shownFile.setText(result.log + "\n");
            if (Island.panel !== "updates") {
                const aurN = (result.installed || []).length;
                const later = (result.restartWhy || []).length > 0 || !!result.restart;
                const ok = !!result.ok && !result.unknown;
                const parts = [];
                if (result.repo) parts.push("Arch packages");
                if (aurN) parts.push(aurN + (aurN === 1 ? " AUR package" : " AUR packages"));
                if (result.flatpak) parts.push("Flatpak");
                const sub = ok ? (later ? "Restart when ready" : parts.length ? parts.join(" · ") : "Everything is up to date")
                    : (later ? "Restart later" : result.reason || "Open Updates for details");
                Moments.showCard({
                    key: "update-done", kind: "update", id: Date.now(), ok: ok,
                    title: ok ? "System updated" : (result.partial && !result.unknown ? "Partly updated" : "Update stopped"),
                    sub: sub,
                    act: {
                        secondary: later ? ["Restart", () => root.restart()] : ["Details", () => Island.open("updates", Island.screen, "pointer", "island")],
                        primary: ["Done", () => {}]
                    }
                }, 6000);
            }
        }
        Qt.callLater(check);
    }
    // Rough weights for one ring: Arch packages 0.05–0.6, builds 0.6–0.9, install 0.9–0.98.
    function place(ev) {
        const hasAur = plan.aur.length > 0;
        const repoEnd = hasAur ? 0.6 : 0.97;
        if (ev.e === "phase" && ev.id === "check") progress = Math.max(progress, 0.06);
        else if (ev.e === "phase" && (ev.id === "repo" || ev.id === "repo-add")) progress = Math.max(progress, 0.1);
        else if (ev.e === "progress" && ev.phase === "repo") progress = 0.05 + (repoEnd - 0.05) * ev.k / Math.max(1, ev.n);
        else if (ev.e === "progress" && (ev.phase === "add" || ev.phase === "remove")) progress = Math.max(progress, 0.05 + 0.92 * ev.k / Math.max(1, ev.n));
        else if (ev.e === "phase" && ev.id === "build") progress = Math.max(progress, 0.6 + 0.3 * ((ev.k || 1) - 1) / Math.max(1, ev.n || 1));
        else if (ev.e === "phase" && (ev.id === "flatpak" || ev.id === "flatpak-add" || ev.id === "flatpak-remove")) progress = Math.max(progress, 0.72);
        else if (ev.e === "phase" && ev.id === "install") progress = Math.max(progress, 0.9);
        else if (ev.e === "progress" && ev.phase === "install") progress = 0.9 + 0.08 * ev.k / Math.max(1, ev.n);
        else if (ev.e === "phase" && ev.id === "after") progress = Math.max(progress, 0.98);
    }
    Process {
        id: follower
        command: ["setpriv", "--pdeathsig", "KILL", "--", "tail", "-n", "+1", "-F", Paths.runtime + "/kuwai/update.jsonl"]
        stdout: SplitParser {
            onRead: line => {
                let ev = null;
                try { ev = JSON.parse(line); } catch (e) { return; }
                root.jobSeen = true;
                // The ring is cosmetic: it must never stop "done" from landing.
                try { root.place(ev); } catch (e) {}
                if (ev.e === "log") {
                    root.currentLine = ev.line;
                    const l = root.log.length >= 400 ? root.log.slice(-399) : root.log.slice();
                    l.push(ev.line);
                    root.log = l;
                } else if (ev.e === "status") {
                    root.currentLine = ev.line;        // a progress bar mid-draw (flatpak)
                } else if (ev.e === "phase") {
                    root.phase = ev.id;
                    root.phaseLabel = ev.label;
                    if (root.phasesSeen.indexOf(ev.id) < 0) root.phasesSeen = [...root.phasesSeen, ev.id];
                } else if (ev.e === "plan") {
                    // What this run will do (kuwai-update writes it first), so
                    // the ring is scaled right when joining mid-run.
                    root.plan = { repo: !!ev.repo, aur: ev.aur || [], flatpak: ev.flatpak || [], add: ev.add || [], remove: ev.remove || [] };
                } else if (ev.e === "error") {
                    if (!root.runError) root.runError = ev.msg;
                } else if (ev.e === "done") {
                    // A real outcome (also for a job rejoined after a restart): show it.
                    root.ownedRun = true;
                    root.result = ev;
                    if (ev.repo === null && root.plan.repo && !ev.installed.length) root.plan = Object.assign({}, root.plan);
                    Qt.callLater(root.finishRun);
                }
            }
        }
    }
    function openLog() {
        if (result && result.log) Apps.open(result.log);
    }
    function terminal() {
        const inner = '"$1" upgrade; printf "\\nDone. Press Enter to close. "; read _';
        Apps.run(["sh", "-c", 'for t in xdg-terminal-exec kitty ghostty foot alacritty wezterm konsole; do command -v "$t" >/dev/null || continue; case $t in xdg-terminal-exec) exec "$t" sh -c "$1" sh "$2" ;; wezterm) exec "$t" start -- sh -c "$1" sh "$2" ;; *) exec "$t" -e sh -c "$1" sh "$2" ;; esac; done',
                  "sh", inner, Paths.bin + "/kuwai-pkgs"]);
    }
    function restart() { Island.requestRestart(); }

    // One password per update: `kuwai update install-helper` puts kuwai-update-root
    // in place (root-owned; asks for the password this once).
    property string helperState: ""     // "", "working", "done", "failed"
    property string helperError: ""
    function setupOnePrompt() {
        if (helperProc.running) return;
        helperState = "working";
        helperError = "";
        helperProc.command = [root.bin, "install-helper"];
        helperProc.running = true;
    }
    Process {
        id: helperProc
        command: [root.bin, "install-helper"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const r = JSON.parse(text.trim().split("\n").pop());
                    root.helperError = r.installed ? "" : String(r.error || "");
                    root.helperState = r.installed ? "done" : "failed";
                    if (r.installed) root.helperSeen = null;
                    const next = r.installed ? root.pendingStart : null;
                    if (next) Qt.callLater(() => root.begin(next.args, next.plan));
                } catch (e) { root.helperState = "failed"; }
            }
        }
    }

    // ── Words ────────────────────────────────────────────────────────────
    function ago(ms) {
        if (!ms) return "never";
        const s = Math.max(0, (Date.now() - ms) / 1000);
        if (s < 60) return "just now";
        if (s < 3600) return Math.floor(s / 60) + " min ago";
        if (s < 86400) return Math.floor(s / 3600) + " h ago";
        return Math.floor(s / 86400) + " d ago";
    }
    // The part of a version that changed, for highlighting: [same, changed].
    function versionSplit(oldV, newV) {
        let i = 0;
        while (i < oldV.length && i < newV.length && oldV[i] === newV[i]) i++;
        // back up to a separator so "1.2.10" → "1.2.11" highlights "11", not "1"
        while (i > 0 && !/[.\-_:+]/.test(newV[i - 1])) i--;
        return [newV.slice(0, i), newV.slice(i)];
    }

    // ── Config files an update left beside yours (X.pacnew) ─────────────
    // bin/kuwai-pacnew says what each new default would change and what it
    // recommends: keep yours (it would undo your settings), take the new one
    // (you never changed it), or review. Your choices apply behind one
    // password, through the root helper. Nothing happens until you press Apply.
    property var pacnew: []                 // [{ path, name, rec, why, gone, added, readable }]
    property var pacnewChoice: ({})          // path → "keep" | "take"
    property string pacnewResult: ""
    property bool pacnewBusy: false
    readonly property int pacnewChosen: Object.keys(pacnewChoice).length
    function loadPacnew() { if (!pacnewLister.running) pacnewLister.running = true; }
    function choosePacnew(path, action) {
        const c = Object.assign({}, pacnewChoice);
        if (c[path] === action) delete c[path]; else c[path] = action;
        pacnewChoice = c;
    }
    function applyPacnew() {
        const items = Object.keys(pacnewChoice).map(p => ({ path: p, action: pacnewChoice[p] }));
        if (!items.length || pacnewBusy) return;
        pacnewBusy = true;
        pacnewResult = "";
        pacnewApplier.command = [root.bin.replace(/kuwai-update$/, "kuwai-pacnew"), "apply", JSON.stringify(items)];
        pacnewApplier.running = true;
    }
    Process {
        id: pacnewLister
        running: true
        command: [root.bin.replace(/kuwai-update$/, "kuwai-pacnew"), "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                let l = [];
                try { l = JSON.parse(text); } catch (e) {}
                root.pacnew = l;
                // Start each one on its recommendation (review: undecided).
                const c = {};
                for (const it of l) if (it.rec === "keep" || it.rec === "take") c[it.path] = it.rec;
                root.pacnewChoice = c;
            }
        }
    }
    Process {
        id: pacnewApplier
        stdout: StdioCollector {
            onStreamFinished: {
                let r = {};
                try { r = JSON.parse(text); } catch (e) {}
                root.pacnewBusy = false;
                const failed = r.failed || [];
                root.pacnewResult = r.ok ? "Done: " + (r.done || 0) + " config files sorted"
                    : (r.done || 0) > 0 ? "Sorted " + r.done + "; " + failed.length + " refused: " + failed.map(f => f.path.replace(/^\/etc\//, "")).join(", ")
                    : failed.length ? "Not applied: " + failed.map(f => f.path.replace(/^\/etc\//, "") + " (" + f.why + ")").join(", ")
                    : (r.log && r.log.length ? r.log[r.log.length - 1] : "Not applied (cancelled at the password prompt?)");
                root.loadPacnew();
            }
        }
    }

    property var systemDrift: null
    property bool systemSyncing: false
    readonly property var systemDriftedPieces: systemDrift && Array.isArray(systemDrift.drifted) ? systemDrift.drifted : []
    readonly property bool systemHasDrift: systemDriftedPieces.length > 0
    readonly property string systemDriftDetail: {
        if (!systemHasDrift) return "";
        const names = { greeter: "login screen", auth: "password prompt", units: "wake units", updater: "update helper" };
        const list = systemDriftedPieces.map(k => names[k] || k);
        const joined = list.length === 1 ? list[0] : list.slice(0, -1).join(", ") + " and " + list[list.length - 1];
        return "Your " + joined + (list.length === 1 ? " is" : " are") + " behind the desktop version. Asks for your password once.";
    }
    function checkSystem() {
        if (!systemChecker.running) systemChecker.running = true;
    }
    function syncSystem() {
        if (!systemHasDrift || systemSyncing) return;
        systemSyncing = true;
        const ch = systemDrift && systemDrift.target ? systemDrift.target.channel : "";
        const cmd = ch === "stable" ? [Paths.bin + "/kuwai", "system", "sync", "--stable"] : [Paths.bin + "/kuwai", "system", "sync"];
        Apps.run(cmd);
        systemRecheck.restart();
    }
    Process {
        id: systemChecker
        command: [Paths.bin + "/kuwai-system", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.systemDrift = JSON.parse(text); } catch (e) {}
                root.systemSyncing = false;
            }
        }
        onExited: code => { if (code !== 0) root.systemSyncing = false; }
    }
    Timer { id: systemRecheck; interval: Theme.panelPollMs; onTriggered: root.checkSystem() }
}
