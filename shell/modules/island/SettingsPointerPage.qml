import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/inputCatalog.mjs" as Catalog

Column {
    id: pointerPage
    required property var settings
    spacing: Theme.s4 + 2

    readonly property string kuwai: Paths.bin + "/kuwai"
    readonly property var kv: SessionState.values
    readonly property var ptrDefaults: ({
        speed: "-0.5", accel: "flat", "mouse-natural": "off", "mouse-scroll": "1", "scroll-smooth": "auto",
        "trackpad-speed": "0", "trackpad-accel": "adaptive", "trackpad-natural": "on", "trackpad-scroll": "0.7",
        tap: "on", "tap-drag": "on", "drag-lock": "off", "drag-3fg": "off", "palm-reject": "on",
        "typing-guard": "350", clickfinger: "on", "middle-emu": "off"
    })
    readonly property var mouseDefaults: ({
        thumb: "app", tilt: "app", "edge-tile": "on", "edge-slide": "on", "gap-double-click": "off", "middle-paste": "on",
        "corner-tl": "off", "corner-tr": "off", "corner-bl": "off", "corner-br": "off"
    })

    function ptr(k) { return kv["ptr." + k] || ptrDefaults[k]; }
    function setPtr(k, v) { Quickshell.execDetached([kuwai, "pointer", k, String(v)]); }
    function mouseOpt(k) { return kv["mouse." + k] || mouseDefaults[k]; }
    function setMouse(k, v) { Quickshell.execDetached([kuwai, "mouse", k, String(v)]); }
    function gestOpt(spec) { return Catalog.gestureAction(kv, spec); }
    function setGest(slot, v) { Quickshell.execDetached([kuwai, "gesture", slot, String(v)]); }

    property real pendingMouseSpeed: 0
    property real pendingPadSpeed: 0
    Timer { id: mouseSpeedLater; interval: Theme.enterMs; onTriggered: pointerPage.setPtr("speed", pointerPage.pendingMouseSpeed.toFixed(2)) }
    Timer { id: padSpeedLater; interval: Theme.enterMs; onTriggered: pointerPage.setPtr("trackpad-speed", pointerPage.pendingPadSpeed.toFixed(2)) }

    property var devices: []
    property string lastTriedSlot: ""
    property string lastTriedLabel: ""
    Timer { id: clearTried; interval: Theme.shimmerMs * 2; onTriggered: { pointerPage.lastTriedSlot = ""; } }

    function noteTry(slot, label) {
        lastTriedSlot = slot;
        lastTriedLabel = label;
        clearTried.restart();
    }

    function armProbe(on) {
        if (Hyprland.dispatch) Hyprland.dispatch("kuwai.gesture_probe(" + (on ? "true" : "false") + ")");
    }

    Component.onCompleted: {
        armProbe(true);
        devProbe.running = true;
    }
    Component.onDestruction: armProbe(false)
    onVisibleChanged: armProbe(visible)

    Process {
        id: devProbe
        command: ["hyprctl", "repl", "return kuwai.input_devices()"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (Array.isArray(parsed)) pointerPage.devices = parsed;
                } catch (e) {}
            }
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const d = String(event.data || "");
            if (d.indexOf("kuwai:gesture-hit:") === 0) {
                const slot = d.slice("kuwai:gesture-hit:".length);
                const spec = Catalog.TRACKPAD_GESTURES.find(g => g.slot === slot);
                if (spec) pointerPage.noteTry(slot, spec.title + " · " + (Catalog.ACTION_DESC[pointerPage.gestOpt(spec)] || pointerPage.gestOpt(spec)));
            }
        }
    }

    readonly property string deviceSummary: {
        if (!devices.length) return "Trackpad and mouse settings stay independent per device";
        const kinds = { trackpad: 0, "external-trackpad": 0, mouse: 0 };
        for (const d of devices) if (kinds[d.kind] !== undefined) kinds[d.kind]++;
        const parts = [];
        if (kinds.trackpad) parts.push(kinds.trackpad === 1 ? "Built-in trackpad" : kinds.trackpad + " trackpads");
        if (kinds["external-trackpad"]) parts.push(kinds["external-trackpad"] === 1 ? "External trackpad" : kinds["external-trackpad"] + " external trackpads");
        if (kinds.mouse) parts.push(kinds.mouse === 1 ? "1 mouse" : kinds.mouse + " mice");
        return parts.length ? "Detected: " + parts.join(" · ") : "Trackpad and mouse settings stay independent per device";
    }

    DrawSettings {}

    SettingsGroup {
        visible: SettingsIndex.hasTrackpad
        title: "Trackpad gestures"
        Rectangle {
            width: parent.width
            height: Math.max(Theme.sp(52), tryCol.implicitHeight + Theme.s3 * 2)
            radius: Theme.r2
            color: pointerPage.lastTriedSlot !== "" ? Theme.tint(Theme.accent, Theme.tintNotice) : Theme.wash(1)
            border.width: 1
            border.color: pointerPage.lastTriedSlot !== "" ? Theme.accent : Theme.edge(1)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }

            Row {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s3; rightMargin: Theme.s3 }
                spacing: Theme.s3
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "hand-swipe-right"
                    size: Theme.sp(Theme.glyphM)
                    color: pointerPage.lastTriedSlot !== "" ? Theme.accentText : Theme.textSecondary
                }
                Column {
                    id: tryCol
                    width: parent.width - Theme.sp(Theme.glyphM) - Theme.s3
                    spacing: 2
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: pointerPage.lastTriedLabel || "Try any gesture, wheel scroll or button here"
                        size: Theme.tSub
                        weight: Theme.wSemibold
                        color: Theme.textPrimary
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "Swipe or pinch on your trackpad, or scroll and click this pad to verify"
                        size: Theme.tFootnote
                        color: Theme.textTertiary
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                Accessible.role: Accessible.Pane
                Accessible.name: "Try your mouse buttons here"
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton
                onClicked: mouse => {
                    if (mouse.button === Qt.MiddleButton) pointerPage.noteTry("middle", "Middle click detected");
                    else if (mouse.button === Qt.BackButton) pointerPage.noteTry("thumb", "Thumb Back button detected");
                    else if (mouse.button === Qt.ForwardButton) pointerPage.noteTry("thumb", "Thumb Forward button detected");
                    else if (mouse.button === Qt.RightButton) pointerPage.noteTry("right", "Right click detected");
                    else pointerPage.noteTry("click", "Primary click detected");
                }
                onWheel: wheel => {
                    if (Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y) && wheel.angleDelta.x !== 0) {
                        pointerPage.noteTry("tilt", wheel.angleDelta.x > 0 ? "Horizontal scroll left" : "Horizontal scroll right");
                    } else if (wheel.angleDelta.y !== 0) {
                        pointerPage.noteTry("scroll", wheel.angleDelta.y > 0 ? "Scroll up detected" : "Scroll down detected");
                    }
                    wheel.accepted = true;
                }
            }
        }

        Repeater {
            model: Catalog.TRACKPAD_GESTURES
            Item {
                id: gRow
                required property var modelData
                required property int index
                readonly property string cur: pointerPage.gestOpt(modelData)
                readonly property bool lit: pointerPage.lastTriedSlot === modelData.slot || rowHover.hovered
                readonly property bool stacked: gChoice.implicitWidth > width * 0.44
                width: parent ? parent.width : Theme.panelS
                height: Math.max(Theme.sp(64), stacked ? gInfo.implicitHeight + gChoice.implicitHeight + Theme.s4 * 2 : Math.max(gInfo.implicitHeight, gChoice.implicitHeight, gPic.height) + Theme.s3 * 2)

                HoverHandler { id: rowHover }
                Rectangle {
                    visible: gRow.index > 0
                    x: gPic.x + gPic.width + Theme.s3
                    width: parent.width - x
                    height: 1
                    color: Theme.wash(1)
                }
                GestureDiagram {
                    id: gPic
                    x: Theme.s3
                    y: gRow.stacked ? Theme.s3 : Math.round((gRow.height - height) / 2)
                    fingers: gRow.modelData.fingers
                    motion: gRow.modelData.diagram
                    active: gRow.lit
                    disabled: gRow.cur === "off"
                }
                Column {
                    id: gInfo
                    x: gPic.x + gPic.width + Theme.s3
                    y: gRow.stacked ? Theme.s3 : Math.round((gRow.height - implicitHeight) / 2)
                    width: Math.max(Theme.sp(120), gRow.stacked ? gRow.width - x - Theme.s3 : gChoice.x - x - Theme.s3)
                    spacing: 2
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: gRow.modelData.title
                        size: Theme.tBody
                        weight: Theme.wMedium
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: Catalog.ACTION_DESC[gRow.cur] || gRow.cur
                        size: Theme.tFootnote
                        color: gRow.cur === "off" ? Theme.textDisabled : Theme.textTertiary
                    }
                }
                Segmented {
                    id: gChoice
                    x: gRow.width - width - Theme.s3
                    y: gRow.stacked ? gInfo.y + gInfo.implicitHeight + Theme.s2 : Math.round((gRow.height - height) / 2)
                    options: gRow.modelData.choices
                    current: gRow.cur
                    onPicked: id => pointerPage.setGest(gRow.modelData.slot, id)
                }
            }
        }
    }

    SettingsGroup {
        visible: SettingsIndex.hasTrackpad
        title: "Trackpad"
        SettingsRow {
            label: "Devices"
            detail: pointerPage.deviceSummary
        }
        SettingsRow {
            label: "Trackpad speed"
            detail: "Independent of mouse speed (built-in and external trackpads)"
            Slider {
                Layout.fillWidth: true; Layout.preferredWidth: Theme.sp(160); Layout.maximumWidth: Theme.sp(160); implicitHeight: Theme.sp(28)
                name: "Trackpad speed"
                from: -1; to: 1
                value: Number(pointerPage.ptr("trackpad-speed"))
                valueText: Math.round((value + 1) * 50) + "%"
                onMoved: v => { pointerPage.pendingPadSpeed = v; padSpeedLater.restart(); }
            }
        }
        SettingsRow {
            label: "Trackpad acceleration"
            detail: "Adaptive feels like a MacBook trackpad"
            Segmented {
                options: [{ id: "adaptive", label: "Adaptive" }, { id: "flat", label: "Flat" }]
                current: pointerPage.ptr("trackpad-accel")
                onPicked: id => pointerPage.setPtr("trackpad-accel", id)
            }
        }
        SettingsRow {
            label: "Natural scrolling"
            detail: "Content moves with your fingers"
            Toggle { on: pointerPage.ptr("trackpad-natural") === "on"; onToggled: pointerPage.setPtr("trackpad-natural", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Scroll speed"
            Segmented {
                options: [{ id: "0.4", label: "Slow" }, { id: "0.7", label: "Normal" }, { id: "1.2", label: "Fast" }]
                current: pointerPage.ptr("trackpad-scroll")
                onPicked: id => pointerPage.setPtr("trackpad-scroll", id)
            }
        }
        SettingsRow {
            label: "Tap to click"
            detail: "Two fingers right-click"
            Toggle { on: pointerPage.ptr("tap") === "on"; onToggled: pointerPage.setPtr("tap", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Tap and drag"
            detail: "Double-tap and hold to drag"
            Toggle { on: pointerPage.ptr("tap-drag") === "on"; onToggled: pointerPage.setPtr("tap-drag", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Drag lock"
            detail: "Keep holding a drag briefly after lifting your finger"
            Segmented {
                options: [{ id: "off", label: "Off" }, { id: "timeout", label: "Brief" }, { id: "sticky", label: "Tap to drop" }]
                current: pointerPage.ptr("drag-lock")
                onPicked: id => pointerPage.setPtr("drag-lock", id)
            }
        }
        SettingsRow {
            label: "Three-finger drag"
            detail: "Drag windows and text with three fingers (replaces 3-finger swipes when set to 3)"
            Segmented {
                options: [{ id: "off", label: "Off" }, { id: "3fg", label: "3 fingers" }, { id: "4fg", label: "4 fingers" }]
                current: pointerPage.ptr("drag-3fg")
                onPicked: id => pointerPage.setPtr("drag-3fg", id)
            }
        }
        SettingsRow {
            label: "Palm rejection"
            detail: "Ignore accidental trackpad touches while typing"
            Toggle { on: pointerPage.ptr("palm-reject") === "on"; onToggled: pointerPage.setPtr("palm-reject", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Gesture typing guard"
            detail: "Pause swipe gestures right after a keypress"
            Segmented {
                options: [{ id: "0", label: "Off" }, { id: "250", label: "250 ms" }, { id: "350", label: "350 ms" }, { id: "600", label: "600 ms" }]
                current: pointerPage.ptr("typing-guard")
                onPicked: id => pointerPage.setPtr("typing-guard", id)
            }
        }
        SettingsRow {
            label: "Click style"
            detail: "Click anywhere with two fingers for right-click, or use bottom-right corner"
            Segmented {
                options: [{ id: "on", label: "Two-finger" }, { id: "off", label: "Corner" }]
                current: pointerPage.ptr("clickfinger")
                onPicked: id => pointerPage.setPtr("clickfinger", id)
            }
        }
        SettingsRow {
            label: "Two-finger back and forward"
            detail: "Handled natively by browsers and file managers on Wayland; never intercepted by kuwai"
        }
    }

    SettingsGroup {
        title: "Mouse"
        SettingsRow {
            label: "Mouse speed"
            detail: "Independent of trackpad speed"
            Slider {
                Layout.fillWidth: true; Layout.preferredWidth: Theme.sp(160); Layout.maximumWidth: Theme.sp(160); implicitHeight: Theme.sp(28)
                name: "Mouse speed"
                from: -1; to: 1
                value: Number(pointerPage.ptr("speed"))
                valueText: Math.round((value + 1) * 50) + "%"
                onMoved: v => { pointerPage.pendingMouseSpeed = v; mouseSpeedLater.restart(); }
            }
        }
        SettingsRow {
            label: "Mouse acceleration"
            Segmented {
                options: [{ id: "flat", label: "Flat" }, { id: "adaptive", label: "Adaptive" }]
                current: pointerPage.ptr("accel")
                onPicked: id => pointerPage.setPtr("accel", id)
            }
        }
        SettingsRow {
            label: "Natural scrolling with a mouse"
            Toggle { on: pointerPage.ptr("mouse-natural") === "on"; onToggled: pointerPage.setPtr("mouse-natural", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Mouse wheel speed"
            Segmented {
                options: [{ id: "0.6", label: "Slow" }, { id: "1", label: "Normal" }, { id: "1.6", label: "Fast" }]
                current: pointerPage.ptr("mouse-scroll")
                onPicked: id => pointerPage.setPtr("mouse-scroll", id)
            }
        }
        SettingsRow {
            label: "Wheel smoothing"
            detail: "Prevents high-resolution scroll wheels from jumping"
            Segmented {
                options: [{ id: "auto", label: "Auto" }, { id: "raw", label: "Raw" }, { id: "discrete", label: "Discrete" }]
                current: pointerPage.ptr("scroll-smooth")
                onPicked: id => pointerPage.setPtr("scroll-smooth", id)
            }
        }
        SettingsRow {
            key: "notchWheelVolume"
            label: "Wheel on notch changes volume"
            detail: "Off, the wheel turns through what’s live: music, timers, agents. Workspace pills still step workspaces"
            Toggle { on: Settings.notchWheelVolume; onToggled: Settings.set("notchWheelVolume", !Settings.notchWheelVolume) }
        }
        SettingsRow {
            label: "Middle-click paste"
            detail: "Paste selected text with middle click; Super+Middle click maximizes"
            Toggle { on: pointerPage.mouseOpt("middle-paste") === "on"; onToggled: pointerPage.setMouse("middle-paste", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Thumb buttons"
            detail: "Smart keeps Back/Forward in browsers, files and editors, and steps workspaces elsewhere"
            Segmented {
                options: Catalog.THUMB_MODES.slice(0, 5)
                current: pointerPage.mouseOpt("thumb")
                onPicked: id => pointerPage.setMouse("thumb", id)
            }
        }
        SettingsRow {
            label: "Wheel tilt"
            detail: "Horizontal scroll tilt left and right"
            Segmented {
                options: Catalog.TILT_MODES
                current: pointerPage.mouseOpt("tilt")
                onPicked: id => pointerPage.setMouse("tilt", id)
            }
        }
        SettingsRow {
            label: "Drag to edge to tile"
            detail: "Sides fill half the screen, corners a quarter, the top all of it"
            Toggle { on: pointerPage.mouseOpt("edge-tile") === "on"; onToggled: pointerPage.setMouse("edge-tile", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Slide onto the next screen"
            detail: "Keep pushing past an uneven edge to reach the other screen"
            Toggle { on: pointerPage.mouseOpt("edge-slide") === "on"; onToggled: pointerPage.setMouse("edge-slide", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Double-click empty gap"
            detail: "Action when double-clicking open wallpaper outside any window"
            Segmented {
                options: Catalog.GAP_CLICK_MODES
                current: pointerPage.mouseOpt("gap-double-click")
                onPicked: id => pointerPage.setMouse("gap-double-click", id)
            }
        }
    }

    SettingsGroup {
        title: "Hot corners"
        Repeater {
            model: [
                { key: "corner-tl", label: "Top left" },
                { key: "corner-tr", label: "Top right" },
                { key: "corner-bl", label: "Bottom left" },
                { key: "corner-br", label: "Bottom right" }
            ]
            SettingsRow {
                required property var modelData
                label: modelData.label
                detail: "Off by default; never triggers over fullscreen windows"
                Segmented {
                    options: Catalog.HOT_CORNER_MODES.slice(0, 5)
                    current: pointerPage.mouseOpt(modelData.key)
                    onPicked: id => pointerPage.setMouse(modelData.key, id)
                }
            }
        }
    }
}
