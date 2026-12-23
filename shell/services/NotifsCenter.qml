import QtQuick
import Quickshell
import Quickshell.Hyprland
import "panelToggle.mjs" as PanelToggle

Scope {
    id: center

    required property var notifs

    function openControls(module, via, screenName) {
        const n = center.notifs;
        n.centerModule = module || "";
        const sameScreen = !screenName || screenName === (Island.hostsCenter ? Island.screen : n.centerScreen);
        if (n.centerOpen && n.centerTab === "controls" && sameScreen) return;
        toggleCenter("controls", via || "key", screenName || "");
    }

    function toggleCenter(tab, via, screenName) {
        const n = center.notifs;
        if (tab === "agents") { Island.toggle("agents", screenName || "", via || "key"); return; }
        const go = s => {
            const t = ["sound", "controls"].includes(tab) ? tab : "notifications";
            if (Island.hostsCenter) {
                const name = t === "notifications" ? "notifications" : "controls";
                const here = Island.isCenter(Island.panel) && PanelToggle.heldFrom(Island.shown, s);
                if (here && Island.panel === name && n.centerTab !== t) { n.centerTab = t; return; }
                if (here && Island.panel === name) { Island.close(); return; }
                if (via === "pointer" && Date.now() - n.closedAt < 350) return;
                n.centerTab = t;
                if (here) Island.switchTo(name); else Island.openOn(name, s, via || "key");
                return;
            }
            if (n.centerOpen && n.centerTab !== t && s === n.centerScreen) { n.centerTab = t; return; }
            if (n.centerOpen && s !== n.centerScreen) {
                n.centerTab = t; n.centerScreen = s; setCenter(false, via); n.closedAt = 0; Qt.callLater(() => setCenter(true, via)); return;
            }
            n.centerTab = t;
            if (!n.centerOpen) n.centerScreen = s;
            setCenter(!n.centerOpen, via);
        };
        if (screenName) go(screenName); else Screens.refresh(go);
    }

    function setCenter(open, via) {
        const n = center.notifs;
        console.info("center: " + (open ? "open" : "close") + " via " + via + (open === n.centerOpen ? " (no change)" : ""));
        if (open === n.centerOpen || open && Saver.locked) return;
        if (Island.hostsCenter) {
            if (!open) { if (Island.isCenter(Island.panel)) Island.close(); return; }
            if (via === "pointer" && Date.now() - n.closedAt < 350) return;
            Island.openOn(n.centerTab === "notifications" ? "notifications" : "controls", n.centerScreen || Screens.focusedName, via);
            return;
        }
        n.centerVia = via === "pointer" ? "pointer" : "key";
        if (open && via === "pointer" && Date.now() - n.closedAt < 350) return;
        n.centerOpen = open;
        if (open && Island.panel !== "") Island.close();
        if (!open) {
            n.closedAt = Date.now();
            n.markSeen();
        }
    }

    function centerBack() {
        if (Island.hostsCenter && Island.isCenter(Island.panel)) Island.back();
        else setCenter(false, "key");
    }

    function followIsland() {
        const n = center.notifs;
        if (!Island.hostsCenter) return;
        const here = Island.isCenter(Island.panel);
        if (here) {
            if (Island.panel === "notifications") n.centerTab = "notifications";
            else if (n.centerTab === "notifications") n.centerTab = "controls";
            n.centerScreen = Island.screen;
            n.centerVia = Island.via;
            n.centerMorphFrom = "";
            n.centerMorphFromRect = null;
        }
        if (here === n.centerOpen) return;
        n.centerOpen = here;
        if (!here) { n.closedAt = Date.now(); n.markSeen(); }
    }

    Connections {
        target: Island
        function onPanelChanged() { center.followIsland(); }
        function onScreenChanged() { center.followIsland(); }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "openwindow" || !center.notifs.centerOpen || Island.hostsCenter) return;
            const addr = Island.windowToFollow(event.data, false);
            if (!addr) return;
            center.setCenter(false, "pointer");
            focusNew.addr = addr;
            focusNew.restart();
        }
    }

    Timer {
        id: focusNew
        property string addr: ""
        interval: 120
        onTriggered: Hyprland.dispatch("hl.dsp.focus({window = 'address:0x" + addr + "'})")
    }
}
