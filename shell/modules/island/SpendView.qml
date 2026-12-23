import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/spendreport.mjs" as SR

Column {
    id: sv
    property string metric: "cost"
    property string period: "7d"
    property real maxH: 400
    property var doc: null
    property var cache: ({})
    property bool failed: false
    property bool showSourceNote: false
    readonly property bool loadingPeriod: proc.running && proc.want === sv.period && (!sv.doc || sv.doc.period !== sv.period)
    readonly property bool tokens: metric === "tokens"
    readonly property var rep: doc ? SR.report(doc.buckets || [], doc.sessions || {}, doc.period, metric, Date.now()) : null
    readonly property bool fromT3: !!doc && (doc.source === "t3" || doc.source === "t3-db")
    readonly property string coverage: doc ? SR.coverageText(doc.coverage) : ""
    function instancesOf(id) {
        const list = doc && doc.instances ? doc.instances[id] || [] : [];
        return list.length > 1 || (list.length === 1 && Providers.name(list[0]) !== SR.providerName(id)) ? list.map(i => Providers.name(i)).join(" · ") : "";
    }
    readonly property var periods: [{ id: "24h", label: "24h" }, { id: "7d", label: "7d" }, { id: "30d", label: "30d" }, { id: "90d", label: "90d" }]
    spacing: Theme.s3

    function value(x) { return SR.valueText(x, tokens); }
    function shareLabel(x) { return !tokens && !(x.cost > 0) ? "" : Math.round(x.share * 100) + "%"; }
    readonly property var rankedProviders: {
        if (!rep || !rep.providers) return [];
        if (rep.providers.length <= 4) return rep.providers;
        const head = rep.providers.slice(0, 4);
        const rest = rep.providers.slice(4);
        const other = { id: "other", tokens: 0, cost: 0, share: 0, sessions: 0 };
        for (const p of rest) {
            other.tokens += p.tokens || 0;
            other.cost += p.cost || 0;
            other.share += p.share || 0;
            other.sessions += p.sessions || 0;
        }
        return head.concat([other]);
    }
    function rankIndex(id) {
        const idx = rankedProviders.findIndex(p => p.id === id);
        return idx >= 0 ? idx : 4;
    }
    function tone(id) {
        if (id === "other") return Theme.textTertiary;
        if (Theme.brandTint[id]) return Theme.brandTint[id];
        const i = rankIndex(id);
        return i < Theme.seriesInk.length ? Theme.seriesInk[i] : Theme.textTertiary;
    }
    readonly property string sourceNote: sv.doc && sv.doc.source === "t3-db"
        ? "From T3 Code's turn records" + (sv.doc.outside > 0 ? " and local logs for agents run outside T3" : "") + ". Money is an estimate at list prices; a subscription doesn't pay these."
        : sv.fromT3 ? "From T3 Code's usage records. Money is what the APIs would charge."
        : "From the logs Claude, Codex and OpenCode keep on this machine. Money is an estimate at list prices."
          + (sv.doc && sv.doc.why === "scope" ? " T3 Code's fuller records need a token with usage access." : "")
    function step(d) {
        const i = periods.findIndex(p => p.id === period);
        period = periods[(i + d + periods.length) % periods.length].id;
    }
    function load() {
        if (cache[period]) doc = cache[period];
        if (proc.running) return;
        proc.want = period;
        proc.off = AgentPrefs.offArg;
        proc.running = true;
    }
    onPeriodChanged: load()
    Connections {
        target: AgentPrefs
        function onOffChanged() { sv.cache = ({}); if (sv.visible) sv.load(); }
    }
    onVisibleChanged: if (visible) load()
    Component.onCompleted: if (visible) load()

    Process {
        id: proc
        property string want: "7d"
        property string off: ""
        command: ["setpriv", "--pdeathsig", "KILL", "--", "sh", "-c",
                  'command -v bun >/dev/null 2>&1 && exec bun "$1" "$2" "$3"; exec node "$1" "$2" "$3"', "kuwai-spend-report", Paths.bin + "/kuwai-spend-report", want, AgentPrefs.offArg]
        stdout: StdioCollector {
            onStreamFinished: {
                if (proc.off !== AgentPrefs.offArg) { Qt.callLater(sv.load); return; }
                try {
                    const d = JSON.parse(text);
                    const c = Object.assign({}, sv.cache);
                    c[d.period] = d;
                    sv.cache = c;
                    if (d.period === sv.period) sv.doc = d;
                    sv.failed = false;
                } catch (e) { sv.failed = !sv.doc; }
                if (proc.want !== sv.period) Qt.callLater(sv.load);
            }
        }
    }

    Segmented {
        width: sv.width
        options: sv.periods
        current: sv.period
        onPicked: id => sv.period = id
    }

    Column {
        visible: !sv.doc && !sv.failed
        width: sv.width
        spacing: Theme.s2
        Skeleton { width: parent.width * 0.4; height: Theme.sp(30); radius: Theme.r1 }
        Skeleton { width: parent.width; height: Theme.sp(96); radius: Theme.r3 }
    }

    Ui.Notice {
        visible: sv.failed
        width: sv.width
        glyph: "\u{f0026}"
        title: "Usage can't be read right now"
        action: "Retry"
        onActed: sv.load()
    }
    Ui.EmptyState {
        visible: !sv.failed && !!sv.rep && sv.rep.empty
        width: sv.width
        topPadding: Theme.s3; bottomPadding: Theme.s3
        glyph: "\u{f0128}"
        title: "No usage in this period"
        body: "Pick a longer period above."
    }

    Item {
      visible: !!sv.rep && !sv.rep.empty
      width: sv.width
      height: flick.height
    Flickable {
        id: flick
        width: parent.width
        height: Math.min(body.implicitHeight + bottomMargin, sv.maxH)
        bottomMargin: Theme.s2
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight + bottomMargin > height

        Column {
            id: body
            width: flick.width
            spacing: Theme.s4
            opacity: sv.loadingPeriod ? 0.55 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }

            Ui.Card {
                id: heroCard
                width: parent.width
                lift: true
                padding: Theme.s4
                spacing: Theme.s3
                ambient: "transparent"
                readonly property bool hasChip: !!sv.rep && ((!sv.tokens && sv.rep.totals.saved > 0) || (sv.tokens && sv.rep.hitRate > 0))
                readonly property bool hasMakeup: sv.fromT3 && !!sv.rep && (sv.rep.totals.input + sv.rep.totals.cached + sv.rep.totals.cacheWrite + sv.rep.totals.output) > 0
                readonly property var makeupItems: !sv.rep ? [] : [
                    { label: "Fresh input", val: sv.rep.totals.input, ink: Theme.seriesInk[0] },
                    { label: "Cached", val: sv.rep.totals.cached, ink: Theme.seriesInk[1] },
                    { label: "Cache writes", val: sv.rep.totals.cacheWrite, ink: Theme.seriesInk[2] },
                    { label: "Output", val: sv.rep.totals.output, ink: Theme.seriesInk[3] }
                ]
                readonly property real makeupSum: !sv.rep ? 0 : Math.max(1, sv.rep.totals.input + sv.rep.totals.cached + sv.rep.totals.cacheWrite + sv.rep.totals.output)

                Item {
                    id: heroTop
                    width: parent.width
                    readonly property bool stack: heroCard.hasChip && heroVal.implicitWidth + Theme.s3 + heroChip.implicitWidth > width
                    height: stack ? heroVal.implicitHeight + Theme.s2 + heroChip.implicitHeight : Math.max(heroVal.implicitHeight, heroCard.hasChip ? heroChip.implicitHeight : 0)
                    Label {
                        id: heroVal
                        anchors.left: parent.left
                        text: !sv.rep ? "" : sv.tokens ? SR.compact(sv.rep.totals.tokens) : SR.money(sv.rep.totals.cost)
                        size: Theme.tTitle1; weight: Theme.wBold; rounded: true
                        tabular: true
                    }
                    Ui.Chip {
                        id: heroChip
                        visible: heroCard.hasChip
                        x: heroTop.stack ? 0 : heroTop.width - width
                        y: heroTop.stack ? heroVal.implicitHeight + Theme.s2 : Math.round((heroVal.implicitHeight - height) / 2)
                        icon: !sv.tokens ? "piggy-bank" : ""
                        tone: !sv.tokens ? Theme.green : Theme.accent
                        text: !sv.rep ? "" : !sv.tokens ? SR.money(sv.rep.totals.saved) + " saved by cache" : Math.round(sv.rep.hitRate * 100) + "% cache hit"
                    }
                }

                Item {
                    width: parent.width
                    height: Math.max(heroMeta.implicitHeight, infoBtn.height)
                    Label {
                        id: heroMeta
                        anchors { left: parent.left; right: infoBtn.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                        wrapMode: Text.Wrap
                        text: !sv.rep ? "" : [
                            sv.tokens ? "processed tokens" : "API list-price estimate",
                            sv.rep.sessions ? sv.rep.sessions + (sv.rep.sessions === 1 ? " session" : " sessions") : "",
                            sv.rep.totals.unpriced > 0 ? SR.compact(sv.rep.totals.unpriced) + " unpriced" : "",
                            sv.coverage
                        ].filter(x => x).join(" · ")
                        size: Theme.tFootnote; color: Theme.textTertiary
                        tabular: true
                    }
                    Ui.Button {
                        id: infoBtn
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        kind: "quiet"
                        icon: "info"
                        label: "About these numbers"
                        size: Theme.tFootnote
                        tone: sv.showSourceNote ? Theme.accentText : Theme.textTertiary
                        implicitHeight: Theme.sp(28)
                        implicitWidth: implicitHeight
                        onClicked: sv.showSourceNote = !sv.showSourceNote
                    }
                }
                Label {
                    visible: sv.showSourceNote
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: sv.sourceNote
                    size: Theme.tCaption
                    color: Theme.textTertiary
                }

                Column {
                    visible: heroCard.hasMakeup
                    width: parent.width
                    spacing: Theme.s2
                    Item {
                        width: parent.width; height: 6
                        Rectangle { anchors.fill: parent; radius: height / 2; color: Theme.wash(1) }
                        Row {
                            anchors.fill: parent; spacing: 1
                            Repeater {
                                model: heroCard.makeupItems
                                Rectangle {
                                    required property var modelData
                                    visible: modelData.val > 0
                                    width: Math.max(3, (parent.width - 3) * (modelData.val / heroCard.makeupSum))
                                    height: parent.height; radius: height / 2
                                    color: modelData.ink
                                }
                            }
                        }
                    }
                    Grid {
                        width: parent.width
                        columns: Theme.textScale >= 1.5 ? 2 : 4
                        columnSpacing: Theme.s2; rowSpacing: Theme.s2
                        Repeater {
                            model: heroCard.makeupItems
                            Column {
                                required property var modelData
                                width: Math.floor((parent.width - parent.columnSpacing * (parent.columns - 1)) / parent.columns)
                                spacing: 2
                                Row {
                                    spacing: Theme.s1
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Theme.s2; height: width; radius: Theme.s1 / 2
                                        color: modelData.ink
                                    }
                                    Label {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.label
                                        size: Theme.tCaption; color: Theme.textTertiary
                                        elide: Text.ElideRight
                                    }
                                }
                                Label {
                                    text: SR.compact(modelData.val)
                                    size: Theme.tFootnote; weight: Theme.wSemibold; tabular: true
                                    color: Theme.textSecondary
                                }
                            }
                        }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: Theme.s2
                Item {
                    width: parent.width
                    height: chartHeadLeft.implicitHeight
                    readonly property var activeSlot: chart.hot >= 0 ? chart.slots[chart.hot] : (chart.slots.length ? chart.slots[chart.slots.length - 1] : null)
                    Label {
                        id: chartHeadLeft
                        anchors.left: parent.left
                        text: sv.loadingPeriod ? "Refreshing…"
                            : !parent.activeSlot ? "" : chart.hot >= 0
                            ? (sv.period === "24h" ? parent.activeSlot.label + ":00" : parent.activeSlot.key)
                            : (sv.period === "24h" ? "Latest hour" : "Today")
                        size: Theme.tFootnote; color: Theme.textTertiary; tabular: true
                    }
                    Label {
                        anchors.right: parent.right
                        text: !parent.activeSlot ? "" : (sv.tokens ? SR.compact(parent.activeSlot.total) : SR.money(parent.activeSlot.total))
                        size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textSecondary; tabular: true
                    }
                }
                Item {
                    id: chart
                    width: parent.width
                    height: Theme.sp(102)
                    property int hot: -1
                    readonly property var slots: sv.rep ? sv.rep.chart : []
                    readonly property real slotW: slots.length ? width / slots.length : 0
                    readonly property real headroom: Math.max(Theme.sp(18), peakLbl.implicitHeight + Theme.s1)
                    activeFocusOnTab: slots.length > 0
                    onActiveFocusChanged: if (!activeFocus) hot = -1
                    Keys.onLeftPressed: e => {
                        Island.noteKey();
                        if (!slots.length) return;
                        hot = hot <= 0 ? slots.length - 1 : hot - 1;
                        e.accepted = true;
                    }
                    Keys.onRightPressed: e => {
                        Island.noteKey();
                        if (!slots.length) return;
                        hot = hot < 0 || hot >= slots.length - 1 ? 0 : hot + 1;
                        e.accepted = true;
                    }
                    Keys.onEscapePressed: e => {
                        Island.noteKey();
                        if (hot >= 0) { hot = -1; e.accepted = true; }
                    }
                    Keys.onPressed: e => {
                        if (!slots.length || (e.key !== Qt.Key_Home && e.key !== Qt.Key_End)) return;
                        Island.noteKey();
                        hot = e.key === Qt.Key_Home ? 0 : slots.length - 1;
                        e.accepted = true;
                    }
                    Rectangle {
                        visible: !!sv.rep && sv.rep.peak > 0
                        y: chart.headroom
                        width: parent.width; height: 1
                        color: Theme.edge(0)
                    }
                    Label {
                        id: peakLbl
                        visible: !!sv.rep && sv.rep.peak > 0
                        anchors { right: parent.right; top: parent.top }
                        text: !sv.rep ? "" : "Peak " + (sv.tokens ? SR.compact(sv.rep.peak) : SR.money(sv.rep.peak))
                        size: Theme.tCaption; color: Theme.textTertiary; tabular: true
                    }
                    Rectangle {
                        visible: chart.hot >= 0 && chart.slotW > 0
                        x: chart.hot * chart.slotW
                        y: chart.headroom
                        width: chart.slotW; height: parent.height - chart.headroom
                        radius: Theme.s1 / 2
                        color: chart.activeFocus ? Theme.tint(Theme.accent, 0.16) : Theme.wash(1)
                        border.width: chart.activeFocus ? 1 : 0
                        border.color: Qt.alpha(Theme.accent, 0.35)
                    }
                    Canvas {
                        id: bars
                        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: chart.headroom }
                        property var rep: sv.rep
                        function repaint() { if (visible && width > 0 && height > 0) requestPaint(); }
                        onVisibleChanged: repaint()
                        property color ink: Theme.textPrimary
                        onInkChanged: repaint()
                        onRepChanged: repaint()
                        onWidthChanged: repaint()
                        onHeightChanged: repaint()
                        onPaint: {
                            const c = getContext("2d");
                            c.reset();
                            if (!rep || rep.peak <= 0) return;
                            const n = rep.chart.length, w = width / n, gap = Math.min(Theme.s1 / 2, w * 0.25);
                            const bw = Math.max(1, w - gap);
                            const order = sv.rankedProviders.map(p => p.id);
                            const topIds = new Set(order.slice(0, 4));
                            for (let i = 0; i < n; i++) {
                                const s = rep.chart[i];
                                const segs = [];
                                for (const id of order) {
                                    let v = 0;
                                    if (id === "other") {
                                        for (const [k, val] of Object.entries(s.parts || {}))
                                            if (!topIds.has(k)) v += val || 0;
                                    } else {
                                        v = (s.parts && s.parts[id]) || 0;
                                    }
                                    if (v > 0) segs.push({ id, v });
                                }
                                let y = height;
                                for (let j = 0; j < segs.length; j++) {
                                    const seg = segs[j];
                                    const rawH = Math.max(2, seg.v / rep.peak * (height - Theme.s1));
                                    const h = j > 0 ? Math.max(1, rawH - 1) : rawH;
                                    const topY = y - h;
                                    const x = i * w + gap / 2;
                                    const ink = Theme.lively(sv.tone(seg.id));
                                    const grad = c.createLinearGradient(0, topY, 0, y);
                                    grad.addColorStop(0, Qt.alpha(ink, Theme.chartTop));
                                    grad.addColorStop(1, Qt.alpha(ink, Theme.chartBottom));
                                    c.fillStyle = grad;
                                    if (j === segs.length - 1) {
                                        const r = Math.min(2, bw / 2, h / 2);
                                        c.beginPath();
                                        c.moveTo(x, y);
                                        c.lineTo(x, topY + r);
                                        c.arcTo(x, topY, x + r, topY, r);
                                        c.lineTo(x + bw - r, topY);
                                        c.arcTo(x + bw, topY, x + bw, topY + r, r);
                                        c.lineTo(x + bw, y);
                                        c.closePath();
                                        c.fill();
                                    } else {
                                        c.fillRect(x, topY, bw, h);
                                    }
                                    y = topY - 1;
                                }
                            }
                        }
                    }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.edge(0) }
                    MouseArea {
                        id: chartArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onPositionChanged: m => chart.hot = chart.slotW > 0 ? Math.max(0, Math.min(chart.slots.length - 1, Math.floor(m.x / chart.slotW))) : -1
                        onExited: if (!chart.activeFocus) chart.hot = -1
                    }
                    FocusRing { cornerRadius: Theme.r1 }
                    Accessible.role: Accessible.Chart
                    Accessible.name: (sv.tokens ? "Tokens" : "Spend") + " by " + (sv.period === "24h" ? "hour" : "day")
                    Accessible.description: chart.hot >= 0 && chart.slots[chart.hot] ? (sv.period === "24h" ? chart.slots[chart.hot].label + ":00" : chart.slots[chart.hot].key) + ", " + (sv.tokens ? SR.compact(chart.slots[chart.hot].total) : SR.money(chart.slots[chart.hot].total)) : ""
                }
                Row {
                    width: parent.width
                    Label {
                        width: parent.width / 2
                        text: chart.slots.length ? (sv.period === "24h" ? chart.slots[0].label + ":00" : chart.slots[0].key.slice(5)) : ""
                        size: Theme.tCaption; color: Theme.textTertiary
                    }
                    Label {
                        width: parent.width / 2
                        horizontalAlignment: Text.AlignRight
                        text: sv.period === "24h" ? "now" : "today"
                        size: Theme.tCaption; color: Theme.textTertiary
                    }
                }
            }

            Column {
                width: parent.width
                spacing: Theme.s2
                Ui.SectionLabel { x: 0; text: "By provider" }
                Repeater {
                    model: sv.rankedProviders
                    delegate: Column {
                        id: prow
                        required property var modelData
                        width: parent.width
                        spacing: Theme.s1
                        Item {
                            width: parent.width
                            height: Math.max(Theme.sp(22), pname.implicitHeight)
                            AgentMark {
                                id: plogo
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.sp(20); height: width
                                tiled: false
                                agent: prow.modelData.id
                                name: prow.modelData.id === "other" ? "Other" : SR.providerName(prow.modelData.id)
                                tint: sv.tone(prow.modelData.id)
                            }
                            Row {
                                id: ptitleRow
                                x: Theme.sp(20) + Theme.s2
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(0, pval.x - x - Theme.s2)
                                spacing: Theme.s2
                                clip: true
                                Label {
                                    id: pname
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, Math.max(0, ptitleRow.width - (psess.visible ? psess.implicitWidth + ptitleRow.spacing : 0)))
                                    elide: Text.ElideRight
                                    text: prow.modelData.id === "other" ? "Other" : SR.providerName(prow.modelData.id)
                                    size: Theme.tBody; weight: Theme.wMedium
                                }
                                Label {
                                    id: psess
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: prow.modelData.sessions > 0
                                    text: prow.modelData.sessions + (prow.modelData.sessions === 1 ? " session" : " sessions")
                                    size: Theme.tFootnote; color: Theme.textTertiary
                                }
                            }
                            Label {
                                id: pshare
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                width: Theme.sp(40)
                                horizontalAlignment: Text.AlignRight
                                text: sv.shareLabel(prow.modelData)
                                size: Theme.tFootnote; color: Theme.textTertiary
                                tabular: true
                            }
                            Label {
                                id: pval
                                anchors { right: pshare.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                text: sv.value(prow.modelData)
                                size: Theme.tBody; weight: Theme.wSemibold
                                color: !sv.tokens && !(prow.modelData.cost > 0) ? Theme.textTertiary : Theme.textPrimary
                                tabular: true
                            }
                        }
                        Label {
                            visible: text !== ""
                            x: Theme.sp(20) + Theme.s2
                            width: parent.width - x
                            elide: Text.ElideRight
                            text: prow.modelData.id === "other" ? "" : sv.instancesOf(prow.modelData.id)
                            size: Theme.tFootnote; color: Theme.textTertiary
                        }
                        Ui.LevelBar {
                            width: parent.width
                            height: Theme.s1
                            glide: false
                            value: prow.modelData.share
                            fillColor: sv.tone(prow.modelData.id)
                            trackColor: Theme.wash(1)
                        }
                        Accessible.role: Accessible.StaticText
                        Accessible.name: (prow.modelData.id === "other" ? "Other" : SR.providerName(prow.modelData.id)) + ", " + sv.value(prow.modelData) + (sv.shareLabel(prow.modelData) ? ", " + Math.round(prow.modelData.share * 100) + " percent" : "")
                    }
                }
            }

            Column {
                width: parent.width
                spacing: Theme.s1
                Ui.SectionLabel { x: 0; text: "Models" }
                Repeater {
                    model: sv.rep ? sv.rep.models.slice(0, 5) : []
                    delegate: Item {
                        id: mrow
                        required property var modelData
                        required property int index
                        width: parent.width
                        height: Math.max(Theme.sp(20), mname.implicitHeight + Theme.s1)
                        AgentMark {
                            id: mlogo
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.sp(14); height: width
                            tiled: false
                            agent: mrow.modelData.provider
                            name: SR.providerName(mrow.modelData.provider)
                            tint: sv.tone(mrow.modelData.provider)
                        }
                        Label {
                            id: mname
                            x: Theme.sp(14) + Theme.s2
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, mval.x - x - Theme.s2)
                            elide: Text.ElideRight
                            text: SR.modelName(mrow.modelData.model) || SR.providerName(mrow.modelData.provider)
                            size: Theme.tSub
                        }
                        Label {
                            id: mshare
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: Theme.sp(40)
                            horizontalAlignment: Text.AlignRight
                            text: sv.shareLabel(mrow.modelData)
                            size: Theme.tCaption; color: Theme.textTertiary
                            tabular: true
                        }
                        Label {
                            id: mval
                            anchors { right: mshare.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                            text: sv.value(mrow.modelData)
                            size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary
                            tabular: true
                        }
                    }
                }
            }
        }
    }
    ScrollFade { flickable: flick }
    ScrollHint { flickable: flick; inside: true }
    }
}
