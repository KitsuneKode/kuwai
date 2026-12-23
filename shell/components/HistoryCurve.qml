import QtQuick
import qs.config
import "../services/systemstats.mjs" as Stats

Item {
    id: hc
    property var values: []
    property var secondary: []
    property real ceiling: 100
    property real floor: 0
    property int slots: Stats.HISTORY_MAX
    property real period: Stats.HISTORY_PERIOD
    property color tone: Theme.accent
    property color secondaryTone: Theme.textSecondary
    property string maxLabel: ""
    property string label: ""
    property var valueText: null
    property real plotH: Theme.sp(36)
    readonly property int count: Array.isArray(values) ? values.length : 0
    readonly property bool live: count >= 2
    readonly property real headH: maxLabel !== "" ? Theme.sp(16) : 0
    readonly property int hot: hover.hovered && live ? Stats.sampleAt(hover.point.position.x, width, count, slots) : -1
    readonly property string hotText: hot < 0 ? "" : describe(hot) + " · " + Stats.agoText(count - 1 - hot, period)

    implicitHeight: headH + plotH
    Accessible.role: Accessible.Chart
    Accessible.name: label
    Accessible.description: live ? describe(count - 1) : ""

    function describe(i) {
        if (typeof valueText === "function") return String(valueText(i));
        const v = Number(values[i]);
        return Number.isFinite(v) ? String(Math.round(v)) : "";
    }
    function xAt(i, len) {
        const step = plot.width / Math.max(1, Math.max(slots, len) - 1);
        return plot.width - (len - 1 - i) * step;
    }
    function yAt(v) {
        const span = ceiling - floor;
        const k = span > 0 ? Math.max(0, Math.min(1, (Number(v) - floor) / span)) : 0;
        const inset = Theme.chartStroke / 2;
        return plot.height - inset - k * (plot.height - Theme.chartStroke);
    }
    function points(series) {
        const s = Array.isArray(series) ? series : [];
        const out = [];
        for (let i = 0; i < s.length; i++) if (Number.isFinite(Number(s[i]))) out.push({ x: xAt(i, s.length), y: yAt(s[i]) });
        return out;
    }
    function trace(ctx, pts) {
        ctx.moveTo(pts[0].x, pts[0].y);
        for (let i = 1; i < pts.length; i++) {
            const a = pts[i - 1], b = pts[i];
            ctx.quadraticCurveTo(a.x, a.y, (a.x + b.x) / 2, (a.y + b.y) / 2);
        }
        const last = pts[pts.length - 1];
        ctx.lineTo(last.x, last.y);
    }

    function repaint() {
        if (visible && plot.width > 0 && plot.height > 0) plot.requestPaint();
    }
    onVisibleChanged: repaint()
    onValuesChanged: repaint()
    onSecondaryChanged: repaint()
    onCeilingChanged: repaint()
    onFloorChanged: repaint()
    onToneChanged: repaint()

    Label {
        visible: hc.maxLabel !== ""
        width: Math.min(implicitWidth, hc.width)
        opacity: hc.hot >= 0 ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
        height: hc.headH
        verticalAlignment: Text.AlignTop
        elide: Text.ElideRight
        text: hc.maxLabel
        size: Theme.tCaption; color: Theme.textTertiary; tabular: true
    }
    Label {
        anchors.right: parent.right
        width: Math.min(implicitWidth, hc.width)
        height: hc.headH
        verticalAlignment: Text.AlignTop
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideLeft
        visible: hc.headH > 0
        opacity: hc.hot >= 0 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
        text: hc.hotText
        size: Theme.tCaption; weight: Theme.wMedium; color: Theme.textSecondary; tabular: true
    }

    Canvas {
        id: plot
        y: hc.headH
        width: parent.width
        height: Math.max(0, parent.height - hc.headH)
        antialiasing: true
        renderStrategy: Canvas.Cooperative
        onWidthChanged: hc.repaint()
        onHeightChanged: hc.repaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const pts = hc.points(hc.values);
            if (pts.length < 2) {
                ctx.strokeStyle = Theme.edge(2);
                ctx.lineWidth = 1;
                ctx.beginPath();
                ctx.moveTo(0, height - 0.5);
                ctx.lineTo(width, height - 0.5);
                ctx.stroke();
                return;
            }
            ctx.lineJoin = "round";
            ctx.lineCap = "round";
            ctx.beginPath();
            hc.trace(ctx, pts);
            ctx.lineTo(pts[pts.length - 1].x, height);
            ctx.lineTo(pts[0].x, height);
            ctx.closePath();
            ctx.fillStyle = Qt.alpha(Theme.lively(hc.tone), Theme.chartVeil);
            ctx.fill();
            const more = hc.points(hc.secondary);
            if (more.length >= 2) {
                ctx.beginPath();
                hc.trace(ctx, more);
                ctx.setLineDash([Theme.s1 / 2, Theme.s1 / 2]);
                ctx.lineWidth = Theme.chartStroke * 0.75;
                ctx.strokeStyle = hc.secondaryTone;
                ctx.stroke();
                ctx.setLineDash([]);
            }
            ctx.beginPath();
            hc.trace(ctx, pts);
            ctx.lineWidth = Theme.chartStroke;
            ctx.strokeStyle = Theme.lively(hc.tone);
            ctx.stroke();
        }
    }

    Item {
        y: hc.headH
        width: parent.width
        height: plot.height
        visible: hc.hot >= 0
        readonly property real px: hc.hot >= 0 ? hc.xAt(hc.hot, hc.count) : 0
        readonly property real py: hc.hot >= 0 ? hc.yAt(hc.values[hc.hot]) : 0
        Rectangle { x: parent.px - width / 2; width: 1; height: parent.height; color: Theme.edge(3) }
        Rectangle {
            x: parent.px - width / 2; y: parent.py - height / 2
            width: Theme.s3; height: width; radius: width / 2
            color: Theme.glassIsland
            Rectangle { anchors.centerIn: parent; width: Theme.s2; height: width; radius: width / 2; color: Theme.lively(hc.tone) }
        }
    }

    HoverHandler { id: hover }
}
