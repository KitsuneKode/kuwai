import QtQuick
import qs.config

Column {
    id: sc
    property string title: ""
    property string big: ""
    property string caption: ""
    property string statusBadge: ""
    property color statusTone: Theme.textSecondary
    property var parts: []
    property real total: 1
    property real limitPct: -1
    property bool scanning: false
    property int rows: 6
    property int dot: 5
    property int gap: 3
    property int hot: -1
    property string unit: " GB"
    property real scanPos: 1.2
    property var prevOwner: []
    property var prevColors: []
    property var sparks: []

    function fmt(v) { return v >= 10 ? Math.round(v) + unit : v.toFixed(1) + unit; }

    function paintField() {
        if (visible && field.width > 0 && field.height > 0) field.requestPaint();
    }
    onVisibleChanged: paintField()

    function triggerScan() {
        if (Theme.reduceMotion || !visible) { scanPos = 1.2; paintField(); return; }
        scanSweep.restart();
    }

    function burstAt(cellsList) {
        if (Theme.reduceMotion || !cellsList.length) return;
        const step = sc.dot + sc.gap;
        const next = sparks.slice();
        const stride = Math.max(1, Math.ceil(cellsList.length / 44));
        for (let i = 0; i < cellsList.length; i += stride) {
            const item = cellsList[i];
            const col = Math.floor(item.idx / sc.rows);
            const row = item.idx % sc.rows;
            const ang = -Math.PI * 0.5 + (Math.random() - 0.5) * 1.9;
            const spd = 28 + Math.random() * 64;
            next.push({
                x: col * step + sc.dot * 0.5,
                y: row * step + sc.dot * 0.5,
                vx: Math.cos(ang) * spd,
                vy: Math.sin(ang) * spd - 14,
                color: item.color,
                life: 1.0,
                r: 1.6 + Math.random() * 1.6
            });
        }
        sparks = next;
        paintField();
    }

    spacing: Theme.s2

    readonly property int cols: Math.max(1, Math.floor((width + gap) / (dot + gap)))
    readonly property int cells: cols * rows
    readonly property var owner: {
        const out = new Array(cells).fill(-1);
        let at = 0;
        for (let i = 0; i < parts.length; i++) {
            const val = Math.max(0, parts[i].value || 0);
            const n = val > 0 ? Math.max(1, Math.round(val / Math.max(total, 1e-9) * cells)) : 0;
            for (let k = 0; k < n && at < cells; k++) out[at++] = i;
        }
        return out;
    }

    onOwnerChanged: {
        if (prevOwner.length === owner.length && prevOwner.length > 0) {
            const freed = [];
            for (let i = 0; i < owner.length; i++) {
                if (prevOwner[i] >= 0 && owner[i] < 0) {
                    const c = prevColors[prevOwner[i]] || Theme.accent;
                    freed.push({ idx: i, color: c });
                }
            }
            if (freed.length >= 2) burstAt(freed);
        }
        prevOwner = owner.slice();
        prevColors = parts.map(p => p.color);
        paintField();
    }
    onHotChanged: paintField()
    onLimitPctChanged: paintField()
    onScanPosChanged: paintField()
    onScanningChanged: {
        if (scanning && visible && !Theme.reduceMotion) scanPass.restart();
        else { scanPass.stop(); triggerScan(); }
    }
    readonly property bool stepping: scanning && visible && !Theme.reduceMotion
    property bool counted: false
    function count() { if (stepping !== counted) { Theme.stepUsers += stepping ? 1 : -1; counted = stepping; } }
    onSteppingChanged: count()
    Component.onDestruction: if (counted) Theme.stepUsers--
    Connections {
        target: Theme
        enabled: sc.stepping
        function onStepChanged() { scanPass.restart(); }
    }
    Component.onCompleted: {
        count();
        prevOwner = owner.slice();
        prevColors = parts.map(p => p.color);
        if (!Theme.reduceMotion) scanSweep.restart();
    }

    NumberAnimation {
        id: scanSweep
        target: sc
        property: "scanPos"
        from: 0
        to: 1.2
        duration: Theme.wallCutMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.easeOut
    }
    NumberAnimation {
        id: scanPass
        target: sc
        property: "scanPos"
        from: 0
        to: 1.18
        duration: Theme.shimmerMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.easeSine
    }
    FrameAnimation {
        running: sc.sparks.length > 0 && sc.visible
        onTriggered: {
            const dt = Math.min(frameTime, 0.05);
            const alive = [];
            for (let i = 0; i < sc.sparks.length; i++) {
                const s = sc.sparks[i];
                s.x += s.vx * dt;
                s.y += s.vy * dt;
                s.vy += 140 * dt;
                s.life -= dt * 1.9;
                if (s.life > 0.02) alive.push(s);
            }
            sc.sparks = alive;
            sc.paintField();
        }
    }

    Column {
        width: sc.width
        spacing: 2
        Label { visible: sc.title !== ""; text: sc.title; size: Theme.tSub; color: Theme.textSecondary; bottomPadding: 2 }
        Row {
            width: parent.width
            spacing: Theme.s2
            Label {
                id: heroVal
                text: sc.hot >= 0 && sc.parts[sc.hot] ? sc.fmt(sc.parts[sc.hot].value) : sc.big
                size: Theme.tTitle1; weight: Theme.wBold; rounded: true
                color: sc.hot >= 0 && sc.parts[sc.hot] ? sc.parts[sc.hot].color : Theme.textPrimary
                tabular: true
            }
            Rectangle {
                visible: sc.hot < 0 && sc.statusBadge !== ""
                anchors.verticalCenter: heroVal.verticalCenter
                width: badgeLbl.implicitWidth + Theme.s3
                height: badgeLbl.implicitHeight + Theme.s1
                radius: height / 2
                color: Theme.tint(sc.statusTone, 0.16)
                border.width: 1
                border.color: Qt.alpha(sc.statusTone, 0.34)
                Label {
                    id: badgeLbl
                    anchors.centerIn: parent
                    text: sc.statusBadge
                    size: Theme.tCaption; weight: Theme.wMedium
                    color: Qt.tint(sc.statusTone, Qt.alpha(Theme.textPrimary, 0.45))
                }
            }
        }
        Label {
            width: parent.width
            elide: Text.ElideRight
            text: sc.hot >= 0 && sc.parts[sc.hot] ? sc.parts[sc.hot].label + (sc.parts[sc.hot].detail ? "  ·  " + sc.parts[sc.hot].detail : "") : sc.caption
            size: Theme.tSub; color: Theme.textSecondary
        }
    }

    Item {
        width: sc.width
        height: sc.rows * (sc.dot + sc.gap) - sc.gap + Theme.s2
        Canvas {
            id: field
            anchors.fill: parent
            renderStrategy: Canvas.Cooperative
            onWidthChanged: sc.paintField()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const step = sc.dot + sc.gap;
                const yOff = Theme.s1;
                const r = Math.max(1.5, sc.dot * 0.36);
                const cols = sc.cols;
                const rows = sc.rows;
                const owner = sc.owner;
                const parts = sc.parts;
                const hot = sc.hot;
                const scan = sc.scanPos;

                for (let c = 0; c < cols; c++) {
                    const cxFrac = cols > 1 ? c / (cols - 1) : 0;
                    const wave = sc.scanning ? Math.exp(-Math.pow((cxFrac - scan) * 8.5, 2)) : Math.exp(-Math.pow((cxFrac - scan) * 10.0, 2));
                    const revealed = sc.scanning || Theme.reduceMotion ? 1.0 : Math.max(0, Math.min(1, (scan - cxFrac + 0.08) / 0.12));
                    for (let row = 0; row < rows; row++) {
                        const idx = c * rows + row;
                        const p = owner[idx];
                        const x = c * step;
                        const y = yOff + row * step;
                        if (p < 0 || revealed <= 0.02) {
                            ctx.globalAlpha = 0.22 + wave * 0.18;
                            ctx.fillStyle = Theme.textTertiary;
                            ctx.beginPath();
                            ctx.roundedRect(x, y, sc.dot, sc.dot, r, r);
                            ctx.fill();
                            continue;
                        }
                        const col = Theme.lively(parts[p] ? parts[p].color : Theme.accent);
                        const lit = hot < 0 || p === hot;
                        const alpha = (lit ? 1.0 : 0.22) * revealed;
                        if (lit) {
                            ctx.globalAlpha = (hot === p ? 0.36 : 0.18 + wave * 0.26) * revealed;
                            ctx.fillStyle = col;
                            ctx.beginPath();
                            ctx.roundedRect(x - 1.5, y - 1.5, sc.dot + 3, sc.dot + 3, r + 1.2, r + 1.2);
                            ctx.fill();
                        }
                        ctx.globalAlpha = alpha;
                        ctx.fillStyle = col;
                        ctx.beginPath();
                        ctx.roundedRect(x, y, sc.dot, sc.dot, r, r);
                        ctx.fill();
                    }
                }

                if (sc.limitPct > 0 && sc.limitPct < 100) {
                    const lx = Math.round(width * sc.limitPct / 100);
                    ctx.globalAlpha = 0.72;
                    ctx.fillStyle = sc.statusTone;
                    ctx.fillRect(lx - 1, 0, 2, height);
                }

                for (let i = 0; i < sc.sparks.length; i++) {
                    const s = sc.sparks[i];
                    ctx.globalAlpha = Math.max(0, s.life * 0.35);
                    ctx.fillStyle = s.color;
                    ctx.beginPath();
                    ctx.arc(s.x, yOff + s.y, s.r * 2.1, 0, Math.PI * 2);
                    ctx.fill();
                    ctx.globalAlpha = Math.max(0, s.life);
                    ctx.beginPath();
                    ctx.arc(s.x, yOff + s.y, s.r, 0, Math.PI * 2);
                    ctx.fill();
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            Accessible.ignored: true
            onPositionChanged: mouse => {
                const c = Math.floor(mouse.x / (sc.dot + sc.gap));
                const r = Math.max(0, Math.min(sc.rows - 1, Math.floor((mouse.y - Theme.s1) / (sc.dot + sc.gap))));
                sc.hot = sc.owner[Math.max(0, Math.min(sc.cells - 1, c * sc.rows + r))];
            }
            onExited: sc.hot = -1
        }
    }

    Flow {
        width: sc.width
        spacing: Theme.s1
        Repeater {
            model: sc.parts
            Rectangle {
                id: chip
                required property var modelData
                required property int index
                readonly property bool lit: sc.hot === index
                width: Math.min(chipRow.implicitWidth + Theme.s3 + 2, sc.width)
                height: Math.max(22, chipRow.implicitHeight + Theme.s1 + 2)
                radius: height / 2
                color: lit ? Theme.wash(2) : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                Row {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 5
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: 3.5; color: Theme.lively(chip.modelData.color) }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: chip.modelData.label; size: Theme.tFootnote; color: chip.lit ? Theme.textPrimary : Theme.textSecondary }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: sc.fmt(chip.modelData.value); size: Theme.tFootnote; color: Theme.textTertiary; tabular: true }
                }
                HoverHandler { onHoveredChanged: sc.hot = hovered ? chip.index : (sc.hot === chip.index ? -1 : sc.hot) }
                Accessible.role: Accessible.StaticText
                Accessible.name: chip.modelData.label + " " + sc.fmt(chip.modelData.value)
            }
        }
    }
}
