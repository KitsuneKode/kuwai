import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.config
import qs.components
import qs.services
import "../../services/snapPreview.mjs" as Snap

Scope {
    id: root
    property var zone: null
    property var kept: null
    readonly property var output: Snap.outputOf(kept, Quickshell.screens)
    readonly property bool shown: zone !== null && !Saver.locked
    onZoneChanged: if (zone) kept = zone
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const next = Snap.said(event.data);
            if (next !== undefined) root.zone = next;
        }
    }
    Timer { id: rest; interval: Theme.exitMs * 2; running: !root.shown && root.kept !== null; onTriggered: root.kept = null }
    LazyLoader {
        active: root.kept !== null && root.output !== null
        PanelWindow {
            id: win
            screen: root.output
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "kuwai.snap"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}
            color: "transparent"
            readonly property var z: root.kept || ({ x: 0, y: 0, width: 0, height: 0 })
            Spring { id: sx; tier: Theme.springSlow; epsilon: 0.5; target: win.z.x - (win.screen ? win.screen.x : 0) }
            Spring { id: sy; tier: Theme.springSlow; epsilon: 0.5; target: win.z.y - (win.screen ? win.screen.y : 0) }
            Spring { id: sw; tier: Theme.springSlow; epsilon: 0.5; target: win.z.width }
            Spring { id: sh; tier: Theme.springSlow; epsilon: 0.5; target: win.z.height }
            Component.onCompleted: {
                for (const s of [sx, sy, sw, sh]) { s.value = s.target; s.settled = true; }
                seen = true;
            }
            property bool seen: false
            Rectangle {
                x: sx.value; y: sy.value; width: sw.value; height: sh.value
                radius: Theme.hyprRounding
                color: Qt.alpha(Theme.glassBlack, 0.26)
                border.width: 2
                border.color: Theme.edge(5)
                opacity: win.seen && root.shown ? 1 : 0
                scale: win.seen && root.shown || Theme.reduceMotion ? 1 : 0.97
                Behavior on opacity { NumberAnimation { duration: root.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Behavior on scale { NumberAnimation { duration: root.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            }
        }
    }
}
