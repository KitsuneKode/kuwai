// System, grown out of the island: one of the island's sections (Agents ·
// Usage · System · Cleanup, the strip at its top right; ⌥3). The machine at a
// glance (what Waybar's cpu, memory, gpuinfo, sensorsinfo and updates modules
// showed) and the quick switches that lived beside them. Opened by the rings
// in the expanded island, the hover view's gauge, the launcher, its shortcut,
// `kuwai system`. "vitals" (the old machine + usage panel) is an alias for it
// (Island.aliases); what that panel added is here (memory by app), and the
// agents' usage is the Usage section beside it.
//
//   System                                       up 1d 11h · load 2.1
//   CPU  23%  85°      ▁▃▂▅▁▁▂▇▃▁▂▁▄▂▁▃   (16 threads)    Fans 3700 · 4000 rpm
//   Memory  9.1 GB of 16 GB in use   ●●●●●●●○○○ (by app: point at the dots)
//   NVIDIA GPU · 72° · 28 W  33%  ━━━━────  VRAM 1.2 of 6 GB
//   [ Game mode ] [ Night light ] [ Caffeine ] [ Focus ]
//   12 updates available                                 Review and update ›
//
// Numbers that need a process (kuwai-procs, hyprctl) are read only while this
// is open: the poll lives in the panel and goes with it (Theme.panelPollMs).
import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/keynav.mjs" as Nav
import "../../services/sizes.mjs" as Sizes
import "../../services/cacheTools.mjs" as CacheTools
import "../../services/diskHealth.mjs" as DiskHealth
import "../../services/memparts.mjs" as MemParts
import "../../services/powerProbe.mjs" as PP
import "../../services/systemstats.mjs" as Stats

