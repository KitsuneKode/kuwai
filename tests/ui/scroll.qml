import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.components
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: scene
        visible: true
        width: Theme.panelM; height: 566
        color: Theme.glassSolid
        property var times: []
        property real last: 0
        property int step: 0
        property bool running: false
        property var flick: null
        property var grid: null
        property int hots: 0
        property int looks: 0
        readonly property int frames: 240

        TestCase { id: driver; name: "Scroll"; when: false }
        Connections { target: scene.grid; ignoreUnknownSignals: true; function onHotChanged() { if (scene.running && scene.grid.hot >= 0 && scene.gap < Theme.reflowMs && Date.now() - scene.wheeled < Theme.reflowMs) scene.hots++; } }
        Connections {
            target: scene.grid
            ignoreUnknownSignals: true
            function onPartsChanged() { if (scene.running) scene.partsSeen++; }
            function onShownPartsChanged() { if (scene.running) scene.looks++; if (scene.probing) scene.echoes++; }
            function onOwnerChanged() { if (scene.running) scene.owners++; if (scene.probing) scene.echoes++; }
        }
        property int partsSeen: 0
        property bool probing: false
        property int echoes: 0
        property int owners: 0
        property var before: []
        function delegates() {
            const dots = grid.children[1].children;
            const legend = grid.children[2].children;
            return Array.prototype.slice.call(dots).concat(Array.prototype.slice.call(legend));
        }

        SystemPanel {
            id: panel
            anchors.fill: parent
            memApps: [{ app: "Firefox", mb: 4600, count: 14 }, { app: "Steam", mb: 2100, count: 9 }, { app: "Code", mb: 1700, count: 11 },
                      { app: "Spotify", mb: 780, count: 6 }, { app: "Quickshell", mb: 520, count: 1 }, { app: "Kitty", mb: 330, count: 3 }]
        }

        function walk(item, test) {
            if (!item) return null;
            if (test(item)) return item;
            const kids = item.children || [];
            for (let i = 0; i < kids.length; i++) {
                const hit = walk(kids[i], test);
                if (hit) return hit;
            }
            return null;
        }
        function stage() {
            SystemStats.gpuState = "active";
            SystemStats.gpuVendor = "nvidia";
            SystemStats.gpu = 0.12;
            SystemStats.gpuMemUsed = 1450;
            SystemStats.gpuMemTotal = 8192;
            Alerts.last = { disks: [] };
            Alerts.trend = [
                { mount: "/", name: "System", total: 194e9, used: 138e9, free: 56e9, pct: 71, limit: 75, perWeek: 2e9, days: 12 },
                { mount: "/home/ada/Depot", name: "Depot", total: 213e9, used: 183e9, free: 30e9, pct: 86, limit: 80, perWeek: 6e9, days: 0 },
                { mount: "/home/ada/Storage", name: "Storage", total: 120e9, used: 91e9, free: 29e9, pct: 76, limit: 80, perWeek: 1e9, days: 16 }
            ];
            Alerts.disksRead = true;
        }
        Component.onCompleted: stage()

        Timer {
            interval: 3000; running: true
            onTriggered: {
                scene.flick = scene.walk(panel, i => i instanceof Flickable && i.contentHeight > i.height + 1);
                scene.grid = scene.walk(panel, i => i.owner !== undefined && i.cells !== undefined);
                if (!scene.flick) { console.log("UI_SMOKE_FAILED: the overview did not scroll (nothing below the fold)"); Qt.quit(); return; }
                if (scene.grid) {
                    const dots = scene.grid.children[1];
                    const at = dots.mapToItem(scene.contentItem, dots.width / 2, dots.height / 2);
                    driver.mouseMove(scene.contentItem, at.x, at.y, 20);
                }
                go.start();
            }
        }
        Timer {
            id: go
            interval: 500
            onTriggered: {
                scene.before = scene.grid ? scene.delegates() : [];
                scene.running = true;
                scene.last = Date.now();
                scene.wheel();
            }
        }
        onFrameSwapped: {
            if (!running) return;
            const now = Date.now();
            times.push(now - last);
            last = now;
            step++;
            if (step >= frames) { running = false; finish(); return; }
            wheel();
        }
        property bool down: true
        property real wheeled: 0
        property real gap: 0
        function wheel() {
            if (flick.contentY >= flick.contentHeight - flick.height - 1) down = false;
            else if (flick.contentY <= 1) down = true;
            const at = flick.mapToItem(scene.contentItem, flick.width / 2, flick.height / 2);
            gap = Date.now() - wheeled;
            wheeled = Date.now();
            driver.mouseWheel(scene.contentItem, at.x, at.y, 0, down ? -40 : 40, Qt.NoButton, Qt.NoModifier, -1);
        }
        function finish() {
            const t = times.slice(5).sort((a, b) => a - b);
            const at = q => t[Math.min(t.length - 1, Math.floor(q * t.length))];
            const avg = t.reduce((n, v) => n + v, 0) / Math.max(1, t.length);
            const after = grid ? delegates() : [];
            if (grid) {
                probing = true;
                grid.parts = grid.parts.map(p => Object.assign({}, p));
                probing = false;
            }
            const rebuilt = after.length !== before.length || after.some((d, i) => d !== before[i]);
            console.log("SCROLL_FRAMES " + JSON.stringify({ frames: t.length, avg: Math.round(avg * 10) / 10, p50: at(0.5), p95: at(0.95), max: t[t.length - 1], hoverChanges: hots, partsGiven: partsSeen, partsPassedOn: looks, cellMaps: owners, sameNumbersPassedOn: echoes, delegates: after.length, rebuilt: rebuilt, span: Math.round(flick.contentHeight - flick.height) }));
            if (hots > 0) console.log("UI_SMOKE_FAILED: while the list scrolled under a still pointer the memory dots were lit " + hots + " times");
            else if (rebuilt) console.log("UI_SMOKE_FAILED: the memory dots or their legend were built again while the list scrolled");
            else if (looks > partsSeen || owners > partsSeen || echoes > 0) console.log("UI_SMOKE_FAILED: the memory dots changed with no new numbers");
            else console.log("UI_SMOKE_CAPTURED");
            Qt.quit();
        }
    }
}
