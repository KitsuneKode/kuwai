import QtQuick
import QtTest
import Quickshell
import qs.components

ShellRoot {
    PanelWindow {
        id: panel
        implicitWidth: 480
        implicitHeight: 160
        property int menus: 0
        property int chosen: 0
        Item {
            id: icon
            width: 24; height: 24
            anchors.centerIn: parent
        }
        TrayMenu {
            id: menu
            window: panel
            anchorItem: icon
            sticky: true
            items: [
                {text: "Show window", triggered: () => panel.chosen++},
                {text: "Unavailable", enabled: false},
                {isSeparator: true},
                {text: "Preferences", triggered: () => panel.chosen++}
            ]
        }
        TestCase { id: t; name: "TrayMenu"; when: false }
        function exercise() {
            menu.togglePinned(false);
            t.wait(400);
            const a = menu.rowAt(0), b = menu.rowAt(1), c = menu.rowAt(3);
            if (!a || !b || !c || panel.menus !== 1) return "menu did not open";
            t.mouseMove(a, 20, 10);
            t.wait(850);
            if (!menu.open || !a.selected) return "hover was lost";
            t.mouseMove(b, 20, 10);
            t.wait(60);
            if (b.selected || a.selected) return "disabled row selected";
            t.mouseMove(c, 20, 10);
            t.wait(6600);
            if (!menu.open || !c.selected) return "menu expired while pointed at";
            c.parent.parent.parent.grabToImage(image => image.saveToFile("/out/hover.png"));
            t.wait(200);
            t.mouseClick(c, 20, 10, Qt.LeftButton);
            t.wait(240);
            if (panel.chosen !== 1 || menu.open || panel.menus !== 0) return "click did not dismiss once";
            menu.openByKeys();
            t.wait(300);
            if (!menu.open || !menu.rowAt(0)?.selected) return "first row did not light";
            menu.close();
            return "";
        }
        Timer {
            running: true
            interval: 550
            onTriggered: {
                const issue = panel.exercise();
                console.log(issue ? "UI_SMOKE_FAILED: " + issue : "UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
