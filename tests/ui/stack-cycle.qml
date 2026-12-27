import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    id: scene
    IslandBar {}
    TestCase { id: t; name: "StackCycle"; when: false }
    function exercise() {
        const w = RehearsalWindows.store.list.find(a => a && a.restRow);
        if (!w) return "no island";
        Settings.set("bar","island");
        Settings.set("islandRest","minimal");
        Settings.set("islandSplit",true);
        Settings.set("onlyNeeded",false);
        Settings.set("quietPills",true);
        Settings.set("pillRotation","changes");
        const s = w.split;
        const timer = s.stackTimer;
        const front = side => s.arrangement.stacks[side]?.front || "";
        const both = () => [front(-1),front(1)].join("/");
        const widths = () => [-1,1].map(side => Math.round(s.pillOf(front(side)).w)).join("/");
        w.near = true;
        Island.calcPin = {expr:"8 * 8", value:"64"};
        Island.shelfFiles = ["/home/test/sample.txt"];
        Updates.data = {repo:[{name:"fixture",new:"2"}]};
        Alerts.active = [{id:"mem",level:"warn",title:"Memory at 82%",glyph:"M"}];
        t.wait(700);
        if (!front(-1) || !front(1)) return "expected two stacks, got " + both();
        const first = both(), size = widths();
        timer.interval = 600;
        if (timer.running) return "turning near the pointer";
        w.near = false;
        if (!timer.running) return "did not start";
        const turns = [];
        for (let i=0; i<4; i++) {
            const old = both();
            for (let tick=0; tick<36 && both() === old; tick++) t.wait(30);
            if (old === both()) return "no turn after " + turns;
            turns.push(both());
            for (const side of [-1,1]) if (!s.pillOf(front(side)).masked) return "input gap";
            t.wait(390);
            if (widths() !== size) return "width changed: " + size + " to " + widths();
        }
        console.log("STACK_TURNS", first, turns.join(", "), size);
        if (both() !== first || timer.running) return "did not settle";
        Settings.set("pillRotation","always");
        t.wait(120);
        if (!timer.running) return "continuous mode missed";
        w.hovered = true;
        if (timer.running) return "turned under pointer";
        w.hovered = false;
        Alerts.active = [{id:"mem",level:"crit",title:"Memory at 98%",glyph:"M"}];
        t.wait(1400);
        if (front(1) !== "sys") return "critical alert was hidden";
        Settings.set("pillRotation","manual");
        t.wait(120);
        if (timer.running) return "manual mode moved";
        if (!s.stepStack(-1,1) || front(-1) !== "shelf") return "manual step failed";
        if (!Live.collect().some(t => t.kind === "calc")) return "keyboard missed stacked item";
        return "";
    }
    Timer {
        running: true
        interval: 700
        onTriggered: {
            const issue = scene.exercise();
            console.log(issue ? "UI_SMOKE_FAILED: " + issue : "UI_SMOKE_CAPTURED");
            Qt.quit();
        }
    }
}
