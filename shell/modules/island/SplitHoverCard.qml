import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "islandCarousel.mjs" as IslandCarousel
import "../../services/switcher.mjs" as SwitchLogic

Item {
    id: hoverCard
    required property var split
    readonly property bool hovered: cardHover.hovered
    focus: split.pinnedHoverKind !== ""
    onFocusChanged: if (focus) { forceActiveFocus(); if (hot < 0 && rows.length) hot = 0; }
    Accessible.role: Accessible.List
    Accessible.name: hoverCard.headTitle
    HoverHandler { id: cardHover }
    property int hot: -1
    readonly property bool floats: true
    readonly property string kind: split.heldHoverKind
    onKindChanged: hot = split.railKeys && rows.length ? 0 : -1
    readonly property bool isAgents: kind === "agents"
    readonly property bool isMin: kind === "min"
    readonly property bool isSys: kind === "sys"
    readonly property bool isUpdates: kind === "updates"
    readonly property bool isMusic: kind === "music"
    readonly property bool isCaffeine: kind === "caffeine"
    readonly property bool isCalc: kind === "calc"
    readonly property bool isShelf: kind === "shelf"
    readonly property bool isCustom: kind === "custom"
    readonly property bool isHiddenL: kind === "hidden-left"
    readonly property bool isHiddenR: kind === "hidden-right"
    readonly property bool isHidden: isHiddenL || isHiddenR
    readonly property bool isStack: kind === "stack" && !!split.heldStack
    readonly property bool isLimits: kind === "limits"
    readonly property Item anchorPill: isHiddenL ? split.leftBudItem
        : isHiddenR ? split.rightBudItem
        : isStack ? split.pillOf(split.heldStack.front)
        : isAgents ? split.agentsPill
        : isMin ? split.minPill
        : isSys ? split.sysPill
        : isUpdates ? split.updatesPill
        : isMusic ? split.musicPill
        : isCaffeine ? split.caffeinePill
        : isCalc ? split.calcPill
        : isShelf ? split.shelfPill
        : isCustom ? split.customPill
        : split.limitsPill
    readonly property var fanData: isAgents ? IslandCarousel.agentFanRows(Agents.sessions, Agents.now, 40) : ({ rows: [], more: 0 })
    readonly property string headTitle: isAgents ? "Agents"
        : isLimits ? "Usage & quotas"
        : isSys ? "System alerts"
        : isUpdates ? (Updates.running ? "Updating" : "Updates")
        : isMusic ? "Now Playing"
        : isCaffeine ? Caffeine.label
        : isCalc ? "Calculator"
        : isShelf ? "Drop shelf"
        : isMin ? "Minimized windows"
        : isHidden ? "Hidden capsules"
        : isCustom ? "Status"
        : ""
    readonly property string headIcon: isAgents ? "robot"
        : isLimits ? "gauge"
        : isSys ? "warning-circle"
        : isUpdates ? "arrow-circle-up"
        : isMusic ? "music-notes"
        : isCaffeine ? Caffeine.icon
        : isCalc ? "calculator"
        : isShelf ? "tray"
        : isMin ? "app-window"
        : isHidden ? "eye-slash"
        : isCustom ? "sparkle"
        : ""
    readonly property string headChipText: {
        if (isAgents) {
            const a = split.agentsSummary;
            return a.needs > 0 ? a.needs + " waiting" : a.error > 0 ? a.error + " failed" : a.working > 0 ? a.working + " active" : a.done > 0 ? a.done + " done" : "";
        }
        if (isLimits) {
            const out = split.shownLimitList.filter(p => p.tone === "out").length;
            return out > 0 ? (out === 1 ? "Exhausted" : out + " exhausted") : split.shownLimitList.length + " near limit";
        }
        if (isSys) {
            const crits = Alerts.active.filter(a => a.level === "crit").length;
            return crits > 0 ? (crits === 1 ? "Critical" : crits + " critical") : Alerts.active.length + (Alerts.active.length === 1 ? " warning" : " warnings");
        }
        if (isCaffeine) return Caffeine.endsText || "On";
        if (isCalc && Island.calcPin) return String(Island.calcPin.value || "");
        if (isShelf) return String(Island.shelfFiles.length);
        if (isMin) return String(split.minimized.length);
        if (isHidden) return String(isHiddenL ? split.hiddenLeft : split.hiddenRight);
        return "";
    }
    readonly property color headChipTone: isAgents ? split.agentsDotColor
        : isLimits ? split.limitTint
        : isSys ? (Alerts.active.some(a => a.level === "crit") ? Theme.redText : Theme.orange)
        : isCaffeine ? Theme.yellow
        : isMusic && Media.playing ? Theme.accent
        : Theme.textSecondary
    function alertIcon(a) {
        const id = String((a && a.id) || "");
        if (id.indexOf("disk") >= 0) return "hard-drives";
        if (id === "temp") return "thermometer";
        if (id === "battery") return "battery-warning";
        if (id === "health:backup") return "clock-counter-clockwise";
        if (id === "mem" || id === "swap" || id === "health:swap" || id.indexOf("hog:") === 0) return "cpu";
        return "warning-circle";
    }
    function alertBar(a) {
        if (!a) return undefined;
        const txt = String(a.title || "") + " " + String(a.detail || "");
        const pct = txt.match(/(\d+)\s*%/);
        if (pct) return Math.max(0, Math.min(1, Number(pct[1]) / 100));
        const deg = txt.match(/(\d+)\s*°/);
        if (deg) return Math.max(0, Math.min(1, Number(deg[1]) / 105));
        return undefined;
    }
    function alertState(a) {
        if (!a) return "";
        const t = String(a.title || "");
        const m = t.match(/(\d+\s*[%°])/);
        if (m) return m[1].replace(/\s+/g, "");
        const d = t.match(/in\s+(a\s+day|\d+\s+days?)/i);
        if (d) return d[1] === "a day" ? "~1d left" : "~" + d[1].replace(/\s+days?/i, "d") + " left";
        return a.level === "crit" ? "Critical" : "Warning";
    }
    readonly property var rows: {
        if (isHidden) {
            return split.hiddenItemsFor(isHiddenL ? -1 : 1).map(h => ({
                source: h.source || "", glyph: "", icon: h.icon || "eye",
                title: h.title,
                detail: h.state,
                state: "Show",
                loud: false,
                tone: Theme.accent,
                restoreKey: h.key
            }));
        }
        if (isSys) {
            const sorted = Alerts.active.slice().sort((a, b) => (b.level === "crit" ? 1 : 0) - (a.level === "crit" ? 1 : 0));
            return sorted.slice(0, 6).map(a => {
                const barVal = alertBar(a);
                const crit = a.level === "crit" || (barVal !== undefined && barVal >= 0.9);
                return {
                    source: "", glyph: "", icon: alertIcon(a),
                    title: String(a.title || "System alert"),
                    detail: String(a.detail || ""),
                    state: alertState(a),
                    loud: true,
                    tone: crit ? Theme.redText : Theme.orange,
                    bar: barVal,
                    barTone: crit ? Theme.red : Theme.orange,
                    panelTarget: a.panel || "system",
                    alertObj: a
                };
            });
        }
        if (isUpdates) {
            const out = [];
            if (Updates.running) {
                out.push({
                    source: "", glyph: "", icon: "arrow-circle-up",
                    title: Updates.phaseLabel || "Installing updates",
                    state: Math.round(Updates.progress * 100) + "%",
                    loud: true, tone: Theme.accent,
                    bar: Math.max(0.04, Math.min(1, Updates.progress)),
                    barTone: Theme.accent,
                    panelTarget: "updates"
                });
            } else {
                if (Updates.repoLive.length) out.push({ source: "", glyph: "", icon: "package", title: "Arch packages", state: String(Updates.repoLive.length), loud: false, tone: Theme.accent, panelTarget: "updates" });
                if (Updates.aurLive.length) out.push({ source: "", glyph: "", icon: "cube", title: "AUR packages", detail: Updates.waitingReview ? Updates.waitingReview + " waiting review" : "", state: String(Updates.aurLive.length), loud: Updates.waitingReview > 0, tone: Updates.waitingReview > 0 ? Theme.orange : Theme.textSecondary, panelTarget: "updates" });
                if (Updates.flatpak.length) out.push({ source: "", glyph: "", icon: "squares-four", title: "Flatpak apps", state: String(Updates.flatpak.length), loud: false, tone: Theme.textSecondary, panelTarget: "updates" });
                if (Updates.restartPending) out.push({ source: "", glyph: "", icon: "arrow-clockwise", title: Updates.restartReview ? "Review update" : "Restart when ready", detail: Updates.restartSummary || "", state: Updates.restartReview ? "Check" : "Ready", loud: false, tone: Theme.orange, panelTarget: "updates" });
                if (Sweep.fresh) out.push({ source: "", glyph: "", icon: "broom", title: "Reclaimable build files", detail: Sweep.tip || "", state: Sweep.compact, loud: false, tone: Theme.textSecondary, panelTarget: "sweep" });
            }
            return out.slice(0, 6);
        }
        if (isMusic && split.player) {
            return [{
                source: split.sourceFor("music"), glyph: "", icon: "music-notes",
                title: Media.title(split.player) || split.player.identity || "Now Playing",
                detail: split.player.trackArtist || split.player.identity || "",
                state: Media.playing ? "" : "Paused",
                loud: false,
                tone: Theme.textSecondary,
                panelTarget: "media"
            }];
        }
        if (isCaffeine) {
            return [{
                source: "", glyph: "", icon: Caffeine.icon,
                title: Caffeine.holdsUnlocked ? "Screen on · Automatic lock paused" : "Keeping screen awake",
                detail: Caffeine.endsText || "Active",
                state: "On",
                loud: true,
                tone: Theme.yellow,
                openControls: true
            }];
        }
        if (isCalc && Island.calcPin) {
            return [{
                source: "", glyph: "", icon: "copy",
                title: String(Island.calcPin.value || ""),
                detail: String(Island.calcPin.expr || ""),
                state: "Copy",
                loud: true,
                tone: Theme.accent,
                copyCalc: true
            }];
        }
        if (isShelf) {
            const home = Quickshell.env("HOME") || "";
            return Island.shelfFiles.slice(0, 6).map(p => {
                const clean = String(p || "").replace(/\/+$/, "");
                const cut = clean.lastIndexOf("/");
                const name = cut >= 0 ? clean.slice(cut + 1) : clean;
                const dir = cut > 0 ? clean.slice(0, cut) : "/";
                const shortDir = home && (dir === home || dir.indexOf(home + "/") === 0) ? "~" + dir.slice(home.length) : dir;
                return {
                    source: "", glyph: "", icon: String(p || "").endsWith("/") ? "folder" : "file",
                    title: name || p,
                    detail: shortDir,
                    state: "Open",
                    loud: false,
                    tone: Theme.textSecondary,
                    shelfFile: p
                };
            });
        }
        if (isCustom) {
            return UserCapsules.items.slice(0, 6).map(u => ({
                source: "", glyph: u.glyph || "", icon: "sparkle",
                title: u.text || u.name || "Status",
                detail: u.detail || "",
                state: u.badge || "",
                loud: u.tone === "red" || u.tone === "orange",
                tone: ({ green: Theme.green, orange: Theme.orange, red: Theme.redText })[u.tone] || Theme.textSecondary,
                customName: u.name
            }));
        }
        if (isStack) {
            const out = [];
            for (const k of split.heldStack.members) {
                out.push({
                    source: split.sourceFor(k), glyph: "", icon: split.iconFor(k),
                    title: split.titleFor(k),
                    state: split.stateFor(k),
                    loud: split.urgentKeys.indexOf(k) >= 0,
                    tone: split.pillOf(k).toned ? split.pillOf(k).tone : Theme.textSecondary,
                    front: k === split.heldStack.front,
                    stackKey: k
                });
                if (k === "min") {
                    for (const t of split.orderedMinimized.slice(0, 3)) {
                        const cls = t.lastIpcObject ? (t.lastIpcObject.class || "") : "";
                        out.push({
                            nested: true,
                            source: cls ? NotifAdapters.iconForApp(cls) : "",
                            glyph: "", icon: "app-window",
                            title: t.title || split.appTitleFor(t),
                            detail: split.appTitleFor(t),
                            state: "Restore",
                            loud: false,
                            tone: Theme.textTertiary,
                            minTarget: t
                        });
                    }
                } else if (k === "agents") {
                    const af = IslandCarousel.agentFanRows(Agents.sessions, Agents.now, 3);
                    for (const r of af.rows) {
                        out.push({
                            nested: true,
                            source: AgentArt.mark(r.agent), glyph: "", icon: "robot",
                            title: r.task ? r.who + " · " + r.task : r.who,
                            state: r.stateLabel,
                            loud: r.state === "needs" || r.state === "error",
                            tone: r.state === "needs" ? Theme.orange : r.state === "error" ? Theme.redText : r.state === "working" ? Theme.cyan : Theme.green,
                            ask: r.state === "needs" ? split.askOf(r.raw) : null,
                            raw: r.raw
                        });
                    }
                } else if (k === "limits") {
                    for (const p of split.shownLimitList.slice(0, 3)) {
                        out.push({
                            nested: true,
                            source: p.brand || "", glyph: "", icon: "timer",
                            title: [String(p.name || "Usage"), p.windowLabel || ""].filter(x => x).join(" · "),
                            state: p.tone === "near" ? (p.usedPct ? p.usedPct + "% used" : "Almost out") : p.resetsAt > Limits.now ? "Back in " + p.label : "Out",
                            loud: p.tone !== "near",
                            tone: p.tone === "out" ? Theme.redText : Theme.orange,
                            limit: p
                        });
                    }
                }
            }
            return out;
        }
        if (isMin) {
            return split.orderedMinimized.slice(0, 6).map(t => {
                const cls = t.lastIpcObject ? (t.lastIpcObject.class || "") : "";
                const meta = split.minMetaFor(t);
                const appName = split.appTitleFor(t);
                return {
                    source: cls ? NotifAdapters.iconForApp(cls) : "",
                    glyph: "", icon: "app-window",
                    title: t.title || appName,
                    detail: meta && SwitchLogic.validWorkspace(meta.from_ws) ? appName + " · ws " + SwitchLogic.workspaceLabel(meta.from_ws) : appName,
                    state: "Restore",
                    loud: false,
                    tone: Theme.textSecondary,
                    minTarget: t
                };
            });
        }
        if (isAgents) {
            return fanData.rows.map(r => ({
                source: AgentArt.mark(r.agent), icon: "robot",
                title: r.task ? r.who + " · " + r.task : r.who,
                state: r.stateLabel, loud: r.state === "needs" || r.state === "error",
                tone: r.state === "needs" ? Theme.orange : r.state === "error" ? Theme.redText : r.state === "working" ? Theme.cyan : Theme.green,
                ask: r.state === "needs" ? split.askOf(r.raw) : null,
                raw: r.raw
            }));
        }
        const toneOf = t => t === "out" ? Theme.redText : t === "near" ? Theme.orange : Theme.textSecondary;
        return Limits.usageGlance.rows.map(r => ({
            source: r.brand || "", glyph: "", icon: "timer",
            title: r.name + " · " + r.line.label,
            state: (r.line.tone === "out" ? "Out" : (100 - r.line.leftPct) + "% used") + (r.line.reset ? " · " + r.line.reset : ""),
            loud: r.tone !== "", tone: toneOf(r.tone),
            limit: { id: r.id }
        }));
    }
    readonly property int more: isStack ? 0 : isMin ? Math.max(0, split.minimized.length - 6) : isShelf ? Math.max(0, Island.shelfFiles.length - 6) : isAgents ? fanData.more : isSys ? Math.max(0, Alerts.active.length - 6) : (isUpdates || isMusic || isCaffeine || isCalc || isCustom || isHidden) ? 0 : Limits.usageGlance.more
    readonly property string footerLabel: isSys ? "Open System"
        : isUpdates ? (Sweep.fresh && !Updates.fresh && !Updates.running ? "Open Cleanup" : "Open Updates")
        : isCaffeine ? "Turn off"
        : isCalc ? "Open in Launcher"
        : isShelf ? "Open shelf"
        : isHidden && (isHiddenL ? split.hiddenLeft : split.hiddenRight) > 1 ? "Show all (" + (isHiddenL ? split.hiddenLeft : split.hiddenRight) + ")"
        : isMin && split.minimized.length > 1 ? "Restore all (" + split.minimized.length + ")"
        : more > 0 ? ("+" + more + " more · Open " + (isAgents ? "Agents" : "Usage"))
        : isLimits ? "Open Usage"
        : ""
    readonly property string footerAltLabel: isCaffeine ? "Display"
        : isCalc ? "Unpin"
        : isShelf ? "Clear"
        : isMin ? "Pick"
        : ""
    function runFooter() {
        split.closeHoverCard();
        if (isSys) Island.open("system", split.bar.screenName, "pointer");
        else if (isUpdates) Island.open(Sweep.fresh && !Updates.fresh && !Updates.running ? "sweep" : "updates", split.bar.screenName, "pointer");
        else if (isCaffeine) Caffeine.stop();
        else if (isCalc) { Island.prefill = "= " + (Island.calcPin ? Island.calcPin.expr : ""); Island.open("launcher", split.bar.screenName, "pointer"); }
        else if (isShelf) Island.shelfShow(split.bar.screenName);
        else if (isHidden) split.restoreSide(isHiddenL ? -1 : 1);
        else if (isMin) split.bringBackAll();
        else if (isAgents) Island.open("agents", split.bar.screenName, "pointer");
        else Island.open("usage", split.bar.screenName, "pointer");
    }
    function runFooterAlt() {
        split.closeHoverCard();
        if (isCaffeine) Notifs.openControls("", "pointer", split.bar.screenName);
        else if (isCalc) Island.calcPin = null;
        else if (isShelf) Island.shelfClear();
        else if (isMin) Switcher.beginMinimized();
    }
    function choose(row) {
        split.closeHoverCard();
        if (row.restoreKey) split.restoreOne(row.restoreKey);
        else if (row.restoreAll) split.bringBackAll();
        else if (row.minTarget) split.bringBack(row.minTarget);
        else if (row.copyCalc) split.copyCalc();
        else if (row.shelfFile) Apps.open(row.shelfFile);
        else if (row.openControls) Notifs.openControls("", "pointer", split.bar.screenName);
        else if (row.alertObj) Alerts.runBannerAction(row.alertObj, split.bar.screenName, "pointer");
        else if (row.panelTarget) Island.open(row.panelTarget, split.bar.screenName, "pointer");
        else if (row.customName) UserCapsules.activate(row.customName);
        else if (row.stackKey) split.pillOf(row.stackKey).activate();
        else if (row.limit) {
            if (row.limit.id) Limits.usageTab = row.limit.id;
            Island.open("usage", split.bar.screenName, "pointer");
        } else if (row.ask || !Agents.go(row.raw)) split.agentsPill.openPanel("pointer");
    }
    readonly property real maxCardW: Math.min(Theme.sp(380), Math.max(Theme.sp(220), split.width - 2 * Theme.s2))
    width: Math.min(maxCardW, Math.max(Theme.sp(260), Math.min(Theme.sp(340), maxCardW)))
    height: Math.ceil(agentsCol.implicitHeight) + 2 * Theme.s3
    x: Math.round(Math.max(Theme.s2, Math.min(split.width - width - Theme.s2, anchorPill.x + anchorPill.width / 2 - width / 2)))
    y: Math.round(anchorPill.y + anchorPill.height + Theme.s1)
    property real k: 0
    Behavior on k { NumberAnimation { duration: Theme.quickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Component.onCompleted: k = 1
    opacity: k
    transform: Scale {
        origin.x: hoverCard.width / 2
        origin.y: 0
        xScale: Theme.reduceMotion ? 1 : 0.96 + 0.04 * hoverCard.k
        yScale: xScale
    }
    MenuSurface { anchors.fill: parent; radius: Theme.r3 }
    FluidHighlight {
        radius: Theme.r1
        inset: -Theme.s1
        target: hoverCard.hot >= 0 && hoverCard.hot < fanRep.count ? fanRep.itemAt(hoverCard.hot) : null
    }
    Column {
        id: agentsCol
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s3; rightMargin: Theme.s3 }
        spacing: Theme.s1
        Item {
            visible: hoverCard.headTitle !== ""
            width: parent.width
            height: visible ? Math.max(Theme.sp(22), headChip.visible ? headChip.height : headRow.implicitHeight) + Theme.s1 : 0
            Row {
                id: headRow
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: Theme.s1 + 2
                Icon {
                    visible: hoverCard.headIcon !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    name: hoverCard.headIcon
                    size: Theme.sp(Theme.tSub)
                    color: hoverCard.headChipTone
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: hoverCard.headTitle
                    size: Theme.tSub; weight: Theme.wSemibold
                    color: Theme.textPrimary
                }
            }
            Chip {
                id: headChip
                visible: hoverCard.headChipText !== ""
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: hoverCard.headChipText
                tone: hoverCard.headChipTone
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 1; color: Theme.edge(0)
            }
        }
        Item {
            id: rowsBox
            width: parent.width
            readonly property Item cut: fanRep.count > 7 ? fanRep.itemAt(5) : null
            height: cut ? Math.ceil(cut.y + cut.height) : rowsCol.implicitHeight
            Flickable {
                id: rowsFlick
                anchors.fill: parent
                contentHeight: rowsCol.implicitHeight
                interactive: contentHeight > height + 1
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                Column {
                    id: rowsCol
                    width: rowsFlick.width
                    spacing: Theme.s1
                Repeater {
                    id: fanRep
                    model: hoverCard.rows
                    Item {
                        id: fanRow
                        required property var modelData
                        required property int index
                        width: rowsCol.width
                        readonly property bool hasDetail: !!(fanRow.modelData.detail && fanRow.modelData.detail !== "")
                        readonly property real headH: Math.max(Theme.s5, Math.ceil(Math.max(rowLeft.implicitHeight, rowRight.implicitHeight)) + Theme.s1)
                        readonly property bool barred: fanRow.modelData.bar !== undefined
                        readonly property real detailY: headH
                        readonly property real detailH: hasDetail ? detailLbl.implicitHeight + 2 : 0
                        readonly property real barY: detailY + detailH + (barred ? 2 : 0)
                        height: headH + detailH + (barred ? Theme.s2 + 2 : 0) + (askLine.visible ? askLine.implicitHeight + Theme.s1 : 0)
                        Label {
                            id: detailLbl
                            visible: fanRow.hasDetail
                            x: (fanRow.modelData.nested ? Theme.s4 : 0) + Theme.sp(14) + Theme.s1 + 2
                            y: fanRow.detailY
                            width: Math.max(Theme.sp(40), fanRow.width - x)
                            text: fanRow.modelData.detail || ""
                            size: Theme.tCaption
                            color: Theme.textTertiary
                            elide: Text.ElideRight
                        }
                        LevelBar {
                            visible: fanRow.barred
                            x: (fanRow.modelData.nested ? Theme.s4 : 0) + Theme.sp(14) + Theme.s1 + 2
                            y: fanRow.barY
                            width: Math.max(Theme.sp(40), parent.width - x)
                            height: 4
                            glide: false
                            value: fanRow.modelData.bar || 0
                            fillColor: fanRow.modelData.barTone || fanRow.modelData.tone
                            trackColor: Theme.wash(2)
                        }
                        AskLine {
                            id: askLine
                            visible: !!fanRow.modelData.ask
                            y: fanRow.headH
                            x: (fanRow.modelData.nested ? Theme.s4 : 0) + Theme.sp(14) + Theme.s1 + 2
                            width: fanRow.width - x
                            icon: fanRow.modelData.ask ? fanRow.modelData.ask.icon : ""
                            text: fanRow.modelData.ask ? fanRow.modelData.ask.target : ""
                        }
                        MouseArea {
                            anchors { fill: parent; leftMargin: -Theme.s1; rightMargin: -Theme.s1 }
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: if (containsMouse) hoverCard.hot = fanRow.index; else if (hoverCard.hot === fanRow.index) hoverCard.hot = -1
                            onClicked: hoverCard.choose(fanRow.modelData)
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: fanRow.modelData.title + (fanRow.modelData.state ? ", " + fanRow.modelData.state : "") + (fanRow.modelData.ask ? ", " + fanRow.modelData.ask.verb + " " + fanRow.modelData.ask.target : "")
                        Accessible.onPressAction: hoverCard.choose(fanRow.modelData)
                        Row {
                            id: rowRight
                            anchors.right: parent.right
                            y: (fanRow.headH - height) / 2
                            spacing: Theme.s1
                            Rectangle {
                                visible: !!fanRow.modelData.state && !fanRow.modelData.minTarget
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.sp(6); height: width; radius: width / 2
                                color: fanRow.modelData.tone
                            }
                            Label {
                                visible: !!fanRow.modelData.state && !fanRow.modelData.minTarget
                                anchors.verticalCenter: parent.verticalCenter
                                text: fanRow.modelData.state || ""
                                size: Theme.tFootnote
                                weight: fanRow.modelData.loud ? Theme.wSemibold : Theme.wMedium
                                color: fanRow.modelData.loud ? fanRow.modelData.tone : Theme.textSecondary
                                tabular: true
                            }
                            Item {
                                visible: !!fanRow.modelData.minTarget
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.s5; height: Theme.s5
                                Icon {
                                    anchors.centerIn: parent
                                    name: "x"; size: Theme.sp(Theme.tCaption)
                                    color: minCloseArea.containsMouse ? Theme.redText : Theme.textTertiary
                                }
                                MouseArea {
                                    id: minCloseArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: mouse => { mouse.accepted = true; split.closeMinimized(fanRow.modelData.minTarget); }
                                }
                                Accessible.role: Accessible.Button
                                Accessible.name: "Close " + fanRow.modelData.title
                                Accessible.onPressAction: split.closeMinimized(fanRow.modelData.minTarget)
                            }
                        }
                        Rectangle {
                            visible: !!fanRow.modelData.nested
                            x: Theme.s1 + 2; y: 0
                            width: 1; height: parent.height
                            color: Theme.edge(0)
                        }
                        Row {
                            id: rowLeft
                            anchors { left: parent.left; leftMargin: fanRow.modelData.nested ? Theme.s4 : 0; right: rowRight.left; rightMargin: Theme.s2 }
                            y: (fanRow.headH - height) / 2
                            spacing: Theme.s1 + 2
                            Item {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.sp(14); height: width
                                Image {
                                    id: rowBrand
                                    anchors.fill: parent
                                    sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(width * 2))
                                    source: Theme.mark(fanRow.modelData.source)
                                    visible: status === Image.Ready
                                    asynchronous: true; smooth: true; mipmap: true
                                }
                                Icon {
                                    visible: !rowBrand.visible && !fanRow.modelData.glyph
                                    anchors.centerIn: parent
                                    name: fanRow.modelData.icon || "robot"
                                    size: Theme.sp(12)
                                    color: fanRow.modelData.loud ? fanRow.modelData.tone : Theme.textSecondary
                                }
                                Text {
                                    visible: !rowBrand.visible && !!fanRow.modelData.glyph
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: fanRow.modelData.glyph || ""
                                    font.family: Theme.fontGlyph; font.pixelSize: Theme.sp(12)
                                    color: fanRow.modelData.loud ? fanRow.modelData.tone : Theme.textSecondary
                                }
                            }
                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(Theme.sp(40), rowLeft.width - Theme.sp(14) - Theme.s1 - 2)
                                text: fanRow.modelData.title
                                size: Theme.tSub
                                weight: fanRow.modelData.loud ? Theme.wSemibold : Theme.wMedium
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
                }
            }
            ScrollFade { flickable: rowsFlick }
            ScrollHint { flickable: rowsFlick; inside: true }
        }
        Item {
            visible: hoverCard.footerLabel !== "" || hoverCard.footerAltLabel !== "" || (hoverCard.isMusic && !!split.player)
            width: parent.width
            height: visible ? Theme.sp(30) : 0
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 1; color: Theme.edge(0)
            }
            Row {
                anchors { left: parent.left; bottom: parent.bottom }
                spacing: Theme.s2
                Button {
                    visible: hoverCard.footerLabel !== ""
                    kind: "quiet"
                    height: Theme.sp(26)
                    size: Theme.tFootnote
                    text: hoverCard.footerLabel
                    onClicked: hoverCard.runFooter()
                }
                Button {
                    visible: hoverCard.footerAltLabel !== ""
                    kind: "quiet"
                    height: Theme.sp(26)
                    size: Theme.tFootnote
                    text: hoverCard.footerAltLabel
                    onClicked: hoverCard.runFooterAlt()
                }
            }
            Row {
                visible: hoverCard.isMusic && !!split.player
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                spacing: Theme.s2
                Repeater {
                    model: split.player ? [
                        { icon: "skip-back", label: "Previous track", ok: split.player.canGoPrevious, run: () => split.player.previous() },
                        { icon: Media.playing ? "pause" : "play", label: Media.playing ? "Pause" : "Play", ok: split.player.canTogglePlaying, big: true, run: () => split.player.togglePlaying() },
                        { icon: "skip-forward", label: "Next track", ok: split.player.canGoNext, run: () => split.player.next() }
                    ] : []
                    Button {
                        required property var modelData
                        kind: "quiet"
                        height: Theme.sp(26)
                        width: height
                        size: modelData.big ? Theme.tTitle3 : Theme.tCallout
                        icon: modelData.icon
                        iconStyle: "fill"
                        tone: Theme.textPrimary
                        label: modelData.label
                        enabled: modelData.ok
                        onClicked: modelData.run()
                    }
                }
            }
            KeyCap {
                visible: hoverCard.isMin
                anchors { right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: 2 }
                text: KeyBinds.chordFor("SUPER+ALT+O")
            }
        }
        KeyHints {
            visible: split.railKeys
            topPadding: Theme.s1
            hints: [["← →", "Capsules"], ["↑↓", "Choose"], ["↵", "Open"], ["M", "Menu"], ["Esc", "Done"]]
        }
    }
}
