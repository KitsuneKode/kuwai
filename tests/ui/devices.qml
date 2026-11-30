import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.config
import qs.components
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 640; height: 900
        color: Theme.glassSolid

        property var nodes: []
        property int made: 0
        property int bad: 0
        property int delegates: 0
        property bool tearing: false
        readonly property var names: nodes.map(n => n ? n.name : "")
        function drop(n) { nodes = nodes.filter(x => x && x !== n); }

        Component {
            id: fakeNode
            QtObject {
                property string name
                property bool gone: false
                Component.onDestruction: { gone = true; scene.tearing = true; scene.drop(this); scene.tearing = false; }
            }
        }

        Column {
            id: list
            width: 300
            Repeater {
                id: rep
                model: SettledModel { source: scene.nodes; comparisonMode: ObjectComparison.Identity }
                Rectangle {
                    required property var modelData
                    width: 300; height: 4
                    color: Theme.wash(1)
                    Component.onCompleted: { scene.delegates++; if (!modelData || modelData.gone || scene.tearing) scene.bad++; }
                }
            }
        }
        Item {
            x: 300; width: 340; height: 900
            SoundPage { id: page; width: 320 }
        }

        TestCase { id: t; name: "Devices"; when: false }
        function fail(reason) { console.log("UI_SMOKE_FAILED: " + reason); Qt.quit(); }
        function dev(name, kind, title) { return { name: name, kind: kind, title: title, detail: "", codec: kind === "bluetooth" ? "aac" : "", glyph: "", image: "", volume: 0.4, muted: false, battery: -1 }; }
        Timer {
            interval: 300; running: true
            onTriggered: {
                Outputs.pinned = true;
                const ja11 = scene.dev("alsa_output.usb-FIIO_JadeAudio_JA11-00.analog-stereo", "usb", "FiiO JA11");
                const buds = scene.dev("bluez_output.E4_98_E0_03_C9_C4.1", "bluetooth", "Sony WF-C510");
                const d07 = scene.dev("alsa_output.usb-TTGK_Technology_Co._Ltd_Audiocular_D07-00.analog-stereo", "usb", "Audiocular D07");
                Outputs.playing = ja11.name;
                for (let i = 0; i < 100; i++) {
                    const fresh = [];
                    for (let k = 0; k < 1 + i % 3; k++) fresh.push(fakeNode.createObject(scene, { name: "node-" + (scene.made++) }));
                    scene.nodes = scene.nodes.concat(fresh);
                    Outputs.present = i % 2 ? [ja11, buds] : i % 3 ? [ja11, d07, buds] : [ja11];
                    if (i % 4 === 0) t.wait(0);
                    const doomed = scene.nodes.filter((n, j) => (j + i) % 2 === 0);
                    for (const n of doomed) n.destroy();
                    if (i % 7 === 0) { for (const n of scene.nodes.slice()) n.destroy(); }
                    Outputs.present = i % 5 ? [ja11] : [];
                    t.wait(i % 3);
                }
                t.wait(100);
                if (scene.bad) { scene.fail(scene.bad + " delegates were made for a device already gone"); return; }
                if (rep.count !== scene.nodes.length) { scene.fail("the list shows " + rep.count + " rows for " + scene.nodes.length + " devices"); return; }
                if (scene.delegates < 100) { scene.fail("only " + scene.delegates + " rows were ever made"); return; }
                if (scene.delegates > scene.made) { scene.fail(scene.delegates + " rows made for " + scene.made + " devices: the list was rebuilt instead of updated"); return; }
                Outputs.present = [ja11, buds];
                t.wait(50);
                if (page.rows.length !== 2) { scene.fail("Settings → Sound lists " + page.rows.length + " outputs for 2"); return; }
                console.log("UI_SMOKE_CAPTURED devices made " + scene.made + ", rows made " + scene.delegates);
                Qt.quit();
            }
        }
    }
}
