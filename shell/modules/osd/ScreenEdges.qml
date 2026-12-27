import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import qs.services
import "../../services/screenEdges.mjs" as Edges

Scope {
    id: root
    readonly property bool on: (SessionState.values["mouse.edge-slide"] || "on") === "on" && Quickshell.screens.length > 1
        && !Saver.showing && !Saver.locked && !Saver.screensOff
    readonly property var places: Quickshell.screens.map(s => ({ name: s.name, x: s.x, y: s.y, width: s.width, height: s.height }))
    readonly property bool busy: Quickshell.screens.some(s => {
        const m = Hyprland.monitorFor(s);
        return GameSession.here(s.name) || (m && m.activeWorkspace && Island.filmWs(m.activeWorkspace));
    })
    readonly property string plan: on && !busy ? JSON.stringify(Edges.deadEdges(places).map(e => {
        const s = places.find(p => p.name === e.screen);
        return Object.assign({}, e, { left: e.x - s.x, top: e.y - s.y });
    })) : "[]"

    function cross(strip, x, y, carry) {
        const to = Edges.landing(places, strip, x, y);
        if (to) Hyprland.dispatch("kuwai.edge_slide(" + JSON.stringify(strip.screen) + ", " + to.x + ", " + to.y + ", nil, " + carry + ")");
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom" || !event.data.startsWith("kuwai:carry:")) return;
            const [x, y] = event.data.slice(12).split(",").map(Number);
            const edge = JSON.parse(root.plan).find(e => x >= e.x && x < e.x + e.width && y >= e.y && y < e.y + e.height);
            if (edge) root.cross(edge, x, y, true);
        }
    }

    Variants {
        model: root.plan === "[]" ? [] : [root.plan]
        Process {
            id: reader
            required property string modelData
            command: ["setpriv", "--pdeathsig", "KILL", "--", "python3", Paths.root + "/lib/kuwai_edges.py", modelData]
            running: true
            stdout: SplitParser {
                onRead: line => {
                    if (root.plan !== reader.modelData) return;
                    const [i, x, y] = JSON.parse(line);
                    const strip = JSON.parse(root.plan)[i];
                    root.cross(strip, strip.x + x, strip.y + y, false);
                }
            }
        }
    }
}
