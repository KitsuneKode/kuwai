pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "screentime.mjs" as ST

Singleton {
    id: root

    property int watchers: 0
    onWatchersChanged: if (watchers > 0 && !staged) refresh()
    function watch() { watchers++; }
    function unwatch() { watchers = Math.max(0, watchers - 1); }

    property bool staged: false
    property bool ready: false
    property bool failed: false
    property bool paused: false
    property bool showAgents: true
    property string mode: "day"
    property int dayOffset: 0
    property string customDate: ""
    property string categoryFilter: ""
    property string selectedApp: ""
    property bool appLoading: false
    property int appReqSeq: 0
    readonly property bool appReady: selectedApp !== "" && !appLoading && appData.key === selectedApp
    property var dayData: ST.emptyDay()
    property var weekData: ST.emptyWeek()
    property var appData: ST.emptyApp()

    readonly property var categoryOptions: ST.CATEGORY_OPTIONS
    readonly property var limitPresets: ST.LIMIT_PRESETS
    readonly property var activeApps: mode === "week" ? weekData.apps : dayData.apps
    readonly property real totalSeconds: mode === "week" ? weekData.totalSeconds : dayData.totalSeconds
    readonly property string totalText: ST.formatDuration(totalSeconds)
    readonly property string dayLabel: ST.formatDayLabel(dayOffset, customDate || dayData.date)
    readonly property bool canNextDay: dayOffset < 0 || customDate !== ""
    readonly property string ruleText: ST.RULE_TEXT
    readonly property string subText: mode === "week"
        ? ST.weekAverageText(weekData)
        : (paused && dayOffset === 0 ? "Tracking paused" : (dayOffset === 0 && customDate === "" ? "Active today" : dayLabel))
    readonly property var delta: ST.deltaBadge(mode, dayData)
    readonly property string insightText: ST.insightLine(mode, dayData, weekData)
    readonly property var agentBreakdown: ST.agentChips(mode, dayData, weekData)
    readonly property var kpis: ST.kpiStats(mode, dayData, weekData)
    readonly property var chart: ST.chartBars(mode, dayData, weekData, { showAgents: showAgents, categoryFilter: categoryFilter })
    readonly property var categories: ST.categoryChips(activeApps, totalSeconds)
    readonly property var rows: ST.appRows(activeApps, totalSeconds, categoryFilter, mode === "week")
    readonly property var appChart: ST.appChartBars(mode, appData)
    readonly property string appLimitPreset: ST.limitPresetId(appData.limitSeconds)
    readonly property string appCategoryLabel: ST.categoryMeta(appData.category).label
    readonly property string appCategoryTone: ST.categoryMeta(appData.category).tone
    readonly property string appTodayText: ST.formatDuration(appData.todaySeconds)
    readonly property string appAvgText: ST.formatDuration(appData.dailyAverageSeconds)
    readonly property string appWeekText: ST.formatDuration(appData.weekSeconds)
    readonly property string appLimitText: appData.limitSeconds > 0 ? ST.formatDuration(appData.limitSeconds) : "Off"
    readonly property string gapText: mode === "day" ? ST.gapSummary(dayData.gaps) : ""
    readonly property string view: ST.viewState({
        failed: failed,
        ready: ready,
        paused: paused,
        totalSeconds: totalSeconds,
        appCount: activeApps.length,
    })

    function setMode(next) {
        const m = next === "week" ? "week" : "day";
        if (mode === m) return;
        mode = m;
        categoryFilter = "";
        if (!staged && watchers > 0) refresh();
    }

    function prevDay() {
        customDate = "";
        dayOffset = Math.max(-30, dayOffset - 1);
        categoryFilter = "";
        if (!staged && watchers > 0) refresh();
    }

    function nextDay() {
        customDate = "";
        dayOffset = Math.min(0, dayOffset + 1);
        categoryFilter = "";
        if (!staged && watchers > 0) refresh();
    }

    function selectDate(isoDate) {
        const s = String(isoDate || "");
        if (s === "") return;
        mode = "day";
        const diff = ST.isoDayDiff(s, ST.isoDateOffset(0));
        dayOffset = Math.max(-30, Math.min(0, diff));
        customDate = dayOffset === 0 ? "" : s;
        categoryFilter = "";
        if (!staged && watchers > 0) refresh();
    }

    function toggleCategory(id) {
        categoryFilter = categoryFilter === id ? "" : id;
    }

    function toggleAgents() {
        showAgents = !showAgents;
    }

    function openApp(key) {
        const k = String(key || "");
        if (k === "") return;
        selectedApp = k;
        if (staged) return;
        if (appData.key !== k) appData = Object.assign(ST.emptyApp(), { key: k, label: k });
        appLoading = true;
        appReqSeq++;
        appProc.reqSeq = appReqSeq;
        appProc.reqKey = k;
        appProc.running = false;
        const targetDate = customDate !== "" ? customDate : (dayOffset < 0 ? ST.isoDateOffset(dayOffset) : "");
        const cmd = [Paths.bin + "/kuwai-screentime", "app", k, "--json"];
        if (targetDate !== "") cmd.push("--date", targetDate);
        appProc.command = cmd;
        appProc.running = true;
    }

    function closeApp() {
        selectedApp = "";
        appLoading = false;
        appReqSeq++;
    }

    function setAppLimit(key, presetId) {
        const k = String(key || "");
        const p = String(presetId || "off");
        if (k === "" || (!staged && !appReady)) return;
        if (staged) {
            const found = ST.LIMIT_PRESETS.find(x => x.id === p);
            const sec = found ? found.seconds : 0;
            appData = Object.assign({}, appData, { limitSeconds: sec, overLimit: sec > 0 && appData.todaySeconds >= sec });
            return;
        }
        if (actionProc.running) return;
        actionProc.command = [Paths.bin + "/kuwai-screentime", "limit", k, p];
        actionProc.running = true;
    }

    function setAppCategory(key, catId) {
        const k = String(key || "");
        const c = String(catId || "");
        if (k === "" || c === "" || (!staged && !appReady)) return;
        if (staged) {
            appData = Object.assign({}, appData, { category: c });
            return;
        }
        if (actionProc.running) return;
        actionProc.command = [Paths.bin + "/kuwai-screentime", "category", k, c];
        actionProc.running = true;
    }

    function retry() {
        staged = false;
        failed = false;
        ready = false;
        selectedApp = "";
        dayOffset = 0;
        customDate = "";
        refresh();
    }

    function fail() {
        staged = true;
        failed = true;
        selectedApp = "";
    }

    function show(dayRaw, weekRaw, isPaused, appRaw) {
        staged = true;
        failed = false;
        paused = !!isPaused;
        showAgents = true;
        dayOffset = 0;
        customDate = "";
        categoryFilter = "";
        if (dayRaw) {
            const parsedDay = ST.parseDay(dayRaw);
            if (parsedDay) dayData = parsedDay;
        } else {
            dayData = ST.emptyDay();
        }
        if (weekRaw) {
            const parsedWeek = ST.parseWeek(weekRaw);
            if (parsedWeek) weekData = parsedWeek;
        } else {
            weekData = ST.emptyWeek();
        }
        if (appRaw) {
            const parsedApp = ST.parseApp(appRaw);
            if (parsedApp) {
                appData = parsedApp;
                selectedApp = parsedApp.key;
            }
        } else {
            selectedApp = "";
            appData = ST.emptyApp();
        }
        appLoading = false;
        ready = true;
    }

    function refresh() {
        if (staged) return;
        if (!statusProc.running) statusProc.running = true;
        const targetDate = customDate !== "" ? customDate : (dayOffset < 0 ? ST.isoDateOffset(dayOffset) : "");
        const dayCmd = [Paths.bin + "/kuwai-screentime", "today", "--json"];
        if (targetDate !== "") dayCmd.push("--date", targetDate);
        dayProc.running = false;
        dayProc.command = dayCmd;
        dayProc.running = true;
        if (mode === "week" && !weekProc.running) weekProc.running = true;
        if (selectedApp !== "" && !appProc.running) {
            appReqSeq++;
            appProc.reqSeq = appReqSeq;
            appProc.reqKey = selectedApp;
            const aCmd = [Paths.bin + "/kuwai-screentime", "app", selectedApp, "--json"];
            if (targetDate !== "") aCmd.push("--date", targetDate);
            appProc.command = aCmd;
            appProc.running = true;
        }
    }

    function togglePause() {
        if (staged) { paused = !paused; return; }
        if (actionProc.running) return;
        actionProc.command = [Paths.bin + "/kuwai-screentime", paused ? "resume" : "pause"];
        actionProc.running = true;
    }

    readonly property bool away: Saver.showing || Saver.locked || Saver.screensOff
    function clear() {
        if (watchers > 0 || staged) return;
        dayData = ST.emptyDay();
        weekData = ST.emptyWeek();
        appData = ST.emptyApp();
        selectedApp = "";
        appLoading = false;
        ready = false;
        if (typeof gc === "function") Qt.callLater(gc);
    }
    onAwayChanged: if (away && watchers === 0 && !staged && ready) clear()
    Timer {
        interval: Theme.panelForgetMs
        running: root.watchers === 0 && !root.staged && root.ready
        onTriggered: root.clear()
    }
    Timer {
        interval: Theme.panelPollMs * 3
        repeat: true
        running: root.watchers > 0 && !root.staged && !root.failed && !Saver.screensOff && !Saver.locked
        onTriggered: root.refresh()
    }

    Process {
        id: statusProc
        command: [Paths.bin + "/kuwai-screentime", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                const s = ST.parseStatus(text);
                if (s) root.paused = s.paused;
            }
        }
    }

    Process {
        id: dayProc
        command: [Paths.bin + "/kuwai-screentime", "today", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = ST.parseDay(text);
                if (d) {
                    root.dayData = d;
                    root.ready = true;
                    root.failed = false;
                } else {
                    root.failed = true;
                }
            }
        }
        onExited: code => { if (code !== 0) root.failed = true; }
    }

    Process {
        id: weekProc
        command: [Paths.bin + "/kuwai-screentime", "week", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                const w = ST.parseWeek(text);
                if (w) {
                    root.weekData = w;
                    root.ready = true;
                    root.failed = false;
                }
            }
        }
    }

    Process {
        id: appProc
        property int reqSeq: 0
        property string reqKey: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (appProc.reqSeq !== root.appReqSeq || appProc.reqKey !== root.selectedApp) return;
                const a = ST.parseApp(text);
                if (a && a.key === root.selectedApp) root.appData = a;
                root.appLoading = false;
            }
        }
        onExited: if (appProc.reqSeq === root.appReqSeq) root.appLoading = false
    }

    Process {
        id: actionProc
        onExited: code => { if (code === 0) root.refresh(); }
    }
}
