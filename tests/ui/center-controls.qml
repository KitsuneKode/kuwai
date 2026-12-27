import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.config
import qs.services
import qs.modules.notifications

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 440; height: 760
        color: Theme.glassSolid
        QtObject {
            id: fake
            property bool open: true
            readonly property string tab: Notifs.centerTab
            property Item ui: content
            property string query: ""
            readonly property var terms: query.toLowerCase().split(/\s+/).filter(t => t)
            function matchesText(text) { return !terms.length || terms.every(t => (text || "").toLowerCase().includes(t)); }
            function highlight(text) { return (text || "").replace(/&/g, "&amp;").replace(/</g, "&lt;"); }
            property bool instant: true
            function snap() {}
            function revealAt(ms) { return 1; }
            function tip(item, on, text, keys) {}
            property var selected: null
            property Item selectedRow: null
            property Item hoverRow: null
            property bool keyboard: false
            function setExpanded(app, on) {}
            function setHover(row, on) {}
        }
        QtObject { id: wifiCard; property var networks: ({ values: [] }); property bool scannerEnabled: false }
        QtObject { id: btCard; property bool enabled: true; property bool discovering: false }
        CenterContent { id: content; anchors.fill: parent; center: fake; hosting: true }
        WifiSharing {
            id: sharing
            width: parent.width
            open: false
            visible: open
            network: "Studio"
        }
        WifiSignIn {
            id: login
            width: parent.width
            network: "Campus"
            adapter: "wifi-test"
            visible: false
            property bool done: false
            onDismissed: done = true
        }
        TestCase { id: t; name: "CenterControls"; when: false }
        function fail(reason) { console.log("UI_SMOKE_FAILED: " + reason); Qt.quit(); }
        function picture(name) { scene.contentItem.grabToImage(r => r.saveToFile("/out/" + name + ".png")); t.wait(200); }
        function find(root, test) {
            if (!root) return null;
            if (test(root)) return root;
            for (const c of root.children || []) { const f = scene.find(c, test); if (f) return f; }
            return null;
        }
        Timer {
            interval: 600; running: true
            onTriggered: {
                Outputs.pinned = true;
                Outputs.present = [{ name: "alsa_output.speaker", title: "Speakers", kind: "builtin" },
                                   { name: "bluez_output.headset", title: "Headphones", kind: "bluetooth" }];
                Outputs.inUse = "alsa_output.speaker";
                Notifs.centerTab = "controls";
                t.wait(400);
                const d = content.display;
                d.wifiDevice = wifiCard;
                d.adapter = btCard;
                scene.picture("controls-home");
                const picker = scene.find(d, c => c.visible && c.label === "Sound output" && c.options);
                const segment = name => scene.find(picker, c => c.visible && c.Accessible.role === Accessible.PageTab && c.Accessible.name === name);
                if (!picker || !segment("Headphones") || !segment("Speakers") || !segment("Speakers").Accessible.selected || segment("Headphones").Accessible.selected) {
                    scene.fail("missing inline output choices"); return;
                }
                const more = scene.find(d, c => c.visible && c.activeFocusOnTab && c.Accessible.name === "Wi‑Fi: Show networks");
                if (!more) { scene.fail("no chevron to open the networks with"); return; }
                more.parent.forceActiveFocus(Qt.TabFocusReason);
                t.keyClick(Qt.Key_Right);
                if (!more.activeFocus) { scene.fail("→ on the Wi-Fi tile did not reach its chevron (" + scene.activeFocusItem + ")"); return; }
                t.keyClick(Qt.Key_Return);
                t.wait(500);
                scene.picture("controls-wifi");
                if (d.module !== "wifi") { scene.fail("the Wi-Fi chevron did not open its module"); return; }
                const back = scene.find(d, c => c.label === "Back to Controls" && c.visible);
                if (!back) { scene.fail("the module has no Back"); return; }
                content.search.forceActiveFocus();
                t.keyClick(Qt.Key_Down);
                t.keyClick(Qt.Key_Escape);
                if (d.module !== "") { scene.fail("Esc in the Wi-Fi module did not return to the tiles (" + d.module + ")"); return; }
                t.wait(100);
                if (!more.activeFocus) { scene.fail("Esc in the Wi-Fi module did not go back to the chevron that opened it (" + scene.activeFocusItem + ")"); return; }
                for (let i = 0; i < 6; i++) t.keyClick(Qt.Key_Up);
                if (content.search.activeFocus) { scene.fail("↑ from the top went to a search field that isn't shown"); return; }
                more.forceActiveFocus(Qt.TabFocusReason);
                t.keyClick("/");
                if (!content.search.activeFocus || content.search.text !== "" || content.searchTucked) { scene.fail("/ did not open an empty search (" + content.search.text + ")"); return; }
                t.keyClick(Qt.Key_Escape);
                t.wait(100);
                if (content.search.activeFocus) { scene.fail("Esc in an empty search left the keys on a hidden field"); return; }
                more.forceActiveFocus(Qt.TabFocusReason);
                d.openModule("bluetooth");
                t.wait(500);
                scene.picture("controls-bluetooth");
                if (d.module !== "bluetooth") { scene.fail("the Bluetooth chevron did not open its module"); return; }
                t.mouseClick(scene.find(d, c => c.label === "Back to Controls" && c.visible));
                t.wait(300);
                if (d.module !== "") { scene.fail("Back did not return to the tiles"); return; }
                fake.query = "jio";
                t.wait(300);
                if (d.module !== "wifi") { scene.fail("typing a search did not open the Wi-Fi module"); return; }
                fake.query = "";
                d.reset();
                t.wait(300);
                const warmth = scene.find(d, c => c.label === "Warmth" && c.visible && c.moved !== undefined);
                if (!warmth) { scene.fail("no Warmth slider to walk past"); return; }
                let moves = 0;
                warmth.moved.connect(() => moves++);
                warmth.forceActiveFocus(Qt.TabFocusReason);
                t.keyClick(Qt.Key_Down);
                if (moves !== 0) { scene.fail("↓ on a slider lying flat changed it instead of moving on"); return; }
                if (warmth.activeFocus) { scene.fail("↓ on a slider lying flat did not move to the next row"); return; }
                warmth.forceActiveFocus(Qt.TabFocusReason);
                t.keyClick(Qt.Key_Right);
                if (moves !== 1) { scene.fail("→ on a slider did not change it"); return; }
                Notifs.shareKnown = true;
                Notifs.dndMute = false;
                sharing.open = true;
                t.wait(350);
                if (!sharing.info?.canShare || sharing.png || sharing.busy) { scene.fail("Wi-Fi status must load without a QR code"); return; }
                const reveal = scene.find(sharing, c => c.visible && c.text === "Share Wi-Fi" && c.request !== undefined);
                const hotspot = scene.find(sharing, c => c.visible && c.text === "Hotspot" && c.request !== undefined);
                if (!reveal || !hotspot) { scene.fail("no Wi-Fi sharing controls"); return; }
                reveal.forceActiveFocus(Qt.TabFocusReason);
                t.keyClick(Qt.Key_Return);
                t.wait(350);
                if (!sharing.showing) { scene.fail("Enter did not show the Wi-Fi code: " + sharing.error); return; }
                Notifs.dndMute = true;
                if (sharing.showing || sharing.png) { scene.fail("screen sharing kept the Wi-Fi code"); return; }
                Notifs.dndMute = false;
                reveal.request();
                sharing.network = "Guest";
                t.wait(450);
                if (sharing.png || sharing.busy) { scene.fail("a late code survived a network change"); return; }
                hotspot.request();
                if (sharing.prompt !== "start" || sharing.active) { scene.fail("opening hotspot must ask first"); return; }
                sharing.back();
                if (sharing.prompt || sharing.active) { scene.fail("cancel started the hotspot"); return; }
                hotspot.request();
                sharing.run("start");
                t.wait(350);
                if (!sharing.active || sharing.png) { scene.fail("the simulated hotspot did not start privately"); return; }
                hotspot.request();
                sharing.run("stop");
                t.wait(350);
                if (sharing.active || sharing.error) { scene.fail("the simulated hotspot did not stop"); return; }
                sharing.open = false;
                login.visible = true;
                const user = scene.find(login, c => c.placeholder === "Username");
                const server = scene.find(login, c => c.placeholder === "Sign-in server");
                const secret = scene.find(login, c => c.secret === true && c.placeholder === "Password");
                if (!user || !server || !secret || secret.enabled || login.ready) { scene.fail("unverified login accepted"); return; }
                user.text = "student";
                server.text = "login.example.edu";
                secret.text = "sample";
                if (!login.ready) { scene.fail("sign-in form not ready"); return; }
                login.submit();
                for (let i = 0; i < 25 && !login.done; i++) t.wait(200);
                if (!login.done || secret.text) { scene.fail("sign-in did not clear the password or finish"); return; }
                console.log("UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
