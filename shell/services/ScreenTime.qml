pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "screentime.mjs" as ST

Singleton {
    id: root

    property int watchers: 0
    function watch() { watchers++; }
    function unwatch() { watchers = Math.max(0, watchers - 1); }

    property bool staged: false
    property bool ready: false
    property bool weekLoaded: false
    property bool failed: false
    property bool paused: false
    property bool showAgents: true
    property string mode: "day"
    property int dayOffset: 0
    property string customDate: ""
    property string categoryFilter: ""
    property string selectedApp: ""
    property bool appLoading: false
    readonly property bool appReady: selectedApp !== "" && !appLoading && appData.key === selectedApp
    property var dayData: ST.emptyDay()
    property var weekData: ST.emptyWeek()
    property var appData: ST.emptyApp()

    readonly property var categoryOptions: ST.CATEGORY_OPTIONS
    readonly property var limitPresets: ST.LIMIT_PRESETS
    readonly property var activeApps: mode === "week" ? weekData.apps : dayData.apps
    readonly property real totalSeconds: mode === "week" ? weekData.totalSeconds : dayData.totalSeconds
    readonly property string totalText: ST.formatDuration(totalSeconds)
    readonly property string requestDate: ST.targetDate(dayOffset, customDate)
    readonly property string dayLabel: ST.formatDayLabel(dayOffset, requestDate || dayData.date)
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
    readonly property int pageSize: ST.APP_LIST_LIMIT
    property int rowLimit: pageSize
    onModeChanged: rowLimit = ST.APP_LIST_LIMIT
    onRequestDateChanged: rowLimit = ST.APP_LIST_LIMIT
    onCategoryFilterChanged: rowLimit = ST.APP_LIST_LIMIT
    readonly property var appList: ST.appListView(rows, rowLimit)
    function moreApps() { rowLimit += ST.APP_LIST_LIMIT; }
    readonly property string listTitle: ST.appListTitle(mode, categoryFilter)
    readonly property var appTitles: ST.appDetailTitles(mode, dayLabel)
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
        ready: ready && (mode !== "week" || weekLoaded),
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
        startApp();
    }

    function closeApp() {
        selectedApp = "";
        appLoading = false;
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
        weekLoaded = true;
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
        startDay();
        if (mode === "week") startWeek();
        if (selectedApp !== "") startApp();
    }

    function startDay() {
        if (staged) return;
        if (dayProc.running) { dayProc.again = true; return; }
        const d = requestDate;
        const cmd = [Paths.bin + "/kuwai-screentime", "today", "--json"];
        if (d !== "") cmd.push("--date", d);
        dayProc.want = d;
        dayProc.command = cmd;
        dayProc.running = true;
    }

    function startWeek() {
        if (staged) return;
        if (weekProc.running) { weekProc.again = true; return; }
        weekProc.running = true;
    }

    function startApp() {
        if (staged || selectedApp === "") return;
        if (appProc.running) { appProc.again = true; return; }
        const d = requestDate;
        const cmd = [Paths.bin + "/kuwai-screentime", "app", selectedApp, "--json"];
        if (d !== "") cmd.push("--date", d);
        appProc.wantKey = selectedApp;
        appProc.wantDate = d;
        appProc.command = cmd;
        appProc.running = true;
    }

    function togglePause() {
        if (staged) { paused = !paused; return; }
        if (actionProc.running) return;
        actionProc.command = [Paths.bin + "/kuwai-screentime", paused ? "resume" : "pause"];
        actionProc.running = true;
    }

    readonly property bool away: Saver.sessionAway
    function clear() {
        if (watchers > 0 || staged) return;
        dayData = ST.emptyDay();
        weekData = ST.emptyWeek();
        appData = ST.emptyApp();
        selectedApp = "";
        appLoading = false;
        ready = false;
        weekLoaded = false;
        rowLimit = ST.APP_LIST_LIMIT;
        failed = false;
        dayOffset = 0;
        customDate = "";
        categoryFilter = "";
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
        running: root.watchers > 0 && !root.staged && !Saver.screensOff && !Saver.locked
        triggeredOnStart: true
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
        property string want: ""
        property bool again: false
        command: [Paths.bin + "/kuwai-screentime", "today", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.staged || dayProc.again || dayProc.want !== root.requestDate) return;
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
        onExited: code => {
            if (dayProc.again) { dayProc.again = false; Qt.callLater(root.startDay); return; }
            if (code !== 0 && !root.staged && dayProc.want === root.requestDate) root.failed = true;
        }
    }

    Process {
        id: weekProc
        property bool again: false
        command: [Paths.bin + "/kuwai-screentime", "week", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.staged || weekProc.again) return;
                const w = ST.parseWeek(text);
                if (w) {
                    root.weekData = w;
                    root.weekLoaded = true;
                    root.failed = false;
                } else if (root.mode === "week") {
                    root.failed = true;
                }
            }
        }
        onExited: code => {
            if (weekProc.again) { weekProc.again = false; Qt.callLater(root.startWeek); return; }
            if (code !== 0 && !root.staged && root.mode === "week") root.failed = true;
        }
    }

    Process {
        id: appProc
        property string wantKey: ""
        property string wantDate: ""
        property bool again: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.staged || appProc.again) return;
                if (appProc.wantKey !== root.selectedApp || appProc.wantDate !== root.requestDate) return;
                const a = ST.parseApp(text);
                if (a && a.key === root.selectedApp) root.appData = a;
                root.appLoading = false;
            }
        }
        onExited: {
            if (appProc.again) { appProc.again = false; Qt.callLater(root.startApp); return; }
            if (appProc.wantKey === root.selectedApp) root.appLoading = false;
        }
    }

    Process {
        id: actionProc
        onExited: code => { if (code === 0) root.refresh(); }
    }
}
