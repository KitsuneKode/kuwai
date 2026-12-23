// Agent usage limits, grown out of the island (rest on the stacked logos, or
// `kuwai usage`). One card per agent, by urgency (then Claude): its logo,
// its name and one status ("Out · back in 2h 24m", "82%", "OK"); inside,
// each window as a thin bar that fills on open, with its percent and reset.
// A window shared by two accounts (Antigravity's "Claude & GPT") shows once.
// The header says the one thing that matters: how many are out, and when the
// first comes back.
//   ← → (or [ ]): the next / previous tab (Spend, Tokens: the period); Tab walks the buttons. Ctrl+Tab: Limits, Spend, Tokens. Esc closes.
import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.services
// Quickshell reloads on QML changes, not on the JS modules they import: after
// changing usage.mjs, save a QML file too.
import "../../services/usage.mjs" as Usage
import "../../services/spendreport.mjs" as SR
import qs.components.ui as Ui

FocusScope {
    id: usage
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("usage")
    property bool inStrip: false
    readonly property var expiring: Limits.lapsing[0] || null
    readonly property string headerMeta: phase !== "content" ? "" : outCount
        ? outCount + " out" + (partCount ? " · " + partCount + " partly" : "") + (backIn(firstBack) ? " · first back in " + backIn(firstBack) : "")
        : expiring ? Limits.providerShort(expiring.provider) + ": " + Math.round(expiring.forecast.left) + (Usage.isBonus(expiring.window.id) ? "% left, expires in " : "% left, resets in ") + Usage.span(expiring.forecast.inMs)
        : partCount ? partCount + " partly out · the rest have room"
        : earlyCount ? earlyCount + " on pace to run out early · the rest have room" : "All agents have room"
    readonly property color headerMetaTone: outCount ? Theme.redText : expiring ? Theme.textSecondary
        : !partCount && earlyCount ? Theme.orange : Theme.textTertiary
    focus: true
    implicitWidth: Theme.panelS
    implicitHeight: col.implicitHeight + (usage.inStrip ? Theme.s2 + Theme.s5 : Theme.s4 + Theme.s5)
    readonly property real ceiling: Math.min(Theme.panelMaxH, Theme.screenSize(Screen, "height", 1080) - Theme.s5) - Theme.s4 - Theme.s5 - Theme.sp(34)
    readonly property bool hasTabs: tabs.length > 2
    readonly property string phase: !limitsView ? "" : Limits.loaded && groups.length > 0 ? "content" : Limits.down ? "error" : Limits.loaded ? "empty" : "loading"
    readonly property bool hasFoot: phase === "content"
    readonly property real listMax: Math.max(Theme.sp(64), ceiling - Theme.s4 - Theme.s5 - (head.visible ? head.height + col.spacing : 0) - viewSeg.height - col.spacing
        - (hasTabs ? tabsRow.height + col.spacing : 0) - (hasFoot ? foot.height + col.spacing : 0))

    // Countdowns tick (once a minute) while this is open.
    Binding { target: Limits; property: "panelShown"; value: usage.visible }
    // What each provider spent, from this machine's logs (services/Spend): read
    // only while this shows.
    Binding { target: Spend; property: "wanted"; value: usage.visible }
    Binding { target: Providers; property: "usageShown"; value: usage.visible }
    readonly property var healthRows: Providers.trouble.map(p => ({ p: p, why: Providers.why(p) }))
    readonly property int healthCap: Theme.textScale >= 1.5 ? 1 : 2
    readonly property string uncheckedLine: Providers.unchecked.length ? "Not checked yet: " + Providers.unchecked.map(p => Providers.name(p.id)).join(", ") : ""
    readonly property string offLine: Providers.off.length ? "Off in T3 Code: " + Providers.off.map(p => Providers.name(p.id)).join(", ") : ""
    readonly property string unreadLine: Providers.availability === "unavailable" ? "Provider status unavailable"
        : Providers.unreadable ? "Status of " + Providers.unreadable + (Providers.unreadable === 1 ? " provider" : " providers") + " unavailable" : ""
    readonly property bool hasHealth: healthRows.length > 0 || offLine !== "" || unreadLine !== "" || uncheckedLine !== ""

    function pid(p) { return p.driver || p.label; }
    function isClaude(p) { return /claude/i.test(String(p.driver || p.label || "")); }

    property string tab: "all"
    property string view: "limits"
    property alias spendData: spendView.doc
    readonly property bool limitsView: view === "limits"
    onViewChanged: viewSpring.replay(0.4)
    Spring { id: viewSpring; tier: Theme.springModerate; target: 1; epsilon: 0.005; Component.onCompleted: settle() }
    Component.onCompleted: {
        if (Limits.usageTab === "spend" || Limits.usageTab === "tokens") view = Limits.usageTab;
        else if (Limits.usageTab) tab = Limits.usageTab;
        Limits.usageTab = "";
    }
    readonly property var tabs: [{ id: "all", label: "All", brand: "" }].concat(
        usage.groups.map(g => ({ id: g.id, label: g.name, brand: g.brand, rank: g.rank })))
    onTabsChanged: if (!tabs.some(t => t.id === tab)) tab = "all"

    Keys.onPressed: e => {
        Island.noteKey();
        if ((e.modifiers & Qt.ControlModifier) && (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab)) {
            const v = ["limits", "spend", "tokens"], i = v.indexOf(view);
            view = v[(i + (e.key === Qt.Key_Backtab ? 2 : 1)) % 3];
            e.accepted = true;
            return;
        }
        if (!limitsView && (e.key === Qt.Key_Left || e.key === Qt.Key_Right)) {
            spendView.step(e.key === Qt.Key_Left ? -1 : 1);
            e.accepted = true;
            return;
        }
        const back = e.key === Qt.Key_Left || e.key === Qt.Key_BracketLeft;
        if (back || e.key === Qt.Key_Right || e.key === Qt.Key_BracketRight) {
            const i = tabs.findIndex(t => t.id === tab);
            tab = tabs[(i + (back ? tabs.length - 1 : 1)) % tabs.length].id;
            e.accepted = true;
        }
    }

    // ── The model: one group per provider ────────────────────────────────
    // rank: 2 out, 1 near the line, 0 fine. One section per account.
    readonly property var groups: {
        const by = {};
        for (const x of Limits.windows) {
            const id = pid(x.provider);
            const g = by[id] || (by[id] = { id: id, p: x.provider, name: Limits.providerShort(x.provider),
                                            brand: Limits.brandFor(x.provider), tint: Limits.tintFor(x.provider), claude: isClaude(x.provider),
                                            accounts: {}, rows: {}, rank: 0, back: Infinity, top: 0, early: false });
            // Per account (its key), each account's windows once: keyed by
            // the account's name, T3's two "Cursor" accounts were one
            // section with every row twice.
            const acct = Limits.accountKey(x.provider, x.account);
            g.accounts[acct] = true;
            const k = acct + "|" + (x.window.id || Limits.windowLabel(x.window));
            if (g.rows[k]) continue;
            g.rows[k] = { key: x.key, label: Limits.windowLabel(x.window), acct: acct, window: x.window, used: x.used, level: x.level,
                          note: x.account.direct ? x.account.note || "" : "", direct: !!x.account.direct,
                          name: Limits.accountLabel(x.provider, x.account), plan: x.account.plan || "", checkedAt: x.account.checkedAt || 0 };
            const early = x.level !== "exhausted" && !!Usage.runsOut(x.window, Limits.now);
            if (early) g.early = true;
            const rank = x.level === "exhausted" ? 2 : x.level === "approaching" || early ? 1 : 0;
            g.rank = Math.max(g.rank, rank);
            g.top = Math.max(g.top, x.used);
            if (rank === 2 && x.window.resetsAt) g.back = Math.min(g.back, x.window.resetsAt);
        }
        // Within a card: one section per account (the first account first),
        // and inside it a fixed order, shortest window first (Session, then
        // Weekly). Sorting every row by urgency across accounts read as one
        // shuffled table (Weekly·A, Session·B, Weekly·B, Session·A).
        // Limits first (Session, Weekly, Overall), then each pool together
        // (Gemini 5-hour, Gemini weekly, then Claude & GPT), shortest first.
        const order = (a, b) => Limits.poolOf(a.window).localeCompare(Limits.poolOf(b.window))
            || ((a.window.durationMins || 1e9) - (b.window.durationMins || 1e9)) || a.label.localeCompare(b.label);
        return Object.values(by).map(g => {
            const rows = Object.values(g.rows);
            const accts = {};
            for (const row of rows) (accts[row.acct] = accts[row.acct] || []).push(row);
            const first = Limits.firstUse[g.id];
            const active = first && (Limits.accountsBy[g.id] || []).find(a => a.key === first.active);
            const sections = Object.keys(accts).map(key => {
                const list = g.id === "kiro" ? accts[key] : accts[key].sort(order);
                const account = list[0];
                const action = Usage.isBonus(account.window.id) ? "Expires" : "Resets";
                return { name: account.name, note: account.note, direct: account.direct, rows: list,
                         state: Limits.stateOf(list), plan: account.plan, checkedAt: account.checkedAt,
                         reserve: list.every(r => Usage.unstarted(r.window, Limits.now)),
                         tip: !first || key !== first.key ? "" : active
                            ? action + " in " + Usage.span(first.inMs) + ", " + Usage.span(first.aheadMs) + " before " + active.label
                            : action + " first, in " + Usage.span(first.inMs) };
            }).sort((a, b) => a.name.length - b.name.length || a.name.localeCompare(b.name));
            const fold = sections.length > 1 && sections.some(s => !s.reserve);
            const reserve = fold ? sections.filter(s => s.reserve).map(s => s.name) : [];
            const lapse = Limits.lapsing.find(x => x.pid === g.id);
            // The agent's state: out only when every account is out (a limit
            // spent, or every pool); one empty pool or one spent account of
            // several is "partly". (One empty pool used to mark it all Out.)
            const outs = sections.filter(x => x.state.out);
            const out = outs.length === sections.length;
            const partial = !out && (outs.length > 0 || sections.some(x => x.state.partial));
            const back = Math.min(...rows.filter(x => x.level === "exhausted" && x.window.resetsAt).map(x => x.window.resetsAt), Infinity);
            const why = outs.length && sections.length > 1 ? outs.length + " of " + sections.length + " accounts out"
                : (sections.find(x => x.state.partial) || { state: { pool: "" } }).state.pool + " out";
            return Object.assign(g, { accounts: Object.keys(g.accounts).length, rows: rows, lapse: lapse, reserve: reserve,
                                      sections: fold ? sections.filter(s => !s.reserve) : sections,
                                      rank: out ? 2 : partial ? 1.5 : g.rank >= 1 ? 1 : 0, back: back, why: why });
        }).sort((a, b) => (b.rank - a.rank) || (b.top - a.top) || (b.claude - a.claude) || a.name.localeCompare(b.name));
    }
    readonly property var shown: tab === "all" ? groups : groups.filter(g => g.id === tab)
    readonly property int outCount: groups.filter(g => g.rank === 2).length
    readonly property int partCount: groups.filter(g => g.rank === 1.5).length
    readonly property int earlyCount: groups.filter(g => g.rank === 1 && g.early).length
    readonly property real firstBack: Math.min(...groups.filter(g => g.rank === 2).map(g => g.back), Infinity)

    // "Tue 21:00" a day or more away, else "21:00".
    function at(t) { return !t ? "" : t - Limits.now >= 86400000 ? Dates.weekdayTime(t) : Dates.time(t); }
    function backIn(at) { return at === Infinity || !at ? "" : at <= Limits.now ? "now" : Limits.duration(at - Limits.now); }
    function tone(level) { return level === "exhausted" ? Theme.red : level === "approaching" ? Theme.orange : Theme.green; }

    Column {
        id: col
        x: Theme.s4; y: usage.inStrip ? Theme.s2 : Theme.s4
        width: usage.width - 2 * Theme.s4
        spacing: Theme.s3

        // ── Title: what matters, in one line ─────────────────────────────
        // Where the summary doesn't fit beside the title (a large Text size), it
        // goes under it.
        Item {
            id: head
            visible: !usage.inStrip
            width: parent.width
            readonly property bool stack: summary.visible && headTitle.implicitWidth + Theme.s3 + summary.implicitWidth > width
            height: stack ? headTitle.implicitHeight + 2 + summary.implicitHeight : Math.max(Theme.sp(26), headTitle.implicitHeight)
            Label {
                id: headTitle
                y: head.stack ? 0 : (head.height - implicitHeight) / 2
                text: "Usage"
                size: Theme.tTitle3; weight: Theme.wSemibold   // the panels' one title style
            }
            Label {
                id: summary
                x: head.stack ? 0 : head.width - implicitWidth
                y: head.stack ? headTitle.implicitHeight + 2 : (head.height - implicitHeight) / 2
                width: head.stack ? head.width : implicitWidth
                wrapMode: head.stack ? Text.Wrap : Text.NoWrap
                visible: usage.phase === "content"
                text: usage.headerMeta
                size: Theme.tFootnote; weight: Theme.wSemibold
                color: usage.headerMetaTone
                tabular: true
            }
        }

        // Tabs as the agents' logos; the chosen one opens to say its name
        // (six names didn't fit, and logos are what you scan for). A red dot: out.
        Segmented {
            id: viewSeg
            width: parent.width
            options: [{ id: "limits", label: "Limits" }, { id: "spend", label: "Spend" }, { id: "tokens", label: "Tokens" }]
            current: usage.view
            onPicked: id => usage.view = id
        }

        SpendView {
            id: spendView
            visible: !usage.limitsView
            width: parent.width
            metric: usage.view === "tokens" ? "tokens" : "cost"
            maxH: Math.max(Theme.sp(120), usage.ceiling - Theme.s4 - Theme.s5 - (head.visible ? head.height + col.spacing : 0) - viewSeg.height - 2 * col.spacing - Theme.sp(36) - Theme.s3)
            opacity: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, viewSpring.value))
            transform: Translate { y: Theme.reduceMotion ? 0 : (1 - Math.max(0, Math.min(1, viewSpring.value))) * Theme.s1 }
        }

        Flow {
            id: tabsRow
            visible: usage.limitsView && usage.hasTabs
            width: parent.width
            spacing: Theme.s1
            Repeater {
                model: usage.tabs
                delegate: Rectangle {
                    id: tb
                    required property var modelData
                    readonly property bool on: usage.tab === modelData.id
                    readonly property bool isAll: modelData.brand === ""
                    height: Theme.sp(30)
                    width: isAll ? tbRow.implicitWidth + Theme.s4 : Theme.sp(36)
                    radius: Theme.r2
                    color: on ? Theme.tint(Theme.accent, 0.22) : tbArea.containsMouse ? Theme.wash(1) : "transparent"
                    border.width: 1
                    border.color: on ? Qt.alpha(Theme.accent, 0.42) : tbArea.containsMouse ? Theme.edge(1) : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                    Row {
                        id: tbRow
                        anchors.centerIn: parent
                        spacing: Theme.s1 + 2
                        Image {
                            visible: !tb.isAll
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.sp(15); height: width
                            source: Theme.mark(tb.modelData.brand)
                            sourceSize: Qt.size(30, 30)
                            asynchronous: true
                            opacity: tb.on || tbArea.containsMouse ? 1 : 0.78
                        }
                        Label {
                            visible: tb.isAll
                            anchors.verticalCenter: parent.verticalCenter
                            text: tb.modelData.label
                            size: Theme.tSub; weight: Theme.wSemibold
                            color: tb.on ? Theme.textPrimary : Theme.textSecondary
                        }
                    }
                    Rectangle {
                        visible: tb.modelData.rank >= 1.5
                        anchors { right: parent.right; top: parent.top; rightMargin: Theme.s1; topMargin: Theme.s1 }
                        width: Theme.sp(6); height: width; radius: width / 2
                        color: tb.modelData.rank === 2 ? Theme.red : Theme.orange
                    }
                    MouseArea {
                        id: tbArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: usage.tab = tb.modelData.id
                    }
                    Tip {
                        shown: !tb.isAll && tbArea.containsMouse
                        below: true
                        text: tb.modelData.label + (tb.modelData.rank === 2 ? " · Out" : tb.modelData.rank >= 1.5 ? " · Partly out" : "")
                    }
                    FocusRing { cornerRadius: parent.radius }
                    activeFocusOnTab: visible
                    Keys.onReturnPressed: usage.tab = tb.modelData.id
                    Keys.onEnterPressed: usage.tab = tb.modelData.id
                    Keys.onSpacePressed: usage.tab = tb.modelData.id
                    Accessible.role: Accessible.PageTab
                    Accessible.name: tb.modelData.label
                    Accessible.description: tb.modelData.rank === 2 ? "Out" : tb.modelData.rank >= 1.5 ? "Near its limit" : ""
                    Accessible.selected: tb.on
                    Accessible.onPressAction: usage.tab = tb.modelData.id
                }
            }
        }

        Ui.Notice {
            id: downBox
            visible: usage.phase === "error"
            glyph: "\u{f0026}"
            title: "Usage can't be read right now"
            action: "Retry"
            onActed: Limits.retry()
        }

        Column {
            visible: usage.phase === "loading"
            width: parent.width
            spacing: Theme.s2
            Repeater {
                model: 2
                Skeleton { width: col.width; height: Theme.sp(108); radius: Theme.r3 }
            }
        }

        Ui.EmptyState {
            visible: usage.phase === "empty"
            topPadding: Theme.s3; bottomPadding: Theme.s3
            glyph: "\u{f0128}"
            title: "No usage yet"
            body: "T3 Code and kittymux report it as your agents work."
        }

        Item {
          id: listWrap
          visible: usage.phase === "content"
          width: parent.width
          height: flick.height
          opacity: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, viewSpring.value))
          transform: Translate { y: Theme.reduceMotion ? 0 : (1 - Math.max(0, Math.min(1, viewSpring.value))) * Theme.s1 }
        Flickable {
            id: flick
            width: parent.width
            height: Math.min(cards.implicitHeight + bottomMargin, usage.listMax)
            bottomMargin: Theme.s2
            contentHeight: cards.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight + bottomMargin > height

            Column {
                id: cards
                width: flick.width
                spacing: Theme.s2
                Repeater {
                    model: ScriptModel { values: usage.shown; objectProp: "id" }
                    delegate: Ui.Card {
                        id: card
                        required property var modelData
                        required property int index
                        readonly property var g: modelData
                        readonly property var sp: Spend.of(g.id)
                        readonly property bool hasSpend: !!sp && ((sp.today && sp.today.tokens > 0) || (sp.week && sp.week.tokens > 0))
                        property real labelW: 0
                        width: cards.width
                        lift: true
                        padding: Theme.s4
                        spacing: Theme.s3
                        ambient: g.rank === 2 ? Theme.tint(Theme.red, Theme.tintAsk) : "transparent"
                        edgeTone: g.rank === 2 ? Qt.alpha(Theme.red, Theme.edgeAsk) : Theme.cardEdge

                        Item {
                            id: cardHead
                            width: parent.width
                            readonly property bool chip: card.g.rank >= 1 || !!card.g.lapse
                            readonly property real badgeW: chip ? statusChip.implicitWidth : okLbl.implicitWidth
                            readonly property bool stack: logo.width + Theme.s2 + pname.implicitWidth + Theme.s1 + pcount.implicitWidth + Theme.s3 + badgeW > width
                            readonly property real line: Math.max(Theme.sp(28), pname.implicitHeight)
                            height: stack ? line + Theme.s1 + (chip ? statusChip.implicitHeight : okLbl.implicitHeight) : line
                            Rectangle {
                                id: logo
                                width: Theme.sp(28); height: width; radius: Theme.r2
                                y: (cardHead.line - height) / 2
                                color: Theme.wash(1)
                                border.width: 1; border.color: Theme.edge(1)
                                Image {
                                    anchors.centerIn: parent
                                    width: Theme.sp(16); height: width
                                    source: Theme.mark(card.g.brand)
                                    sourceSize: Qt.size(32, 32)
                                    asynchronous: true
                                    visible: source != ""
                                }
                                Label {
                                    anchors.centerIn: parent
                                    visible: card.g.brand === ""
                                    text: card.g.name.charAt(0)
                                    size: Theme.tFootnote; weight: Theme.wBold
                                }
                            }
                            Label {
                                id: pname
                                anchors { left: logo.right; leftMargin: Theme.s2 }
                                y: (cardHead.line - implicitHeight) / 2
                                text: card.g.name
                                size: Theme.tHeadline; weight: Theme.wSemibold
                            }
                            Label {
                                id: pcount
                                anchors { left: pname.right; leftMargin: Theme.s1 + 2; baseline: pname.baseline }
                                visible: text !== ""
                                width: Math.min(implicitWidth, Math.max(0, cardHead.width - x - (cardHead.stack ? 0 : cardHead.badgeW + Theme.s2)))
                                elide: Text.ElideRight
                                text: card.g.accounts > 1 ? card.g.accounts + " accounts" : (card.g.sections[0] && card.g.sections[0].plan) || ""
                                size: Theme.tFootnote; color: Theme.textTertiary
                            }
                            Ui.Chip {
                                id: statusChip
                                visible: cardHead.chip
                                maxWidth: cardHead.width
                                x: cardHead.stack ? Math.min(pname.x, cardHead.width - width) : cardHead.width - width
                                y: cardHead.stack ? cardHead.line + Theme.s1 : (cardHead.line - height) / 2
                                icon: card.g.rank === 2 ? "hourglass-medium" : ""
                                tone: card.g.rank === 2 ? Theme.redText : card.g.rank < 1 ? Theme.textSecondary : Theme.orange
                                text: card.g.rank === 2 ? "Out" + (usage.backIn(card.g.back) ? " · back in " + usage.backIn(card.g.back) : "")
                                    : card.g.rank === 1.5 ? card.g.why
                                    : card.g.rank === 1 && card.g.early ? "Runs out early"
                                    : card.g.rank < 1 && card.g.lapse ? Math.round(card.g.lapse.forecast.left) + (Usage.isBonus(card.g.lapse.window.id) ? "% left · expires " : "% left · resets ") + usage.at(card.g.lapse.window.resetsAt)
                                    : Math.round(card.g.top * 100) + "% used"
                            }
                            Label {
                                id: okLbl
                                visible: !cardHead.chip
                                x: cardHead.stack ? pname.x : cardHead.width - width
                                y: cardHead.stack ? cardHead.line + Theme.s1 : (cardHead.line - height) / 2
                                text: "OK"
                                size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                            }
                        }

                        Repeater {
                          model: card.g.sections
                          delegate: Column {
                            id: sec
                            required property var modelData
                            required property int index
                            width: parent.width
                            spacing: Theme.s2
                            Rectangle {
                                visible: sec.index > 0
                                width: parent.width; height: 1
                                color: Theme.edge(0)
                            }
                            Item {
                                id: secHead
                                readonly property var fresh: Usage.freshness(sec.modelData.checkedAt, Limits.now, "")
                                readonly property bool behind: fresh.known && fresh.stale
                                    && Math.abs((sec.modelData.checkedAt || 0) - Limits.checkedAt) > 5 * 60000
                                readonly property string who: (card.g.accounts > 1 ? sec.modelData.name : "")
                                    + (card.g.accounts > 1 && sec.modelData.plan ? " · " + sec.modelData.plan : "")
                                readonly property bool chosen: !!sec.modelData.tip && !fresh.old && (sec.modelData.direct || !foot.fresh.old)
                                visible: who !== "" || behind || chosen
                                width: parent.width
                                height: visible ? Math.max(Theme.sp(14), whoLbl.implicitHeight) : 0
                                Label {
                                    id: whoLbl
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    width: Math.min(implicitWidth, Math.max(0, extras.x - Theme.s2))
                                    elide: Text.ElideRight
                                    HoverHandler { id: whoHover }
                                    Tip { shown: whoHover.hovered && whoLbl.truncated; text: secHead.who }
                                    text: secHead.who
                                    size: Theme.tFootnote; weight: Theme.wSemibold
                                    color: Theme.textTertiary
                                }
                                Row {
                                    id: extras
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: Theme.s2
                                    Label {
                                        visible: secHead.behind
                                        text: "as of " + secHead.fresh.age
                                        size: Theme.tCaption
                                        color: Theme.textTertiary
                                        tabular: true
                                    }
                                    Label {
                                        visible: secHead.chosen
                                        text: "Use first"
                                        size: Theme.tCaption; weight: Theme.wSemibold
                                        color: Theme.accent
                                        Accessible.description: sec.modelData.tip
                                        HoverHandler { id: firstHover }
                                        Tip { shown: firstHover.hovered; text: sec.modelData.tip }
                                    }
                                }
                            }
                          Repeater {
                            model: sec.modelData.rows
                            delegate: Column {
                                id: w
                                required property var modelData
                                required property int index
                                readonly property var r: modelData
                                width: sec.width
                                spacing: Theme.s1 - 1
                                opacity: secHead.behind ? 0.72 : 1
                                readonly property int leftPct: Limits.remaining(w.r.window)
                                readonly property int usedPct: Math.max(0, Math.min(100, 100 - leftPct))
                                readonly property int paceAt: Limits.paceLeft(w.r.window)
                                readonly property int paceUsed: paceAt >= 0 ? Math.max(0, Math.min(100, 100 - paceAt)) : -1
                                readonly property bool bonus: Usage.isBonus(w.r.window.id)
                                readonly property bool out: w.r.level === "exhausted"
                                readonly property bool near: w.r.level === "approaching"
                                readonly property var forecast: w.out ? null : Usage.runsOut(w.r.window, Limits.now)
                                readonly property bool reserve: Usage.unstarted(w.r.window, Limits.now)
                                readonly property string inS: !reserve && w.r.window.resetsAt ? Limits.resetsIn(w.r.window) : ""
                                Accessible.role: Accessible.ListItem
                                Accessible.name: w.r.label + ": " + (w.out ? "out" : w.usedPct + " percent used, " + w.leftPct + " percent left")
                                    + (w.reserve ? ", starts when you first use it" : w.inS && w.inS !== "now" ? (w.bonus ? ", expires in " : ", resets in ") + w.inS : "") + (note.visible ? ". " + note.text : "")
                                Item {
                                    id: line
                                    width: parent.width
                                    readonly property bool stack: Theme.textScale >= 1.5
                                    readonly property bool splitHead: stack && name.implicitWidth + Theme.sp(66) + back.width + Theme.s2 * 2 > width
                                    readonly property real first: splitHead ? name.implicitHeight : Math.max(Theme.sp(18), name.implicitHeight, pcRow.implicitHeight)
                                    readonly property real metaY: splitHead ? first + Theme.s1 : 0
                                    readonly property real metaH: splitHead ? Math.max(pcRow.implicitHeight, back.implicitHeight) : first
                                    height: stack ? metaY + metaH + Theme.s2 + bucket.height : first
                                    Label {
                                        id: name
                                        anchors.left: parent.left
                                        y: line.splitHead ? 0 : (line.first - implicitHeight) / 2
                                        width: line.splitHead ? parent.width : line.stack ? Math.max(0, pcBox.x - Theme.s2) : Math.min(Math.max(implicitWidth, card.labelW), Math.round(parent.width * 0.4))
                                        onImplicitWidthChanged: card.labelW = Math.max(card.labelW, implicitWidth)
                                        Component.onCompleted: card.labelW = Math.max(card.labelW, implicitWidth)
                                        elide: Text.ElideRight
                                        text: w.r.label
                                        size: Theme.tSub; color: Theme.textSecondary
                                    }
                                    Label {
                                        id: back
                                        anchors.right: parent.right
                                        y: line.metaY + (line.metaH - implicitHeight) / 2
                                        width: Theme.sp(60)
                                        horizontalAlignment: Text.AlignRight
                                        text: w.reserve ? "—" : w.inS === "now" ? "resetting" : w.inS
                                        size: Theme.tCaption
                                        color: w.out ? Theme.redText : Theme.textTertiary
                                        tabular: true
                                    }
                                    Item {
                                        id: pcBox
                                        x: line.splitHead ? 0 : back.x - Theme.s2 - width
                                        y: line.metaY + (line.metaH - height) / 2
                                        width: line.splitHead ? pcRow.implicitWidth : Theme.sp(66)
                                        height: pcRow.implicitHeight
                                        Row {
                                            id: pcRow
                                            anchors.right: line.splitHead ? undefined : parent.right
                                            anchors.left: line.splitHead ? parent.left : undefined
                                            spacing: 2
                                            Label {
                                                id: pcNum
                                                anchors.baseline: pcUnit.baseline
                                                text: w.out ? "Out" : String(w.usedPct)
                                                size: Theme.tSub; weight: Theme.wSemibold; rounded: true
                                                color: w.out ? Theme.redText : w.near || w.forecast ? Theme.orange : Theme.textPrimary
                                                tabular: true
                                            }
                                            Label {
                                                id: pcUnit
                                                visible: !w.out
                                                text: "% used"
                                                size: Theme.tCaption
                                                color: Theme.textTertiary
                                            }
                                        }
                                    }
                                    Ui.LevelBar {
                                        id: bucket
                                        x: line.stack ? 0 : name.width + Theme.s2
                                        y: line.stack ? line.metaY + line.metaH + Theme.s2 : (line.first - height) / 2
                                        width: line.stack ? line.width : Math.max(0, pcBox.x - Theme.s2 - x)
                                        height: 6
                                        property real k: 0
                                        Component.onCompleted: k = 1
                                        Behavior on k {
                                            enabled: !Theme.reduceMotion
                                            NumberAnimation { duration: Theme.artMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                                        }
                                        glide: false
                                        value: (w.out ? 1 : Math.max(0, Math.min(1, w.usedPct / 100))) * k
                                        marker: w.paceUsed >= 0 && !w.out ? w.paceUsed / 100 : -1
                                        trackColor: Theme.wash(2)
                                        fillColor: w.out ? Theme.red : w.near || w.forecast ? Theme.orange : Theme.textSecondary
                                    }
                                    HoverHandler { id: lineHover }
                                    Tip {
                                        shown: lineHover.hovered
                                        below: true
                                        text: w.reserve ? "Starts when you first use it" : w.r.label
                                            + (w.r.window.resetsAt ? "\n" + (w.bonus ? "Expires " : w.out ? "Back " : "Resets ") + usage.at(w.r.window.resetsAt) : "")
                                            + "\n" + w.usedPct + "% used · " + w.leftPct + "% left"
                                            + (w.paceUsed >= 0 ? " · " + w.paceUsed + "% of window elapsed (tick)" : "")
                                    }
                                }
                                Label {
                                    id: note
                                    visible: (w.out && !w.r.window.resetsAt) || (!w.out && !!w.forecast)
                                    width: parent.width
                                    wrapMode: Text.Wrap
                                    text: w.out ? "Spent"
                                        : w.forecast ? "On pace to run out ~" + Usage.span(w.forecast.earlyMs) + (w.bonus ? " before expiry" : " before reset") : ""
                                    size: Theme.tCaption
                                    color: w.out ? Theme.redText : Theme.orange
                                    tabular: true
                                }
                            }
                          }
                          Label {
                              visible: text !== ""
                              width: parent.width
                              wrapMode: Text.Wrap
                              text: sec.modelData.note
                              size: Theme.tFootnote
                              color: Theme.textSecondary
                              tabular: true
                          }
                          }
                        }

                        Label {
                            id: folded
                            visible: card.g.reserve.length > 0
                            width: parent.width
                            text: "Not started: " + card.g.reserve.join(", ")
                            size: Theme.tFootnote; color: Theme.textTertiary
                            elide: Text.ElideRight
                            HoverHandler { id: foldedHover }
                            Tip { shown: foldedHover.hovered && folded.truncated; text: folded.text }
                        }
                        Column {
                            visible: card.hasSpend
                            width: parent.width
                            spacing: Theme.s2
                            Rectangle { width: parent.width; height: 1; color: Theme.edge(0) }
                            Item {
                                id: spendFoot
                                width: parent.width
                                height: Math.max(Theme.sp(24), spToday.implicitHeight)
                                activeFocusOnTab: true
                                Keys.onSpacePressed: usage.view = "spend"
                                Keys.onReturnPressed: usage.view = "spend"
                                Keys.onEnterPressed: usage.view = "spend"
                                FocusRing { cornerRadius: Theme.r1 }
                                Rectangle {
                                    anchors { fill: parent; leftMargin: -Theme.s2; rightMargin: -Theme.s2; topMargin: -Theme.s1; bottomMargin: -Theme.s1 }
                                    radius: Theme.r1
                                    color: spendFootHover.hovered ? Theme.rowHover : "transparent"
                                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                                }
                                Row {
                                    id: spToday
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    spacing: Theme.s1 + 2
                                    Label {
                                        anchors.baseline: spTodayVal.baseline
                                        text: "Today"
                                        size: Theme.tCaption; color: Theme.textTertiary
                                    }
                                    Label {
                                        id: spTodayVal
                                        text: !card.sp || !card.sp.today || !card.sp.today.tokens ? "—"
                                            : (card.sp.today.priced && card.sp.today.cost > 0 ? "~" + SR.money(card.sp.today.cost) + " · " : "") + Spend.tokens(card.sp.today.tokens)
                                        size: Theme.tFootnote; weight: Theme.wSemibold; tabular: true
                                        color: spendFootHover.hovered ? Theme.textPrimary : Theme.textSecondary
                                    }
                                }
                                Row {
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: Theme.s1 + 2
                                    Label {
                                        anchors.baseline: spWeekVal.baseline
                                        text: "7d"
                                        size: Theme.tCaption; color: Theme.textTertiary
                                    }
                                    Label {
                                        id: spWeekVal
                                        text: !card.sp || !card.sp.week || !card.sp.week.tokens ? "—"
                                            : card.sp.week.priced && card.sp.week.cost > 0 ? "~" + SR.money(card.sp.week.cost) : Spend.tokens(card.sp.week.tokens)
                                        size: Theme.tFootnote; weight: Theme.wSemibold; tabular: true
                                        color: spendFootHover.hovered ? Theme.textPrimary : Theme.textSecondary
                                    }
                                }
                                HoverHandler { id: spendFootHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: usage.view = "spend" }
                                Tip {
                                    shown: spendFootHover.hovered || spendFoot.activeFocus
                                    below: true
                                    text: "API list-price estimate · click for full Spend & Tokens"
                                }
                                Accessible.role: Accessible.Button
                                Accessible.name: card.g.name + " spend: today " + spTodayVal.text + ", 7 days " + spWeekVal.text + ". Open Spend view"
                                Accessible.onPressAction: usage.view = "spend"
                            }
                        }
                    }
                }
                Column {
                    id: healthLine
                    visible: usage.hasHealth
                    width: parent.width
                    height: visible ? implicitHeight : 0
                    spacing: 0
                    Repeater {
                        model: usage.healthRows.slice(0, usage.healthCap)
                        ProviderTroubleRow {
                            required property var modelData
                            width: healthLine.width
                            provider: modelData.p
                            onActed: Island.close()
                        }
                    }
                    Label {
                        id: infoLine
                        visible: text !== ""
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: [usage.healthRows.length > usage.healthCap ? (usage.healthRows.length - usage.healthCap) + " more need you in T3 Code" : "",
                               usage.uncheckedLine, usage.offLine, usage.unreadLine].filter(x => x).join(" · ")
                        size: Theme.tFootnote; color: Theme.textTertiary
                    }
                }
            }
        }
        ScrollFade { flickable: flick }
        ScrollHint { flickable: flick; inside: true }
        }
        // ── Where the numbers come from, and how old they are ────────────
        // A reading is pushed as it changes (nothing to refresh by hand), so
        // what is worth saying is its source and, when it isn't live, its age.
        Item {
            id: foot
            visible: usage.hasFoot
            width: parent.width
            height: Math.max(Theme.sp(14), footLabel.implicitHeight, retry.visible ? retry.height : 0)
            readonly property var fresh: Usage.freshness(Limits.checkedAt, Limits.now, Limits.source)
            readonly property bool live: (Limits.source === "t3" || Limits.source === "direct") && !Limits.down && !(fresh.known && fresh.stale)
            Rectangle {
                id: dot
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: 6; height: 6; radius: height / 2
                color: Limits.down ? Theme.red : foot.live ? Theme.green : Theme.textTertiary
            }
            Ui.Button {
                id: retry
                visible: Limits.down
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                kind: "quiet"; text: "Retry"
                onClicked: Limits.retry()
            }
            Label {
                id: footLabel
                anchors { left: dot.right; leftMargin: 6; right: retry.visible ? retry.left : parent.right; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: Limits.down ? "Not updating" + (foot.fresh.known ? " · " + foot.fresh.age : "")
                    : Limits.source === "t3-cached" ? "T3 Code is closed · its last reading" + (foot.fresh.known ? ", " + foot.fresh.age : "")
                    : (foot.live ? "Live from " : "From ") + (Usage.sourceName(Limits.source) || "the last reading")
                      + (foot.fresh.known ? " · checked " + foot.fresh.age : "")
                size: Theme.tCaption
                color: Limits.down ? Theme.redText : Theme.textTertiary
                tabular: true
            }
        }
    }
}