FocusScope {
    id: sys
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("system")
    property bool inStrip: false
    property string tab: "overview"
    readonly property bool overview: tab === "overview"
    property string detail: ""
    property Item detailFrom: null
    property string detailVia: "pointer"
    readonly property bool resting: overview && detail === ""
    readonly property bool listTab: ["activity", "screentime", "network", "ports", "security"].indexOf(tab) >= 0
    readonly property bool dgpu: hasNvidia && SystemStats.gpuVendor !== "amd"
    function openDetail(kind, from, how) {
        if (["cpu", "gpu", "battery"].indexOf(kind) < 0) return;
        detailFrom = from || null;
        detailVia = how === "key" ? "key" : "pointer";
        detail = kind;
        Island.pushLayer("system-detail", "Overview", () => { sys.closeDetail(); }, true);
    }
    function filterList(q) {
        const v = activityTab.item || portsTab.item;
        if (v && v.openFilter) v.openFilter(String(q || ""));
    }
    function closeDetail() {
        if (detail === "") return;
        detail = "";
        Island.popLayer("system-detail");
        const back = detailFrom;
        detailFrom = null;
        if (back && back.visible) Qt.callLater(() => back.forceActiveFocus(sys.detailVia === "key" ? Qt.TabFocusReason : Qt.MouseFocusReason));
    }
    readonly property var groups: [
        { id: "overview", label: "Overview", views: [{ id: "overview", label: "Summary" }, { id: "gpu", label: "GPU" }] },
        { id: "activity", label: "Activity", views: [{ id: "activity", label: "Apps" }, { id: "screentime", label: "Screen time" }] },
        { id: "network", label: "Network", views: [{ id: "network", label: "Connections" }, { id: "ports", label: "Ports" }] },
        { id: "security", label: "Security", views: [{ id: "security", label: "Security" }] }
    ]
    readonly property var tabOrder: ["overview", "gpu", "activity", "screentime", "network", "ports", "security"]
    function groupOf(view) { return groups.find(g => g.views.some(v => v.id === view)) || groups[0]; }
    readonly property var group: groupOf(tab)
    property var lastView: ({})
    onTabChanged: { const m = Object.assign({}, lastView); m[group.id] = tab; lastView = m; if (tab !== "overview") closeDetail(); }
    function pickGroup(id) {
        const g = groups.find(x => x.id === id);
        if (!g || g.id === group.id) return;
        const back = lastView[g.id];
        tab = back && g.views.some(v => v.id === back) ? back : g.views[0].id;
    }
    readonly property string loadWords: {
        if (!SystemStats.load) return "";
        const v = parseFloat(SystemStats.load.split(" ")[0]);
        if (!(v >= 0)) return "";
        const cores = Math.max(1, SystemStats.cores.length || 1);
        const r = v / cores;
        return r >= 0.85 ? "heavy load" : r >= 0.45 ? "busy" : "quiet";
    }
    readonly property string headerMeta: [uptime, loadWords].filter(x => x).join(" · ")
    readonly property bool headerPower: true
    focus: true
    implicitWidth: Theme.panelM
    implicitHeight: col.implicitHeight + Theme.s4 + Theme.s5

    Component.onCompleted: { showDisks = showDisks || (Alerts.active.length > 0 && !!Alerts.active[0].disk); SystemStats.watch(); takeIslandTab(); placed = true; if (Battery.present) Battery.readLimit(); }
    property bool placed: false
    property bool showDisks: false
    function openCaches(how) {
        if (Island.panel === "system") {
            Island.cleanupView = "caches";
            Island.switchTo("cleanup");
        } else Island.open("caches", Island.screen, how, "island");
    }
    function takeIslandTab() {
        if (Island.systemTab === "") return;
        const wanted = Island.systemTab.startsWith("detail:") ? Island.systemTab.slice(7) : "";
        if (wanted !== "") { tab = "overview"; openDetail(wanted, null, "pointer"); }
        else if (tabOrder.indexOf(Island.systemTab) >= 0) tab = Island.systemTab;
        Island.systemTab = "";
    }
    Connections {
        target: Island
        function onSystemTabChanged() { sys.takeIslandTab(); }
    }
    Component.onDestruction: { Island.popLayer("system-detail"); SystemStats.unwatch(); }
    function typing() {
        const f = sys.Window.window ? sys.Window.window.activeFocusItem : null;
        return !!f && f.cursorPosition !== undefined && f.selectByMouse !== undefined;
    }
    Keys.onPressed: e => {
        Island.noteKey();
        const step = Nav.tabCycle(e.key, e.modifiers);
        if (step) {
            tab = tabOrder[Nav.cycleIndex(tabOrder.indexOf(tab), tabOrder.length, step)];
            e.accepted = true;
            return;
        }
        const at = Nav.digitTab(e.key, e.modifiers, groups.length);
        if (at >= 0) {
            pickGroup(groups[at].id);
            e.accepted = true;
            return;
        }
        const hop = Nav.bracketStep(e.key, e.modifiers, typing());
        if (hop) {
            const gi = groups.findIndex(g => g.id === group.id);
            pickGroup(groups[Nav.cycleIndex(gi, groups.length, hop)].id);
            e.accepted = true;
        }
    }

    // Memory by what holds it: what each app can't drop, shared pages split, so a browser's twenty processes count once.
    property var memApps: []
    property bool memReady: false
    property bool memFailed: false
    readonly property string memHint: Theme.textScale >= 1.5 ? "" : memFailed ? " · app memory unavailable" : !memReady ? " · reading apps" : ""
    Process {
        id: memProbe
        command: [Paths.bin + "/kuwai-activity", "--by-app"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const apps = JSON.parse(text);
                    sys.memApps = Array.isArray(apps) ? apps : [];
                    sys.memReady = true;
                    sys.memFailed = false;
                } catch (e) { sys.memFailed = true; }
            }
        }
        onExited: (code, status) => { if (code !== 0) sys.memFailed = true; }
    }
    TickListener { every: "fiveSeconds"; running: sys.resting; triggeredOnStart: true; onTriggered: if (!memProbe.running) memProbe.running = true }

    // Game mode: HyDE's when it's installed, else kuwai's own gaming mode (the
    // same as Super+Alt+G); both turn animations off, which is what's read.
    readonly property bool gameMode: SessionState.values.mode === "gaming"
    function toggleGame() {
        Quickshell.execDetached(["hyprctl", "eval", "kuwai.mode_toggle('gaming')"]);
    }

    property string uptime: ""
    Process {
        running: true
        command: ["cat", "/proc/uptime"]
        stdout: StdioCollector {
            onStreamFinished: {
                const s = Math.floor(parseFloat(text));
                if (!Number.isFinite(s)) return;
                const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60);
                sys.uptime = "up " + (d ? d + "d " : "") + (d || h ? h + "h " : "") + m + "m";
            }
        }
    }

    // The tallest a panel may be: the island's surface (IslandBar: at most
    // 640, the screen less 24), less its 40 of margin and the 34 of the
    // section strip above the panel. What's left after the header, the CPU
    // card and the switches is the readings' room.
    readonly property bool hasNvidia: SystemStats.gpuState !== ""
    readonly property bool hasIntel: SystemStats.igpuMax > 0
    readonly property var disks: Alerts.disks
    property int diskIdx: -1
    readonly property var activeDisk: {
        if (!disks.length) return null;
        if (diskIdx >= 0 && diskIdx < disks.length) return disks[diskIdx];
        return disks[DiskHealth.worst(disks)];
    }
    property var storageReport: PanelCache.get("storage")
    property bool storageScanning: false
    Process {
        id: storageProbe
        running: sys.resting && !sys.storageReport
        command: [Paths.bin + "/kuwai-storage", "scan"]
        onRunningChanged: if (running) sys.storageScanning = true
        stdout: StdioCollector {
            onStreamFinished: {
                try { sys.storageReport = JSON.parse(text); PanelCache.put("storage", sys.storageReport); } catch (e) {}
                sys.storageScanning = false;
            }
        }
        onExited: sys.storageScanning = false
    }
    readonly property string curveSpan: "Last " + Math.round(Stats.HISTORY_MAX * Stats.HISTORY_PERIOD) + " s"
    readonly property real cpuTop: Stats.steppedCeiling(SystemStats.cpuHistory)
    readonly property var tempBand: Stats.tempWindow(SystemStats.tempHistory)
    readonly property real netTop: Stats.rateCeiling(SystemStats.netRxHistory.concat(SystemStats.netTxHistory))
    readonly property real diskTop: Stats.rateCeiling(SystemStats.diskReadHistory.concat(SystemStats.diskWriteHistory))
    readonly property bool ioStacked: col.width / 2 < Theme.sp(220)
    function back(series, i, of) {
        const at = series.length - (of.length - i);
        return at >= 0 && at < series.length ? series[at] : NaN;
    }
    function rateOr(series, rate) { return series.length ? Stats.formatRate(rate) : "–"; }
    function toStorage() {
        if (readingsBox.item) readingsBox.item.toStorage();
    }
    readonly property real ceiling: Math.min(640, Theme.screenSize(Screen, "height", 1080) - 24) - 40 - Theme.sp(34)
    readonly property real overviewRoom: Math.min(Island.room(inStrip), Theme.screenSize(Screen, "height", 1080) - 64)
        - 40 - (inStrip ? 0 : head.height + col.spacing) - tabRow.height - tiles.height
        - (SystemStats.updates > 0 ? upd.height + col.spacing : 0) - col.spacing * 3
    readonly property real room: Math.max(0, overviewRoom - cpuBox.height)
    readonly property real activityRoom: Math.min(ceiling, Island.room(inStrip) - 40)
        - (inStrip ? 0 : head.height + col.spacing) - tabRow.height - col.spacing

    Column {
        id: col
        x: Theme.s4; y: sys.inStrip ? Theme.s2 : Theme.s4
        width: parent.width - Theme.s4 * 2
        spacing: 14

        Item {
            id: head
            visible: !sys.inStrip
            width: parent.width; height: 26
            Label { id: headTitle; anchors.verticalCenter: parent.verticalCenter; text: "System"; size: Theme.tTitle3; weight: Theme.wSemibold }
            Label {
                anchors { left: headTitle.right; leftMargin: Theme.s3; right: powerPill.visible ? powerPill.left : parent.right; rightMargin: powerPill.visible ? Theme.s2 : 0; verticalCenter: parent.verticalCenter }
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideLeft
                text: sys.headerMeta
                size: Theme.tSub; color: Theme.textTertiary; tabular: true
            }
            PowerModePill {
                id: powerPill
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            }
        }

        Item {
            id: tabRow
            width: parent.width
            readonly property bool split: sys.group.views.length > 1
            readonly property Item views: subs.count > 0 ? subs.itemAt(sys.groups.findIndex(g => g.id === sys.group.id)) : null
            readonly property real viewsW: views ? views.implicitWidth : 0
            readonly property bool below: split && tabs.implicitWidth + Theme.s3 + viewsW > width
            height: tabs.height + (below && views ? Theme.s2 + views.height : 0)
            Segmented {
                id: tabs
                focus: true
                width: Math.min(implicitWidth, parent.width)
                label: "System section"
                options: sys.groups.map(g => ({ id: g.id, label: g.label }))
                current: sys.group.id
                onPicked: id => sys.pickGroup(id)
            }
            Repeater {
                id: subs
                model: sys.groups
                Segmented {
                    required property var modelData
                    visible: modelData.views.length > 1 && sys.group.id === modelData.id
                    x: tabRow.below ? 0 : tabRow.width - width
                    y: tabRow.below ? tabs.height + Theme.s2 : 0
                    width: Math.min(implicitWidth, tabRow.width)
                    label: modelData.label
                    options: modelData.views
                    current: sys.tab
                    onPicked: id => sys.tab = id
                }
            }
        }

        Loader {
            id: gpuTab
            width: parent.width
            active: sys.tab === "gpu"
            visible: active
            sourceComponent: GpuView { maxHeight: sys.activityRoom }
        }

        Item {
            id: listFrame
            visible: sys.listTab
            width: parent.width
            height: visible ? sys.activityRoom : 0
            Loader {
                id: activityTab
                width: parent.width
                active: sys.tab === "activity"
                visible: active
                sourceComponent: ActivityView { maxHeight: sys.activityRoom }
            }

            Loader {
                id: portsTab
                width: parent.width
                active: sys.tab === "ports"
                visible: active
                sourceComponent: PortsView { maxHeight: sys.activityRoom }
            }

            Loader {
                id: networkTab
                width: parent.width
                active: sys.tab === "network"
                visible: active
                sourceComponent: NetworkView { maxHeight: sys.activityRoom }
            }

            Loader {
                id: securityTab
                width: parent.width
                active: sys.tab === "security"
                visible: active
                sourceComponent: SecurityView { maxHeight: sys.activityRoom }
            }

            Loader {
                id: screenTimeTab
                width: parent.width
                active: sys.tab === "screentime"
                visible: active
                sourceComponent: ScreenTimeView { maxHeight: sys.activityRoom }
            }
        }

        Loader {
            id: detailTab
            width: parent.width
            active: sys.overview && sys.detail !== ""
            visible: active
            onLoaded: item.forceActiveFocus(sys.detailVia === "key" ? Qt.TabFocusReason : Qt.MouseFocusReason)
            sourceComponent: TelemetryDetailView {
                kind: sys.detail
                maxHeight: sys.activityRoom
                onPicked: k => sys.detail = k
                onLeave: sys.closeDetail()
            }
        }

        // ── CPU ──────────────────────────────────────────────────────────
        Item {
            id: cpuBox
            visible: sys.resting
            width: parent.width
            height: cpuCard.height
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: "CPU details: watts, undervolt and clocks"
            Accessible.description: SystemStats.performanceLine
            Accessible.onPressAction: sys.openDetail("cpu", cpuBox, "key")
            Keys.onPressed: e => { Island.noteKey(); if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sys.openDetail("cpu", cpuBox, "key"); e.accepted = true; } }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; Accessible.ignored: true; onClicked: sys.openDetail("cpu", cpuBox) }
            HoverHandler { id: cpuHover }
            Card {
                id: cpuCard
                spacing: Theme.s2
                Row {
                    spacing: 18
                    Column {
                        id: cpuSummary
                        width: Math.max(128, cpuNumbers.implicitWidth)
                        spacing: 2
                        Label { text: "CPU"; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
                        Row {
                            id: cpuNumbers
                            spacing: 8
                            Label { text: Math.round(SystemStats.cpu * 100) + "%"; size: Theme.tTitle1; weight: Theme.wSemibold; rounded: true; tabular: true }
                            Label {
                                anchors.baseline: parent.children[0].baseline
                                visible: SystemStats.cpuTemp > 0
                                text: SystemStats.cpuTemp + "°"
                                size: Theme.tCallout; weight: Theme.wMedium; rounded: true
                                color: SystemStats.tempTone(SystemStats.cpuTemp) === "hot" ? Theme.red : SystemStats.tempTone(SystemStats.cpuTemp) === "warm" ? Theme.orange : Theme.textSecondary
                            }
                        }
                        Label { text: SystemStats.fans.length ? "Fans " + SystemStats.fans.join(" · ") + " rpm" : ""; size: Theme.tFootnote; color: Theme.textTertiary }
                    }
                    // One bar per thread, narrower when there are many (32
                    // threads at 14 px ran out of the card).
                    Row {
                        id: bars
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        HoverHandler { id: barsHover }
                        readonly property real room: col.width - 28 - cpuSummary.width - parent.spacing
                        readonly property real barW: Math.max(3, Math.min(14, (room + spacing) / Math.max(1, SystemStats.cores.length) - spacing))
                        Repeater {
                            model: SystemStats.cores.length
                            Item {
                                required property int index
                                readonly property real v: SystemStats.cores[index] || 0
                                readonly property int thread: SystemStats.threadIds[index] ?? index
                                readonly property string kind: SystemStats.coreKind(thread)
                                readonly property real mhz: SystemStats.coreMHz[thread] || 0
                                width: bars.barW; height: 48
                                HoverHandler { id: coreHover }
                                Tip {
                                    text: ["Thread " + parent.thread, parent.kind, Math.round(parent.v * 100) + "%", parent.mhz ? (parent.mhz / 1000).toFixed(1) + " GHz" : ""].filter(x => x).join(" · ")
                                    shown: coreHover.hovered
                                }
                                Rectangle { anchors.fill: parent; radius: 4; color: Theme.wash(1) }
                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    width: parent.width; radius: 4
                                    height: Math.max(3, parent.height * parent.v)
                                    color: Theme.lively(parent.v > 0.9 ? Theme.red : parent.v > 0.7 ? Theme.orange : Theme.accent)
                                    Behavior on height { NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                                }
                            }
                        }
                    }
                }
                HistoryCurve {
                    visible: sys.overviewRoom >= Theme.sp(200)
                    width: parent.width
                    plotH: Theme.sp(28)
                    values: SystemStats.cpuHistory
                    secondary: SystemStats.tempHistory.length >= 2 ? SystemStats.tempHistory.map(t => (t - sys.tempBand[0]) / (sys.tempBand[1] - sys.tempBand[0]) * sys.cpuTop) : []
                    ceiling: sys.cpuTop
                    maxLabel: sys.curveSpan + " · up to " + sys.cpuTop + "%" + (SystemStats.tempHistory.length >= 2 ? " · temperature dashed" : "")
                    label: "CPU over the " + sys.curveSpan.toLowerCase()
                    valueText: i => {
                        const t = sys.back(SystemStats.tempHistory, i, SystemStats.cpuHistory);
                        return Math.round(SystemStats.cpuHistory[i]) + "%" + (t > 0 ? " · " + Math.round(t) + "°" : "");
                    }
                }
                Label {
                    width: parent.width
                    text: SystemStats.performanceLine || (SystemStats.cores.length ? SystemStats.cores.length + " threads · " + sys.curveSpan.toLowerCase() : "Reading CPU activity…")
                    size: Theme.tFootnote; color: Theme.textSecondary; tabular: true
                    elide: Text.ElideRight
                }
            }
            DetailChevron { shown: cpuHover.hovered || cpuBox.activeFocus }
            Tip { text: SystemStats.performanceLine || PP.teaser("cpu"); shown: cpuHover.hovered && !barsHover.hovered; below: true }
            FocusRing { cornerRadius: Theme.r3 }
        }

        // The readings below the CPU scroll when they would not fit; the
        // switches under them never leave the panel. (Memory by app made the
        // column taller than the island's ceiling: on a 1080-high screen the
        // four switches were cut off at the bottom edge, seen 2026-11-17.)
        OnceLoader {
          id: readingsBox
          wanted: sys.placed && sys.resting
          width: parent.width
          sourceComponent: Item {
          implicitHeight: readings.height
          function toStorage() {
              if (!storageCard.visible) return;
              readings.contentY = Math.max(0, Math.min(storageCard.y - Theme.sp(Theme.s3), readings.contentHeight - readings.height));
          }
        Flickable {
            id: readings
            width: parent.width
            height: Math.min(readCol.implicitHeight, sys.room)
            contentHeight: readCol.implicitHeight
            clip: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            function toDisks() { if (sys.showDisks) sys.toStorage(); }
            onContentHeightChanged: toDisks()
            onHeightChanged: toDisks()
            onMovementStarted: sys.showDisks = false
        Column {
            id: readCol
            width: readings.width
            spacing: col.spacing

        // ── Memory, by what holds it (Clove's storage bar) ───────────────
        // One big number, the dots by app, a legend that lights with them.
        Card {
            LinkedBar {
                width: parent.width
                title: "Memory"
                big: SystemStats.bytes(SystemStats.memUsed)
                caption: "of " + SystemStats.bytes(SystemStats.memTotal) + " in use"
                    + (SystemStats.swapUsed > Sizes.MB ? " · swap " + SystemStats.bytes(SystemStats.swapUsed) : "")
                    + sys.memHint
                total: Sizes.inGB(SystemStats.memTotal)
                unit: " GB"
                parts: {
                    const pal = [Theme.blue, Theme.green, Theme.indigo, Theme.cyan, Theme.mint];
                    return MemParts.parts(sys.memApps, SystemStats.memUsed, SystemStats.compressedUsed, SystemStats.compressedHeld)
                        .map((p, i) => ({ label: p.label, value: Sizes.inGB(p.bytes), detail: p.detail,
                            color: p.kind === "compressed" ? Theme.brown : p.kind === "rest" ? Theme.gray : pal[i % pal.length] }));
                }
            }
        }

        // ── GPU ──────────────────────────────────────────────────────────
        // Two GPUs sit side by side: one row instead of two cards' height.
        Row {
            width: parent.width
            spacing: col.spacing
            // From the readings, not from the cards' own `visible`: an item
            // inside a hidden row reports false, so the row asking its cards
            // never showed (both GPU cards vanished, seen 2026-11-17).
            visible: sys.hasNvidia || sys.hasIntel
        Item {
            id: nvidia
            width: sys.hasIntel ? (parent.width - parent.spacing) / 2 : parent.width
            height: nvidiaCard.implicitHeight
            visible: sys.hasNvidia
            activeFocusOnTab: true
            function go(how) { if (sys.dgpu) sys.openDetail("gpu", nvidia, how); else sys.tab = "gpu"; }
            Accessible.role: Accessible.Button
            Accessible.name: sys.dgpu ? "GPU details: why it's awake, power and clocks" : "Open GPU monitor"
            Accessible.onPressAction: nvidia.go("key")
            Keys.onPressed: e => { Island.noteKey(); if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { nvidia.go("key"); e.accepted = true; } }
            Card {
                id: nvidiaCard
                width: parent.width
                Meter {
                    readonly property bool asleep: SystemStats.gpuState === "suspended"
                    readonly property bool unread: !asleep && !SystemStats.gpuRead
                    title: (SystemStats.gpuVendor === "amd" ? "AMD GPU" : "NVIDIA GPU") + (SystemStats.gpuTemp && !asleep ? "  ·  " + SystemStats.gpuTemp + "°" : "") + (SystemStats.gpuPower && !unread ? "  ·  " + Math.round(SystemStats.gpuPower) + " W" : "")
                    value: asleep || unread ? 0 : SystemStats.gpu
                    big: asleep ? "Asleep" : unread ? "No reading" : Math.round(SystemStats.gpu * 100) + "%"
                    detail: asleep ? "Powered down: nothing is using it"
                          : SystemStats.gpuState === "cooling" ? "Video memory is off"
                          : unread ? "Driver not answering"
                          : "VRAM " + SystemStats.bytes(Sizes.fromMiB(SystemStats.gpuMemUsed)) + " of " + SystemStats.bytes(Sizes.fromMiB(SystemStats.gpuMemTotal))
                }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; Accessible.ignored: true; onClicked: nvidia.go("pointer") }
            HoverHandler { id: nvHover }
            DetailChevron { shown: sys.dgpu && (nvHover.hovered || nvidia.activeFocus) }
            Tip { text: sys.dgpu ? PP.teaser("gpu") : ""; shown: nvHover.hovered; below: true }
            FocusRing { cornerRadius: Theme.r3 }
        }

        // The Intel GPU (it drives the laptop screen): busy is the time it wasn't asleep; its clock without that.
        Item {
            id: intel
            width: sys.hasNvidia ? (parent.width - parent.spacing) / 2 : parent.width
            height: intelCard.implicitHeight
            visible: sys.hasIntel
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: "Open GPU monitor"
            Accessible.onPressAction: sys.tab = "gpu"
            Keys.onPressed: e => { Island.noteKey(); if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sys.tab = "gpu"; e.accepted = true; } }
            Card {
                id: intelCard
                width: parent.width
                Meter {
                    readonly property bool measured: SystemStats.igpuBusy >= 0
                    title: "Intel GPU (integrated)"
                    value: measured ? SystemStats.igpuBusy : SystemStats.igpuMax ? SystemStats.igpuMHz / SystemStats.igpuMax : 0
                    big: measured ? Math.round(SystemStats.igpuBusy * 100) + "%" : SystemStats.igpuMHz ? SystemStats.igpuMHz + " MHz" : "Idle"
                    detail: "Clock " + SystemStats.igpuMHz + " of " + SystemStats.igpuMax + " MHz"
                }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; Accessible.ignored: true; onClicked: sys.tab = "gpu" }
            FocusRing { cornerRadius: Theme.r3 }
        }

        }   // the GPU row

        Grid {
            width: parent.width
            columns: sys.ioStacked ? 1 : 2
            columnSpacing: col.spacing
            rowSpacing: col.spacing
            readonly property real cellW: sys.ioStacked ? width : (width - columnSpacing) / 2
            Item {
                id: netBox
                width: parent.cellW
                height: netCard.implicitHeight
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: "Network, down " + sys.rateOr(SystemStats.netRxHistory, SystemStats.netRxRate) + ", up " + sys.rateOr(SystemStats.netTxHistory, SystemStats.netTxRate) + ": open connections"
                Accessible.onPressAction: sys.tab = "network"
                Keys.onPressed: e => { Island.noteKey(); if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sys.tab = "network"; e.accepted = true; } }
                Card {
                    id: netCard
                    width: parent.width
                    spacing: Theme.s1
                    Label { text: "Network"; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
                    Label {
                        width: parent.width
                        elide: Text.ElideRight
                        text: "↓ " + sys.rateOr(SystemStats.netRxHistory, SystemStats.netRxRate) + "   ↑ " + sys.rateOr(SystemStats.netTxHistory, SystemStats.netTxRate)
                        size: Theme.tCallout; weight: Theme.wSemibold; tabular: true
                    }
                    HistoryCurve {
                        width: parent.width
                        plotH: Theme.sp(32)
                        values: SystemStats.netRxHistory
                        secondary: SystemStats.netTxHistory
                        ceiling: sys.netTop
                        maxLabel: "up to " + Stats.formatRate(sys.netTop)
                        label: "Network over the " + sys.curveSpan.toLowerCase() + ", down solid, up dashed"
                        valueText: i => "↓ " + Stats.formatRate(SystemStats.netRxHistory[i]) + " ↑ " + Stats.formatRate(sys.back(SystemStats.netTxHistory, i, SystemStats.netRxHistory))
                    }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; Accessible.ignored: true; onClicked: sys.tab = "network" }
                HoverHandler { id: netHover }
                DetailChevron { shown: netHover.hovered || netBox.activeFocus }
                FocusRing { cornerRadius: Theme.r3 }
            }
            Item {
                id: diskBox
                width: parent.cellW
                height: diskCard.implicitHeight
                readonly property bool linked: storageCard.visible
                activeFocusOnTab: linked
                Accessible.role: linked ? Accessible.Button : Accessible.Grouping
                Accessible.name: "Disk, read " + sys.rateOr(SystemStats.diskReadHistory, SystemStats.diskReadRate) + ", write " + sys.rateOr(SystemStats.diskWriteHistory, SystemStats.diskWriteRate) + (linked ? ": show storage" : "")
                Accessible.onPressAction: sys.toStorage()
                Keys.onPressed: e => { Island.noteKey(); if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sys.toStorage(); e.accepted = true; } }
                Card {
                    id: diskCard
                    width: parent.width
                    spacing: Theme.s1
                    Label { text: "Disk"; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
                    Label {
                        width: parent.width
                        elide: Text.ElideRight
                        text: "R " + sys.rateOr(SystemStats.diskReadHistory, SystemStats.diskReadRate) + "   W " + sys.rateOr(SystemStats.diskWriteHistory, SystemStats.diskWriteRate)
                        size: Theme.tCallout; weight: Theme.wSemibold; tabular: true
                    }
                    HistoryCurve {
                        width: parent.width
                        plotH: Theme.sp(32)
                        tone: Theme.cyan
                        values: SystemStats.diskReadHistory
                        secondary: SystemStats.diskWriteHistory
                        ceiling: sys.diskTop
                        maxLabel: "up to " + Stats.formatRate(sys.diskTop)
                        label: "Disk over the " + sys.curveSpan.toLowerCase() + ", read solid, write dashed"
                        valueText: i => "R " + Stats.formatRate(SystemStats.diskReadHistory[i]) + " W " + Stats.formatRate(sys.back(SystemStats.diskWriteHistory, i, SystemStats.diskReadHistory))
                    }
                }
                MouseArea { anchors.fill: parent; enabled: diskBox.linked; cursorShape: Qt.PointingHandCursor; Accessible.ignored: true; onClicked: sys.toStorage() }
                HoverHandler { id: diskHover }
                DetailChevron { shown: diskBox.linked && (diskHover.hovered || diskBox.activeFocus) }
                FocusRing { cornerRadius: Theme.r3 }
            }
        }

        Item {
            id: batBox
            visible: Battery.present
            width: parent.width
            height: batCard.implicitHeight
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: "Battery details, " + Battery.detail
            Accessible.onPressAction: sys.openDetail("battery", batBox, "key")
            Keys.onPressed: e => { Island.noteKey(); if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sys.openDetail("battery", batBox, "key"); e.accepted = true; } }
            Card {
                id: batCard
                width: parent.width
                Item {
                    width: parent.width
                    height: Theme.sp(26)
                    Label { anchors.verticalCenter: parent.verticalCenter; text: "Battery"; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
                    Label {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: Battery.pct + "%"
                        size: Theme.tTitle2; weight: Theme.wSemibold; rounded: true; tabular: true
                        color: Battery.critical ? Theme.red : Theme.textPrimary
                    }
                }
                LevelBar {
                    width: parent.width
                    height: Theme.s2
                    value: Math.max(0, Battery.pct) / 100
                    trackColor: Theme.platterDim
                    marker: Battery.limit.enabled ? 0.8 : -1
                    Accessible.ignored: true
                }
                Label { width: parent.width; elide: Text.ElideRight; text: Battery.status; size: Theme.tFootnote; color: Theme.textTertiary }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; Accessible.ignored: true; onClicked: sys.openDetail("battery", batBox) }
            HoverHandler { id: batHover }
            DetailChevron { shown: batHover.hovered || batBox.activeFocus }
            Tip { text: PP.teaser("battery"); shown: batHover.hovered; below: true }
            FocusRing { cornerRadius: Theme.r3 }
        }

        // ── Storage: glowing pixel-dot scanner across every watched disk ──
        Card {
            id: storageCard
            visible: sys.disks.length > 0
            onYChanged: readings.toDisks()
            spacing: Theme.s2 + 2
            Item {
                width: parent.width
                height: Math.max(diskPills.implicitHeight, cleanupLink.implicitHeight)
                Flow {
                    id: diskPills
                    anchors { left: parent.left; right: cleanupLink.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    spacing: Theme.s1
                    Repeater {
                        model: sys.disks
                        Rectangle {
                            id: dpill
                            required property var modelData
                            required property int index
                            readonly property bool on: sys.activeDisk && sys.activeDisk.mount === modelData.mount
                            readonly property bool crit: DiskHealth.level(modelData) === "crit"
                            readonly property bool near: DiskHealth.level(modelData) === "warn"
                            width: pillRow.implicitWidth + Theme.s3
                            height: Math.max(24, pillRow.implicitHeight + Theme.s1 + 2)
                            radius: height / 2
                            color: on ? Theme.wash(2) : dpillArea.containsMouse ? Theme.wash(1) : "transparent"
                            border.width: on ? 1 : 0
                            border.color: on ? (crit ? Qt.alpha(Theme.red, 0.5) : near ? Qt.alpha(Theme.orange, 0.5) : Theme.edge(2)) : "transparent"
                            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                            Row {
                                id: pillRow
                                anchors.centerIn: parent
                                spacing: 5
                                Rectangle {
                                    visible: dpill.near || dpill.crit
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 6; height: 6; radius: 3
                                    color: dpill.crit ? Theme.red : Theme.orange
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: dpill.modelData.name
                                    width: Math.min(implicitWidth, Math.max(0, diskPills.width - diskPercent.width - Theme.s3 - 16))
                                    elide: Text.ElideMiddle
                                    size: Theme.tFootnote; weight: dpill.on ? Theme.wSemibold : Theme.wMedium
                                    color: dpill.on ? Theme.textPrimary : Theme.textSecondary
                                }
                                Label {
                                    id: diskPercent
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: dpill.modelData.pct + "%"
                                    size: Theme.tFootnote; tabular: true
                                    color: dpill.crit ? Qt.tint(Theme.redText, Qt.alpha(Theme.textPrimary, 0.45)) : dpill.near ? Theme.orange : Theme.textTertiary
                                }
                            }
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: dpill.modelData.name + " disk, " + dpill.modelData.pct + "% used"
                            Accessible.onPressAction: { sys.diskIdx = dpill.index; sysStorage.triggerScan(); }
                            Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sys.diskIdx = dpill.index; sysStorage.triggerScan(); e.accepted = true; } }
                            MouseArea {
                                id: dpillArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                Accessible.ignored: true
                                onClicked: { sys.diskIdx = dpill.index; sysStorage.triggerScan(); }
                            }
                            FocusRing {}
                        }
                    }
                }
                Label {
                    id: cleanupLink
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: "Cleanup ›"
                    size: Theme.tFootnote; weight: Theme.wMedium
                    color: cleanupArea.containsMouse ? Theme.textPrimary : Theme.accent
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: "Open Cleanup, Caches"
                    Accessible.onPressAction: sys.openCaches("key")
                    Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sys.openCaches("key"); e.accepted = true; } }
                    MouseArea {
                        id: cleanupArea
                        anchors { fill: parent; leftMargin: -Theme.s1; rightMargin: -Theme.s1; topMargin: -Theme.s2; bottomMargin: -Theme.s2 }
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sys.openCaches("pointer")
                    }
                    FocusRing { cornerRadius: Theme.r1 }
                }
            }
            StorageScanner {
                id: sysStorage
                readonly property var d: sys.activeDisk
                readonly property string level: d ? DiskHealth.level(d) : ""
                readonly property bool isCrit: level === "crit"
                readonly property bool isNear: level === "warn"
                width: parent.width
                big: d ? SystemStats.bytes(d.used) : ""
                caption: d ? ["of " + SystemStats.bytes(d.total), SystemStats.bytes(d.free) + " free", level !== "" ? DiskHealth.growth(d) : ""].filter(w => w !== "").join(" · ") : ""
                statusBadge: d ? DiskHealth.brief(d) : ""
                statusTone: isCrit ? Theme.red : isNear ? Theme.orange : Theme.textSecondary
                total: d ? Sizes.inGB(d.total) : 1
                limitPct: d && d.limit !== null ? d.limit : -1
                scanning: sys.storageScanning && !!d
                unit: " GB"
                parts: {
                    if (!d) return [];
                    const usedGB = Sizes.inGB(d.used);
                    const totalGB = Sizes.inGB(d.total);
                    const kept = DiskHealth.reserved(d);
                    const tail = kept > 0 ? [{ label: "Reserved", value: Sizes.inGB(kept), color: Theme.gray, detail: "kept back for the system; files can't use it" }] : [];
                    const homeMount = sys.storageReport && sys.storageReport.disk && sys.storageReport.disk.mount ? sys.storageReport.disk.mount : "/";
                    const onMount = sys.storageReport ? CacheTools.itemsForMount(sys.storageReport.items, d.mount, homeMount) : [];
                    if (onMount.length > 0) {
                        const pal = [Theme.cyan, Theme.blue, Theme.indigo, Theme.mint, Theme.green];
                        const items = onMount.slice(0, 4);
                        const mapped = items.map((x, idx) => ({
                            label: x.label,
                            value: Sizes.inGB(x.bytes),
                            color: x.clearable ? pal[idx % pal.length] : Theme.orange,
                            detail: x.clearable ? "clearable in Cleanup" : "review before clearing"
                        }));
                        const accounted = mapped.reduce((n, p) => n + p.value, 0);
                        const rest = Math.max(0, usedGB - accounted);
                        const restLabel = d.mount === "/" ? "System & files" : d.name + " files";
                        return mapped.concat([{ label: restLabel, value: rest, color: isCrit ? Theme.red : Theme.accent, detail: SystemStats.bytes(d.free) + " free" }], tail);
                    }
                    if (d.limit !== null && d.pct > d.limit) {
                        const capGB = totalGB * (d.limit / 100);
                        const overGB = Math.max(0.1, usedGB - capGB);
                        return [
                            { label: d.name + " files", value: capGB, color: Theme.blue, detail: "up to " + d.limit + "% limit" },
                            { label: "Over limit", value: overGB, color: isCrit ? Theme.red : Theme.orange, detail: DiskHealth.growth(d) || "free up space in Cleanup" }
                        ].concat(tail);
                    }
                    return [
                        { label: d.name + " used", value: usedGB, color: isNear ? Theme.orange : Theme.accent, detail: d.pct + "% · " + SystemStats.bytes(d.free) + " free" }
                    ].concat(tail);
                }
            }
        }
        }   // readCol
        }   // readings
        ScrollFade { flickable: readings; reach: Theme.sp(24) }
        ScrollHint { flickable: readings; anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: -10 } }
        }
        }

        // ── Game mode, and the rest of the switches where they live ──────
        Grid {
            id: tiles
            visible: sys.resting
            width: parent.width
            columnSpacing: 8; rowSpacing: 8
            columns: 2
            readonly property real cellW: (width - columnSpacing) / 2
            Tile { id: game; width: tiles.cellW; glyph: "\u{f0eb5}"; label: "Game mode"; on: sys.gameMode; onClicked: sys.toggleGame() }
            Tile {
                id: ctl
                width: tiles.cellW; glyph: "\u{f0493}"; label: "Controls"; on: false
                Accessible.role: Accessible.Button
                Accessible.checkable: false
                onClicked: Notifs.openControls("", ctl.activeFocus ? "key" : "pointer", Island.screen)
            }
        }
        Item {
            id: upd
            width: parent.width; height: Theme.sp(34)
            visible: sys.resting && SystemStats.updates > 0
            readonly property real radius: Theme.r2
            function go() { Island.open("updates", Island.screen, updArea.containsMouse ? "pointer" : "key", "island"); }
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: SystemStats.updates + (SystemStats.updates === 1 ? " update" : " updates") + " available: review and update"
            Accessible.onPressAction: upd.go()
            Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { upd.go(); e.accepted = true; } }
            FocusRing {}
            Rectangle {
                anchors.fill: parent; radius: Theme.r2
                color: updArea.containsMouse ? Theme.tint(Theme.accent, 0.22) : Theme.tint(Theme.accent, 0.12)
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
            Row {
                anchors { left: parent.left; leftMargin: Theme.s3 + Theme.s1 / 2; verticalCenter: parent.verticalCenter }
                spacing: Theme.s2
                Icon { anchors.verticalCenter: parent.verticalCenter; nerd: "\u{f06b0}"; size: Theme.sp(Theme.tCallout); color: Theme.accent }
                Label { anchors.verticalCenter: parent.verticalCenter; text: SystemStats.updates + (SystemStats.updates === 1 ? " update" : " updates") + " available"; size: Theme.tBody; weight: Theme.wMedium }
            }
            Label { anchors { right: parent.right; rightMargin: Theme.s3 + Theme.s1 / 2; verticalCenter: parent.verticalCenter }
                text: "Review and update ›"; size: Theme.tFootnote; color: Theme.textSecondary }
            MouseArea { id: updArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: upd.go() }
        }
    }
    // Card, Meter, Tile: components/ui. LinkedBar, FocusRing: components.
}
