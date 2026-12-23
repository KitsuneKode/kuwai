import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.config
import qs.services
import "kuuPoint.mjs" as Point
import "../../services/voxRing.mjs" as Ring

Scope {
    id: root
    property var target: null
    property string focusAtLoad: ""
    readonly property string activeAddress: Hyprland.activeToplevel?.lastIpcObject?.address ?? ""
    readonly property bool allowed: !Saver.away && !Saver.showing && !Saver.locked && !DictationLive.hidden
        && !Activities.voxBusy && Clipboard.recSince <= 0
    onAllowedChanged: if (!allowed) clear()
    onActiveAddressChanged: {
        if (!target) return;
        if (target.rect) {
            if (activeAddress !== target.address && (activeAddress !== "" || !settle.running))
                clear();
        } else if (focusAtLoad !== "" && activeAddress !== focusAtLoad) {
            clear();
        }
    }
    function clear() {
        expire.stop();
        settle.stop();
        box = null;
        focusAtLoad = "";
        target = null;
    }
    FileView {
        path: Paths.runtime + "/kuwai/kuu-point.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: root.clear()
        onLoaded: {
            root.clear();
            const next = root.allowed && Point.request(text(), Date.now());
            if (!next) return;
            expire.interval = next.remaining;
            expire.start();
            Hyprland.refreshMonitors();
            Hyprland.refreshToplevels();
            root.focusAtLoad = root.activeAddress;
            root.target = next;
            settle.start();
        }
    }
    Timer { id: expire; onTriggered: root.clear() }
    Timer {
        id: settle
        interval: Ring.LOOK_MS
        onTriggered: root.position()
    }
    Connections {
        target: Hyprland
        enabled: !!root.target
        function onRawEvent(event) {
            if (/^(movewindow|changefloatingmode|fullscreen|workspace|focusedmon|openwindow|closewindow|activelayout|activespecial|moveworkspace|monitor|activewindow|configreloaded|pin|minimized|changegroupactive|moveintogroup|moveoutofgroup|togglegroup|alterzorder|lockgroups|screencast)/.test(event.name))
                root.clear();
        }
    }
    property var box: null
    function position() {
        if (!allowed || !target || (target.rect && activeAddress !== target.address)) return;
        const copy = value => JSON.parse(JSON.stringify(value));
        const clients = Ring.ipcObjects(Hyprland.toplevels.values);
        const monitors = Ring.ipcObjects(Hyprland.monitors.values);
        box = Point.locate(copy(target), copy(clients), copy(monitors), Theme.hyprRounding,
            { active: activeAddress, outset: Theme.s3, targetRounding: Theme.r2 });
    }
    Variants {
        model: Quickshell.screens
        delegate: LazyLoader {
            id: seat
            required property var modelData
            active: !!root.box && root.box.monitor === modelData.name && !Saver.isOutputOff(modelData.name)
            PanelWindow {
                id: mark
                screen: seat.modelData
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.namespace: "kuwai-kuu-point"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}
                color: "transparent"
                KuuMark {
                    x: root.box?.x ?? 0
                    y: root.box?.y ?? 0
                    width: root.box?.w ?? 0
                    height: root.box?.h ?? 0
                    mode: root.box?.mode ?? "window"
                    tight: root.box?.tight ?? false
                    rounding: root.box?.radius ?? (mode === "target" ? Theme.r2 : Theme.r3)
                }
            }
        }
    }
}
