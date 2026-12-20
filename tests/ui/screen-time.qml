import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: scene
        width: 560
        height: 520
        visible: true
        TestCase { id: t; name: "ScreenTimeKeys"; when: false }
        function find(it, check) {
            if (check(it)) return it;
            for (const child of it.children || []) {
                const found = find(child, check);
                if (found) return found;
            }
            return null;
        }
        function run() {
            const apps = Array.from({length:15}, (_, i) => ({
                key: "test-" + i, label: "Tool " + i, seconds: 900 - 30*i, category: i%2 ? "design" : "writing"
            }));
            ScreenTime.show({date:"2026-12-20", total_seconds:10350, apps:apps}, null, false, null);
            host.active = true;
            t.wait(450);
            const v = host.item;
            const list = find(v, c => typeof c.selectIndex === "function" && c.cursorKey !== undefined);
            const button = find(v, c => String(c.text || "").startsWith("Show 3 more"));
            if (!list || !button) return "missing list or Show more";
            button.forceActiveFocus(Qt.TabFocusReason);
            t.wait(120);
            t.keyClick(Qt.Key_Return);
            t.wait(150);
            if (!list.activeFocus || list.shown.length !== 15 || list.cursorKey !== "test-12") return "Show more lost its place";
            const flick = find(v, c => c.contentY !== undefined && c.contentHeight > c.height);
            if (!flick || flick.contentY <= 0) return "new rows were not scrolled into view";
            t.keyClick(Qt.Key_Down);
            if (list.cursorKey !== "test-13") return "Down did not reach next app";
            const swapped = apps.slice();
            [swapped[13], swapped[14]] = [swapped[14], swapped[13]];
            ScreenTime.show({date:"2026-12-20",total_seconds:10350,apps:swapped}, null, false, null);
            t.wait(150);
            if (list.cursorKey !== "test-13" || v.appKeyIndex !== 14) return "refresh changed selected app";
            t.keyClick(Qt.Key_Return);
            t.wait(100);
            if (ScreenTime.selectedApp !== "test-13") return "opened wrong app";
            ScreenTime.closeApp();
            t.wait(150);
            if (!list.activeFocus || list.cursorKey !== "test-13" || flick.contentY <= 0) return "Back lost selection or scroll " + [list.activeFocus,list.cursorKey,flick.contentY,v.listScrollY,v.appKeyIndex,v.openedByKeys];
            ScreenTime.toggleCategory("writing");
            t.wait(100);
            if (v.appKeyIndex !== 0 || list.shown.length !== 8 || ScreenTime.rowLimit !== ScreenTime.pageSize) return "filter left a stale selection";
            return "";
        }
        Loader {
            id: host
            anchors.fill: parent
            active: false
            focus: true
            sourceComponent: ScreenTimeView {}
        }
        Timer {
            interval: 400
            running: true
            onTriggered: {
                const reason = scene.run();
                console.log(reason ? "UI_SMOKE_FAILED: " + reason : "UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
