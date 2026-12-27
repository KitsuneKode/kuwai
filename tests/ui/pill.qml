// The island's Agents capsule with T3 threads in its states (bin/kuwai-ui-test --case pill): it
// says what is wanted as a word ("Approval", "Question 2", "Limit reached"),
// the turning count only for plain work, and stays inside its outline. A
// picture of each goes to /out/pill-<state>.png.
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
        width: 900; height: 70
        color: Theme.glassSolid
        QtObject {
            id: fakeBar
            property string screenName: "fixture"
            property var player: null
        }
        IslandSplit {
            id: split
            anchors.fill: parent
            bar: fakeBar
            leftEdge: scene.width / 2 - 56
            rightEdge: scene.width / 2 + 56
            topY: 12
            h: 34
        }
        Rectangle { x: split.leftEdge; y: split.topY; width: 112; height: 34; radius: 17; color: Theme.cutout }
        TestCase { id: driver; name: "Pill"; when: false }
        readonly property var states: [
            { id: "approval", running: 1, waiting: 1, items: [{ thread: "a", status: "waiting", ask: "approval", title: "Approve the plan" }, { thread: "b", status: "running", title: "x" }], pill: "agents", want: "", noCount: true },
            { id: "questions", running: 0, waiting: 2, items: [{ thread: "a", status: "waiting", ask: "question", title: "q1" }, { thread: "b", status: "waiting", ask: "question", title: "q2" }], pill: "agents", want: "", noCount: true },
            { id: "limit", running: 0, waiting: 0, items: [{ thread: "a", status: "failed", limited: true, provider: "claudeAgent", title: "l" }], pill: "limits", want: "Out" },
            { id: "many", running: 4, waiting: 1, items: [{ thread: "a", status: "waiting", ask: "approval", provider: "antigravity", title: "Approve the plan" }, { thread: "b", status: "running", provider: "claudeAgent", title: "x" }, { thread: "c", status: "running", provider: "claudeAgent", title: "y" }, { thread: "d", status: "running", provider: "claudeAgent", title: "z" }, { thread: "e", status: "running", provider: "codex", title: "w" }], pill: "agents", want: "", noCount: true },
            { id: "busy", running: 3, waiting: 0, items: [{ thread: "b", status: "running", provider: "claudeAgent", title: "x" }, { thread: "c", status: "running", provider: "claudeAgent", title: "y" }, { thread: "e", status: "running", provider: "codex", title: "w" }], pill: "agents", want: "", noCount: true },
            { id: "limits-soon", running: 0, waiting: 0, items: [], pill: "limits", want: "15m", quota: [["antigravity", "Antigravity", ["Antigravity", 15], ["Antigravity-2", 25]]] },
            { id: "limits-later", running: 0, waiting: 0, items: [], pill: "limits", want: "1h", quota: [["claude", "Claude", ["Work", 90]], ["codex", "Codex", ["Personal", 200]]] },
            { id: "limits-swipe", running: 0, waiting: 0, items: [], pill: "limits", want: "1h", swipe: true, quota: [["claude", "Claude", ["Work", 90]], ["codex", "Codex", ["Personal", 200]]] },
            { id: "budget", running: 1, waiting: 1, items: [{ thread: "a", status: "waiting", ask: "approval", title: "Approve the plan" }, { thread: "b", status: "running", title: "x" }], pill: "sys", want: "", alerts: [{ id: "temp", level: "warn", glyph: "\u{f050f}", title: "CPU at 96°", detail: "" }], quota: [["antigravity", "Antigravity", ["Antigravity", 15]]] },
            { id: "working", running: 2, waiting: 0, items: [{ thread: "a", status: "running", title: "w" }, { thread: "b", status: "running", title: "w2" }, { thread: "c", status: "completed", title: "d" }], pill: "agents", want: "1" }
        ]
        property int at: 0
        property int late: 0
        function fail(r) { console.log("UI_SMOKE_FAILED: " + r); Qt.quit(); }
        function find(item, pred) { if (pred(item)) return item; for (const c of item.children || []) { const f = find(c, pred); if (f) return f; } return null; }
        function stage() {
            const s = states[at];
            Settings.set("islandSplit", true);
            Settings.set("onlyNeeded", false);
            Settings.set("limitAlerts", true);
            Alerts.active = s.alerts || [];
            T3Code.alive = true;
            T3Code.running = s.running; T3Code.waiting = s.waiting;
            T3Code.rawItems = s.items; T3Code.rawFinished = s.items.filter(i => i.status === "completed").length;
            const t0 = Limits.now;
            Limits.providers = (s.quota || []).map(([driver, label, ...accounts]) => ({ driver: driver, label: label,
                accounts: accounts.map(([name, mins]) => ({ key: driver + ":" + name, driver: driver, name: name,
                    windows: [{ id: "session", kind: "session", label: "Session", used: 100, resetsAt: t0 + mins * 60000 - 1000, durationMins: 300 }] })) }));
            late = 0;
            check.restart();
        }
        Timer {
            id: check
            interval: 1500
            onTriggered: {
                const s = scene.states[scene.at];
                const pill = split.pills.find(p => p.name === s.pill);
                if ((!pill || !pill.out) && scene.late++ < 6) { check.restart(); return; }
                if (!pill || !pill.out) { scene.fail(s.id + ": the " + s.pill + " capsule isn't out"); return; }
                const out = split.pills.filter(p => p.out).length;
                if (out > split.marks) { scene.fail(s.id + ": " + out + " capsules beside the island, the budget is " + split.marks); return; }
                if (s.held && split.pills.find(p => p.name === s.held).out) { scene.fail(s.id + ": " + s.held + " should wait behind More"); return; }
                if (s.pill === "limits" && pill.x < split.rightEdge) { scene.fail(s.id + ": limits must sit on the right"); return; }
                if (s.noCount) {
                    const num = scene.find(pill, c => c.text !== undefined && /^\d+$/.test(String(c.text)) && c.visible);
                    if (num) { scene.fail(s.id + ": agents capsule should not show count \"" + num.text + "\""); return; }
                }
                if (s.want) {
                    const said = scene.find(pill, c => c.text !== undefined && String(c.text) === s.want && c.visible);
                    if (!said) { scene.fail(s.id + ": the capsule doesn't say \"" + s.want + "\""); return; }
                    const r = said.mapToItem(pill, 0, 0);
                    if (r.x < 0 || r.x + said.width > pill.width + 0.5) { scene.fail(s.id + ": \"" + s.want + "\" runs outside its capsule"); return; }
                }
                if (s.swipe) {
                    const t = pill.inputTarget, c = t.mapToItem(scene.contentItem, t.width / 2, t.height / 2);
                    driver.mousePress(scene.contentItem, c.x, c.y);
                    for (let i = 1; i <= 8; i++) { driver.mouseMove(scene.contentItem, c.x, c.y - i * 9); driver.wait(16); }
                    driver.mouseRelease(scene.contentItem, c.x, c.y - 72);
                    driver.wait(400);
                    if (split.demand.limits) { scene.fail(s.id + ": swiping the limits capsule up did not hide it"); return; }
                    if (split.limitsHidden !== split.limitsKey) { scene.fail(s.id + ": the hidden state is not remembered"); return; }
                    if (!split.hasHidden || split.hiddenCount < 1) { scene.fail(s.id + ": hidden count was not recorded"); return; }
                    split.restoreHidden();
                    driver.wait(200);
                    if (split.hasHidden) { scene.fail(s.id + ": restoreHidden did not clear hidden state"); return; }
                }
                scene.contentItem.grabToImage(img => {
                    img.saveToFile("/out/pill-" + s.id + ".png");
                    if (++scene.at < scene.states.length) scene.stage();
                    else { console.log("UI_SMOKE_CAPTURED"); Qt.quit(); }
                });
            }
        }
        Component.onCompleted: stage()
    }
}
