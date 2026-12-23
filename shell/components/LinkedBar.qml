// A total split into parts, drawn as a field of dots, with its legend (after
// Clove's storage bar). Hovering a part, in the bar or in the legend, lights
// it in both and rewrites the line above: the chart explains itself where you
// look, instead of a tooltip. One big number on top (the whole), the parts
// below.
//
//   LinkedBar {
//       big: "9.1 GB"; caption: "of 24 GB in use"
//       parts: [{ label: "Zen", value: 2.9, color: Theme.orange, detail: "20 processes" }, …]
//       total: 24                       // parts may not fill it: the rest is empty dots
//   }
//
// Dots fill column by column (left to right, top to bottom within a column),
// so each part is a block you can point at. Values change in place (no
// re-layout animation): it's a reading.
import QtQuick
import qs.config

Column {
    id: lb
    property string title: ""                  // the card's own label, as the Meters above it have
    property string big: ""
    property string caption: ""
    property var parts: []
    property real total: 1
    property int rows: 6
    property int dot: 5
    property int gap: 2
    property int hot: -1                       // the part under the pointer (bar or legend)
    property string unit: ""
    function fmt(v) { return v >= 10 ? Math.round(v) + unit : v.toFixed(1) + unit; }

    spacing: 8

    readonly property int cols: Math.max(1, Math.floor((width + gap) / (dot + gap)))
    readonly property int cells: cols * rows
    // Cell → part index (-1 empty), part blocks in order.
    readonly property var memo: ({ owner: [], ownerKey: "", parts: [], partsKey: "" })
    readonly property var owner: {
        const out = new Array(cells).fill(-1);
        let at = 0;
        for (let i = 0; i < parts.length; i++) {
            const n = Math.round(Math.max(0, parts[i].value) / Math.max(total, 1e-9) * cells);
            for (let k = 0; k < n && at < cells; k++) out[at++] = i;
        }
        const key = out.join();
        if (key === memo.ownerKey) return memo.owner;
        memo.ownerKey = key;
        memo.owner = out;
        return out;
    }
    readonly property var shownParts: {
        const key = parts.map(p => [p.label, p.value, p.color, p.detail].join("\u0001")).join("\u0002");
        if (key === memo.partsKey) return memo.parts;
        memo.partsKey = key;
        memo.parts = parts;
        return parts;
    }
    readonly property Item scroller: {
        for (let p = parent; p; p = p.parent) if (p instanceof Flickable) return p;
        return null;
    }
    property bool scrolling: false
    Connections {
        target: lb.scroller
        ignoreUnknownSignals: true
        function onContentYChanged() { lb.scrolling = true; settle.restart(); }
    }
    Timer { id: settle; interval: Theme.reflowMs; onTriggered: { lb.scrolling = false; area.light(); } }

    // ── The number, and the line that becomes the hovered part ─────────
    Column {
        width: lb.width
        spacing: 1
        Label { visible: lb.title !== ""; text: lb.title; size: Theme.tSub; color: Theme.textSecondary; bottomPadding: 4 }
        Label {
            text: lb.hot >= 0 && lb.shownParts[lb.hot] ? lb.fmt(lb.shownParts[lb.hot].value) : lb.big
            size: Theme.tTitle1; weight: Theme.wBold; rounded: true
            color: lb.hot >= 0 && lb.shownParts[lb.hot] ? lb.shownParts[lb.hot].color : Theme.textPrimary
            tabular: true
        }
        Label {
            width: parent.width
            elide: Text.ElideRight
            text: lb.hot >= 0 && lb.shownParts[lb.hot] ? lb.shownParts[lb.hot].label + (lb.shownParts[lb.hot].detail ? "  ·  " + lb.shownParts[lb.hot].detail : "") : lb.caption
            size: Theme.tSub; color: Theme.textSecondary
        }
    }

    // ── The dots ───────────────────────────────────────────────────────
    Item {
        width: lb.width
        height: lb.rows * (lb.dot + lb.gap) - lb.gap
        Repeater {
            model: lb.cells
            Rectangle {
                required property int index
                readonly property int col: Math.floor(index / lb.rows)
                readonly property int row: index % lb.rows
                readonly property int part: index < lb.owner.length ? lb.owner[index] : -1
                x: col * (lb.dot + lb.gap); y: row * (lb.dot + lb.gap)
                width: lb.dot; height: lb.dot; radius: lb.dot / 2
                color: part >= 0 && lb.shownParts[part] ? Theme.lively(lb.shownParts[part].color) : Theme.wash(2)
                opacity: lb.hot < 0 || part === lb.hot ? 1 : 0.28
                Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            property point seen: Qt.point(-1, -1)
            function light() {
                if (!containsMouse) { lb.hot = -1; return; }
                const c = Math.floor(mouseX / (lb.dot + lb.gap)), r = Math.min(lb.rows - 1, Math.max(0, Math.floor(mouseY / (lb.dot + lb.gap))));
                lb.hot = lb.owner[Math.max(0, Math.min(lb.cells - 1, c * lb.rows + r))] ?? -1;
            }
            onPositionChanged: mouse => {
                const at = mapToItem(null, mouse.x, mouse.y);
                if (lb.scrolling || (at.x === seen.x && at.y === seen.y)) return;
                seen = at;
                light();
            }
            onExited: if (!lb.scrolling) lb.hot = -1
        }
    }

    // ── The legend: the same parts, lit together ───────────────────────
    Flow {
        width: lb.width
        spacing: 4
        Repeater {
            model: lb.shownParts.length
            Rectangle {
                id: chip
                required property int index
                readonly property var modelData: lb.shownParts[index] || ({ label: "", value: 0, color: "transparent" })
                readonly property bool lit: lb.hot === index
                width: Math.min(chipRow.implicitWidth + 14, lb.width); height: Math.max(22, chipRow.implicitHeight + 6); radius: height / 2
                color: Theme.ink(lit ? 0.12 : 0)
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                Row {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 5
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: 3.5; color: Theme.lively(chip.modelData.color) }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: chip.modelData.label; size: Theme.tFootnote; color: chip.lit ? Theme.textPrimary : Theme.textSecondary }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: lb.fmt(chip.modelData.value); size: Theme.tFootnote; color: Theme.textTertiary; tabular: true }
                }
                HoverHandler { onHoveredChanged: if (!lb.scrolling) lb.hot = hovered ? chip.index : (lb.hot === chip.index ? -1 : lb.hot) }
                Accessible.role: Accessible.StaticText
                Accessible.name: chip.modelData.label + " " + lb.fmt(chip.modelData.value)
            }
        }
    }
}
