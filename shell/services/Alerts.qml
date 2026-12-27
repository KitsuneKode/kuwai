pragma Singleton

// Warnings worth interrupting for, shown by the island like a notification
// that grows out of it (then a coloured mark at rest until it clears):
// memory past 82 %, swap almost full, a disk past 92 %, the CPU above 95 °C
// for half a minute, the battery at 10 % and not charging. Every 10 s small
// reads with no process (memory, its stalls, the CPU sensor); the biggest
// app and the disks once a minute (ps, df), or at once when memory is high;
// one calm alert when programs stall waiting for memory; nothing while locked
// or the screens are off. Each alert shows once: when it starts or gets worse.
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "sizes.mjs" as Sizes
import "diskHealth.mjs" as DiskHealth
import "systemstats.mjs" as Stats
import "cardDeferral.mjs" as Defer
import "pressure.mjs" as Pressure
import "sessionHealth.mjs" as SessionHealth

Singleton {
    id: root

    property var active: []              // [{ id, level: "warn"|"crit", glyph, title, detail }]
    property var banner: null            // the one being shown big right now
    // The screen it came up on: it stays there while it shows (it jumped
    // to the other monitor mid-read when focus moved).
    property string bannerOn: ""
    onBannerChanged: {
        bannerOn = banner ? Screens.place(banner.screen) : "";
        if (banner) { banner.screen = bannerOn; banner.until = Date.now() + 7000; bannerFor.interval = 7000; }
    }
    Connections {
        target: Screens
        function onUsableChanged() {
            if (!root.banner) return;
            root.bannerOn = Screens.place(root.bannerOn);
            root.banner.screen = root.bannerOn;
        }
    }
    property var shown: ({})             // id -> level last announced
    property int hot: 0                  // consecutive hot CPU samples

    readonly property bool batteryLow: Battery.critical

    property var last: ({})
    property bool quiet: false
    onQuietChanged: if (quiet) { active = []; banner = null; }
    function commit(v) {
        if (quiet) return;
        const out = [];
        const memT = v.MemTotal || 1, memA = v.MemAvailable || memT;
        const mem = 1 - memA / memT;
        const gb = n => Sizes.bytes(Sizes.fromKiB(n));
        if (mem >= 0.82) out.push({ id: "mem", level: mem >= 0.92 ? "crit" : "warn", glyph: "\u{f035b}", title: "Memory at " + Math.round(mem * 100) + "%",
                                    detail: gb(memT - memA) + " of " + gb(memT) + " used" + (v.top ? " · most: " + v.top : "") });
        const swT = v.SwapTotal || 0, swF = v.SwapFree || 0;
        // Swap filling up matters only when memory is short as well: with RAM to
        // spare, what sits in swap is pages nothing has touched in hours, and
        // there's nothing to do. (It held the island's orange pill for a day,
        // flickering at 89–90 % beside 13 GB free.) It says how full, too.
        const swUse = swT > 0 ? 1 - swF / swT : 0;
        if (swUse >= 0.9 && memA / memT < 0.2) out.push({ id: "swap", level: "warn", glyph: "\u{f04c4}", title: "Swap at " + Math.round(swUse * 100) + "%",
                                                       detail: gb(swT - swF) + " of " + gb(swT) + " in use, " + gb(memA) + " of memory free" });
        // One app holding a fifth of memory or more (a runaway browser tab is the
        // usual one): say which, since "memory at 70 %" alone gives you nothing to do.
        if (v.hog && v.hog.kb >= memT * 0.2) out.push({ id: "hog:" + v.hog.name, level: "warn", glyph: "\u{f035b}",
            title: v.hog.name + " is holding " + gb(v.hog.kb),
            detail: (v.hog.tab ? "One browser tab: find it in about:processes and reload or close it" : "Quit or restart it to give the memory back") + " · " + Math.round(v.hog.kb / memT * 100) + "% of memory" });
        if (v.stalled) out.splice(0, out.length, Pressure.alert(v.holder, v.quiet, out.some(a => a.level === "crit")));
        const disks = DiskHealth.withLive(v.trend, v.disks);
        if (temporary) disks.push(DiskHealth.temporary(temporary));
        for (const n of DiskHealth.loud(v.disks, disks)) out.push(n);
        hot = (v.cpuTemp || 0) >= root.tempLimit ? hot + 1 : 0;
        if (hot === 0) busiest = "";
        if (hot === 2) whoWorks.running = true;
        if (hot === 3) Slow.note("heat", busiest);
        if (hot >= 3) out.push({ id: "temp", level: "crit", glyph: "\u{f050f}", title: "CPU at " + v.cpuTemp + "°",
            detail: v.busiest ? "Mostly " + v.busiest + " · hot for 30 seconds" : "Hot for 30 seconds" });
        if (batteryLow) out.push({ id: "battery", level: "crit", glyph: "\u{f008e}", title: "Battery low", detail: "Plug in soon" });
        for (const n of DiskHealth.notices(disks, v.disks)) out.push(n);
        const healthItems = v.health ? SessionHealth.alerts(v.health) : [];
        const hasSwapOrStall = out.some(a => a.id === "swap" || a.id === "pressure");
        for (const h of healthItems) {
            if (h.id === "health:swap" && hasSwapOrStall) continue;
            out.push(h);
        }
        if (JSON.stringify(out) !== JSON.stringify(active)) active = out;
        const now = {};
        let next = null;
        for (const a of out) {
            now[a.id] = a.level;
            if (!a.disk && !a.health && !a.quiet && shown[a.id] !== a.level && !(shown[a.id] === "crit" && a.level === "warn")) next = Defer.louder(next, a);
        }
        if (next) say(Defer.louder(banner, Object.assign({ live: true }, next)));
        if (JSON.stringify(now) !== JSON.stringify(shown)) shown = now;
        if (root.diskReady) tellDisks(out, disks);
        if (v.health && root.healthReady) tellHealth(healthItems);
    }
    function tellHealth(items) {
        const t = SessionHealth.tell(items, healthTold);
        if (t.say.length) {
            if (!Moments.settled || Moments.now || Moments.card || banner) return;
            say(t.say[0]);
        }
        if (JSON.stringify(t.told) !== JSON.stringify(healthTold)) { healthTold = t.told; keepHealth(); }
    }
    function tellDisks(out, list) {
        const t = DiskHealth.tell(out, list, diskTold);
        if (t.say.length) {
            if (!Moments.settled || Moments.now || Moments.card || banner) return;
            const temp = t.say.find(DiskHealth.isTemporary);
            if (temp && t.say.length > 1) {
                say(temp);
                diskTold = Object.assign({}, diskTold, { [temp.disk]: temp.step });
                keepDisks();
                return;
            }
            say(DiskHealth.banner(t.say, list));
        }
        if (JSON.stringify(t.told) !== JSON.stringify(diskTold)) { diskTold = t.told; keepDisks(); }
    }
    // Folds away after 7 s — but never while the pointer is on it.
    property bool held: false
    readonly property bool yields: (Moments.cardFirst && Moments.cardOn === bannerOn) || Defer.yields(banner, Notifs.peekOn === bannerOn && Notifs.peekAhead)
    readonly property bool waits: !bannerOn || Notifs.coveredOn(bannerOn) || yields || (!!banner && !Notifs.fullscreenLevelOk(banner.level, Notifs.filmOn(bannerOn)))
    readonly property bool parked: held || waits
    readonly property bool showing: banner !== null && !waits
    onParkedChanged: {
        if (parked) {
            if (banner && bannerFor.running) bannerFor.interval = Math.max(1, banner.until - Date.now());
            bannerFor.stop();
        } else if (banner) {
            banner.until = Date.now() + bannerFor.interval;
            bannerFor.restart();
        }
    }
    onWaitsChanged: if (!waits && banner && !stands(banner)) Qt.callLater(root.dropResolved)
    function dropResolved() { if (!waits && banner && !stands(banner)) banner = null; }
    function stands(b) { return !b.live || active.some(a => a.id === b.id); }
    function say(b) {
        if (b === banner) return;
        banner = b;
        if (!parked) bannerFor.restart();
    }
    Timer { id: bannerFor; interval: 7000; onTriggered: if (!root.parked) root.banner = null }

    // Updates: told once, when the session has settled (after the greeting
    // and the first look at what's connected) and the island is free; only
    // for versions not told before (remembered across restarts), at most
    // every 6 h (a nightly package moves daily). Then shown in System.
    readonly property var updateKeys: Updates.total > 0 ? Updates.repoLive.concat(Updates.aurLive).map(p => p.name + "@" + (p.new || "")).concat(Updates.flatpak.map(p => p.id + "@" + (p.new || p.version || ""))) : []
    readonly property string updateKeysSig: updateKeys.join("\n")
    readonly property string updateNewsSig: (Updates.manualNews || []).map(x => String(x.title || "")).join("\n")
    onUpdateKeysSigChanged: tellUpdates()
    onUpdateNewsSigChanged: tellUpdates()
    FileView {
        id: told
        path: Paths.stateHome + "/kuwai/updates-told.json"
        property bool settled: false
        onLoaded: { if (!settled) { settled = true; Qt.callLater(root.tellUpdates); } }
        onLoadFailed: { settled = true; Qt.callLater(root.tellUpdates); }
        printErrors: false
    }
    function toldData() {
        try {
            const v = JSON.parse(told.text() || "{}");
            if (!v || typeof v !== "object" || Array.isArray(v)) return { at: 0, keys: [], n: 0, news: [] };
            return {
                at: Number(v.at) || 0,
                keys: Array.isArray(v.keys) ? v.keys : [],
                n: Number(v.n) || 0,
                news: Array.isArray(v.news) ? v.news : []
            };
        } catch (e) { return { at: 0, keys: [], n: 0, news: [] }; }
    }
    // Worth a banner: Arch news asking for a manual step, a new kernel, a big batch.
    readonly property int bigBatch: 15
    function updateNote(n, unseen, before, manual) {
        const many = n + (n === 1 ? " update" : " updates");
        const prevNews = before && Array.isArray(before.news) ? before.news : [];
        const prevN = before ? Number(before.n) || 0 : 0;
        const news = (manual || []).filter(t => t && prevNews.indexOf(t) < 0);
        const crossed = n >= bigBatch && prevN < bigBatch;
        if (!unseen.length && !news.length && !crossed) return null;
        const base = { id: "updates", glyph: "\u{f06b0}", panel: "updates", news: news };
        if (news.length) return Object.assign(base, { level: "warn", title: "An update needs a manual step", detail: news[0] + " · read it before updating", action: "Read" });
        if (unseen.some(k => /^linux(-zen|-lts|-hardened|-rt)?@/.test(k))) return Object.assign(base, { level: "info", title: "A new kernel is ready", detail: many + " · restart when ready", action: "Review" });
        if (unseen.length >= bigBatch || crossed) return Object.assign(base, { level: "info", title: many + " available", detail: "Review what changes, then update", action: "Review" });
        return null;
    }
    function tellUpdates() {
        if (!told.settled) return;
        const n = Updates.total;
        const manual = (Updates.manualNews || []).map(x => String(x.title || "")).filter(x => x);
        const t = toldData();
        const seen = t.keys;
        if (n < bigBatch && t.n >= bigBatch) {
            told.setText(JSON.stringify({ at: t.at, keys: seen, n: n, news: t.news }) + "\n");
        }
        if ((n <= 0 && !manual.length) || !Settings.updatesAnnounce) return;
        if (!Moments.settled || Moments.now || Moments.card || banner) { tellLater.restart(); return; }
        const unseen = updateKeys.filter(k => seen.indexOf(k) < 0);
        const note = updateNote(n, unseen, t, manual);
        // Routine ones stay with the island's quiet pill, and stay untold: they
        // count toward the next note that is worth it.
        if (!note || !Notifs.fullscreenLevelOk(note.level, Notifs.fullscreenNow)) return;
        const wait = t.at > 0 ? 45 * 60 * 1000 - (Date.now() - t.at) : 0;
        if (wait > 0) { tellLater.interval = wait; tellLater.restart(); return; }
        tellLater.interval = 4000;
        const heldKernels = seen.filter(k => updateKeys.indexOf(k) < 0 && /^linux(-zen|-lts|-hardened|-rt)?@/.test(k)).slice(-20);
        const keptKeys = updateKeys.concat(heldKernels);
        told.setText(JSON.stringify({ at: Date.now(), keys: keptKeys, n: n, news: t.news.concat(note.news).slice(-12) }) + "\n");
        say(note);
    }
    Timer { id: tellLater; interval: 4000; onTriggered: root.tellUpdates() }
    Connections { target: Updates; function onTotalChanged() { root.tellUpdates(); } }
    Connections { target: Moments; function onSettledChanged() { root.tellUpdates(); } }
    Connections { target: Notifs; function onFullscreenNowChanged() { if (!Notifs.fullscreenNow) root.tellUpdates(); } }
    function dismiss() { banner = null; }
    Process {
        id: unitStarter
        onExited: { if (!healthProbe.running) healthProbe.running = true; }
    }
    function runBannerAction(alert, screenName, how) {
        dismiss();
        if (!alert) return;
        if (DiskHealth.isTemporary(alert)) {
            Apps.run([Paths.bin + "/kuwai-term", "--hold", "--title", "Review temporary files", "--",
                      Paths.bin + "/kuwai-doctor", "--space", "--clean"]);
            return;
        }
        if (alert.runUnit && SessionHealth.safeUnitName(alert.runUnit)) {
            unitStarter.running = false;
            unitStarter.command = ["systemctl", "--user", "start", alert.runUnit];
            unitStarter.running = true;
            Moments.show({ glyph: alert.glyph || SessionHealth.GLYPH_BACKUP, label: "Starting " + (alert.unitLabel || "backup"), tone: Theme.textPrimary }, 2200);
            return;
        }
        if (alert.panel === "settings" && alert.settingsPage) {
            Island.settingsPage = alert.settingsPage;
            Island.open("settings", screenName, how, "island");
            return;
        }
        Island.open(alert.panel || "system", screenName, how, "island");
    }

    property int tick: 0
    property bool liveTrend: false
    property var trend: []
    property var temporary: null
    property var diskTold: ({})
    property bool disksRead: false
    property string failedUnitsRaw: ""
    readonly property bool diskReady: diskFile.settled
    readonly property bool healthReady: healthFile.settled
    property bool healthRead: false
    property var healthTold: ({})
    readonly property var disks: DiskHealth.shown(DiskHealth.withLive(trend, last.disks))
    readonly property var diskMounts: {
        const named = trend.map(d => d && d.mount).filter(m => typeof m === "string" && m.startsWith("/"));
        return named.length ? named : ["/", Quickshell.env("HOME") || "/home"];
    }
    FileView {
        id: diskFile
        path: Paths.stateHome + "/kuwai/disks.json"
        printErrors: false
        property bool settled: false
        onLoaded: { if (!settled) { root.takeDisks(); settled = true; if (root.liveTrend) root.keepDisks(); meminfo.reload(); } }
        onLoadFailed: { settled = true; meminfo.reload(); }
    }
    function takeDisks() {
        let k = null;
        try { k = JSON.parse(diskFile.text() || "null"); } catch (e) {}
        if (!k || typeof k !== "object") return;
        if (k.told && typeof k.told === "object") diskTold = k.told;
        if (Array.isArray(k.disks) && k.disks.length && !trend.length) { trend = k.disks; disksRead = true; }
    }
    function keepDisks() {
        if (!diskReady) return;
        diskFile.setText(JSON.stringify({ disks: trend, told: diskTold }) + "\n");
    }
    FileView {
        id: healthFile
        path: Paths.stateHome + "/kuwai/health-told.json"
        printErrors: false
        property bool settled: false
        onLoaded: { if (!settled) { root.takeHealth(); settled = true; meminfo.reload(); } }
        onLoadFailed: { settled = true; meminfo.reload(); }
    }
    function takeHealth() {
        let h = null;
        try { h = JSON.parse(healthFile.text() || "null"); } catch (e) {}
        if (h && typeof h === "object" && !Array.isArray(h)) healthTold = h;
    }
    function keepHealth() {
        healthFile.setText(JSON.stringify(healthTold) + "\n");
    }
    Process {
        id: healthProbe
        command: ["systemctl", "--user", "list-units", "--failed", "--plain", "--no-legend", "--no-pager"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.failedUnitsRaw = text;
                root.healthRead = true;
                meminfo.reload();
            }
        }
    }
    Process {
        id: temporaryRead
        command: [Paths.bin + "/kuwai-storage", "temporary"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.temporary = JSON.parse(text); } catch (e) {}
            }
        }
    }
    function refreshDisks() {
        if (!temporaryRead.running) temporaryRead.running = true;
        if (!trendRead.running) trendRead.running = true;
        if (!heavy.running) heavy.running = true;
    }
    readonly property bool paused: Saver.sessionAway
    Timer {
        interval: 600000
        repeat: true
        triggeredOnStart: true
        running: !root.paused
        onTriggered: {
            if (!trendRead.running) trendRead.running = true;
            if (!healthProbe.running) healthProbe.running = true;
            Crashes.pollGraphics();
        }
    }
    Process {
        id: trendRead
        command: [Paths.bin + "/kuwai-storage", "disks"]
        stdout: StdioCollector {
            onStreamFinished: {
                let next = null;
                try { next = JSON.parse(text).disks; } catch (e) {}
                if (Array.isArray(next) && JSON.stringify(next) !== JSON.stringify(root.trend)) {
                    root.liveTrend = true;
                    root.trend = next;
                    root.keepDisks();
                    meminfo.reload();
                }
            }
        }
        onExited: root.disksRead = true
    }
    property int cpuTemp: 0
    property int tempLimit: 95
    property string tempPath: ""         // the CPU's own package sensor, as the System panel reads it
    Process {
        running: true
        command: ["sh", "-c", Stats.SENSORS_SH + 'echo "$cpu_in $cpu_crit"']
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim().split(/\s+/);
                root.tempPath = p[0] || "";
                const c = Math.round(Number(p[1] || 0) / 1000);
                if (c >= 80 && c <= 115) root.tempLimit = Math.max(95, c - 3);
            }
        }
    }
    FileView { id: meminfo; path: "/proc/meminfo"; printErrors: false; onLoaded: root.sample(text()) }
    FileView { id: tempFile; path: root.tempPath; printErrors: false; onLoaded: root.cpuTemp = Math.round(Number(text().trim()) / 1000) }
    Timer {
        interval: 10000
        repeat: true
        triggeredOnStart: true
        running: !root.paused
        onTriggered: { if (root.tempPath) tempFile.reload(); stallFile.reload(); meminfo.reload(); }
    }
    property var stall: Pressure.calm()
    property var holder: null
    property bool holderRead: false
    FileView { id: stallFile; path: "/proc/pressure/memory"; printErrors: false; onLoaded: root.takeStall(text()) }
    function takeStall(text) {
        const next = Pressure.step(stall, Pressure.full(text), Date.now());
        if (next.on && !stall.on) {
            holder = null;
            holderRead = false;
            whoHolds.running = true;
        }
        if (next !== stall) stall = next;
    }
    Process {
        id: whoHolds
        command: [Paths.bin + "/kuwai-activity", "--by-app"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.holder = Pressure.holder(text);
                root.holderRead = true;
                Slow.note("memory", root.holder ? root.holder.app : "");
                meminfo.reload();
            }
        }
    }
    property string busiest: ""
    Process {
        id: whoWorks
        command: [Paths.bin + "/kuwai-activity", "--once"]
        stdout: StdioCollector { onStreamFinished: root.busiest = Stats.busiest(text) }
    }
    function sample(text) {
        const v = {};
        for (const l of text.split("\n")) {
            const m = /^(MemTotal|MemAvailable|SwapTotal|SwapFree):\s+(\d+)/.exec(l);
            if (m) v[m[1]] = Number(m[2]);
        }
        if (!v.MemTotal) return;
        v.cpuTemp = cpuTemp;
        v.disks = last.disks || [];
        v.trend = trend;
        v.hog = last.hog;
        v.top = last.top;
        v.stalled = stall.on && holderRead;
        v.quiet = stall.quiet;
        v.holder = holder;
        v.busiest = busiest;
        if (healthRead) v.health = { failedText: failedUnitsRaw, swapTotalKiB: v.SwapTotal || 0, swapFreeKiB: v.SwapFree || 0 };
        const high = 1 - (v.MemAvailable || 0) / v.MemTotal >= 0.82;
        if (!paused && tick % 6 === 0 && !temporaryRead.running) temporaryRead.running = true;
        if (!paused && (tick % 6 === 0 || (high && tick % 3 === 0)) && !heavy.running) heavy.running = true;
        tick++;
        commit(v);
    }
    // The biggest app (a runaway browser tab says so) and the disks.
    Process {
        id: heavy
        command: ["sh", "-c", `
            ps -eo rss=,pid=,args= --sort=-rss | head -1 | while read -r r pid args; do
                c=$(tr '\\n' ' ' < "/proc/$pid/comm" 2>/dev/null || echo "")
                c=\${c% }
                t=0
                case "$args" in *"zen-bin -contentproc"*|*"firefox -contentproc"*|*"--type=renderer"*) t=1 ;; esac
                bin=\${args%% *}
                bin=\${bin##*/}
                printf 'hog\t%s\t%s\t%s\ntop\t%s\t%s\n' "$r" "$t" "$bin" "$c" "$r"
            done
            df -P -B1 -- "$@" 2>/dev/null | awk 'NR>1 && !seen[$1]++ {m=$6; for (i = 7; i <= NF; i++) m = m " " $i; printf "disk\t%s\t%s\t%s\t%s\t%s\n", m, $5, $4, $2, $3}'`, "sh"].concat(root.diskMounts)
        stdout: StdioCollector {
            onStreamFinished: {
                const out = { disks: [] };
                for (const line of text.split("\n")) {
                    const f = line.split("\t");
                    if (f[0] === "disk") {
                        const free = Number(f[3]), total = Number(f[4]), used = Number(f[5]);
                        const parsed = parseInt(f[2]);
                        const use = Number.isFinite(parsed) ? parsed : (used + free > 0 ? Math.round((used * 100) / (used + free)) : NaN);
                        if (Number.isFinite(use)) out.disks.push({ mount: f[1], use, free, total, used });
                    } else if (f[0] === "hog") {
                        const bin = f[3] || "";
                        const nm = /zen/.test(bin) ? "Zen" : /firefox/.test(bin) ? "Firefox" : /chrom/.test(bin) ? "Chrome" : /t3code/.test(bin) ? "T3 Code" : bin;
                        out.hog = { kb: Number(f[1]), tab: f[2] === "1", name: f[2] === "1" ? nm + " tab" : nm };
                    } else if (f[0] === "top") out.top = (f[1] || "") + " " + (f[2] ? Sizes.bytes(Sizes.fromKiB(f[2])) : "");
                }
                if (JSON.stringify(out) !== JSON.stringify(root.last)) root.last = out;
            }
        }
    }
}
