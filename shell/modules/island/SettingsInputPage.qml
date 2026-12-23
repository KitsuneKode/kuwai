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
import "../../services/shortcutMeta.mjs" as SM

Column {
    id: inputPage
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
        thumb: "app", tilt: "app", "edge-tile": "on", "gap-double-click": "off", "middle-paste": "on",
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
    Timer { id: mouseSpeedLater; interval: Theme.enterMs; onTriggered: inputPage.setPtr("speed", inputPage.pendingMouseSpeed.toFixed(2)) }
    Timer { id: padSpeedLater; interval: Theme.enterMs; onTriggered: inputPage.setPtr("trackpad-speed", inputPage.pendingPadSpeed.toFixed(2)) }

    property var devices: []
    property string lastTriedSlot: ""
    property string lastTriedLabel: ""
    Timer { id: clearTried; interval: Theme.shimmerMs * 2; onTriggered: { inputPage.lastTriedSlot = ""; } }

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
                    if (Array.isArray(parsed)) inputPage.devices = parsed;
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
                if (spec) inputPage.noteTry(slot, spec.title + " · " + (Catalog.ACTION_DESC[inputPage.gestOpt(spec)] || inputPage.gestOpt(spec)));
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

    SettingsGroup {
        title: "Trackpad gestures"
        Rectangle {
            width: parent.width
            height: Math.max(Theme.sp(52), tryCol.implicitHeight + Theme.s3 * 2)
            radius: Theme.r2
            color: inputPage.lastTriedSlot !== "" ? Theme.tint(Theme.accent, Theme.tintNotice) : Theme.wash(1)
            border.width: 1
            border.color: inputPage.lastTriedSlot !== "" ? Theme.accent : Theme.edge(1)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }

            Row {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s3; rightMargin: Theme.s3 }
                spacing: Theme.s3
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "hand-swipe-right"
                    size: Theme.sp(Theme.glyphM)
                    color: inputPage.lastTriedSlot !== "" ? Theme.accentText : Theme.textSecondary
                }
                Column {
                    id: tryCol
                    width: parent.width - Theme.sp(Theme.glyphM) - Theme.s3
                    spacing: 2
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: inputPage.lastTriedLabel || "Try any gesture, wheel scroll or button here"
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
                    if (mouse.button === Qt.MiddleButton) inputPage.noteTry("middle", "Middle click detected");
                    else if (mouse.button === Qt.BackButton) inputPage.noteTry("thumb", "Thumb Back button detected");
                    else if (mouse.button === Qt.ForwardButton) inputPage.noteTry("thumb", "Thumb Forward button detected");
                    else if (mouse.button === Qt.RightButton) inputPage.noteTry("right", "Right click detected");
                    else inputPage.noteTry("click", "Primary click detected");
                }
                onWheel: wheel => {
                    if (Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y) && wheel.angleDelta.x !== 0) {
                        inputPage.noteTry("tilt", wheel.angleDelta.x > 0 ? "Horizontal scroll left" : "Horizontal scroll right");
                    } else if (wheel.angleDelta.y !== 0) {
                        inputPage.noteTry("scroll", wheel.angleDelta.y > 0 ? "Scroll up detected" : "Scroll down detected");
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
                readonly property string cur: inputPage.gestOpt(modelData)
                readonly property bool lit: inputPage.lastTriedSlot === modelData.slot || rowHover.hovered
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
                    onPicked: id => inputPage.setGest(gRow.modelData.slot, id)
                }
            }
        }
    }

    SettingsGroup {
        title: "Trackpad"
        SettingsRow {
            label: "Devices"
            detail: inputPage.deviceSummary
        }
        SettingsRow {
            label: "Trackpad speed"
            detail: "Independent of mouse speed (built-in and external trackpads)"
            Slider {
                Layout.fillWidth: true; Layout.preferredWidth: Theme.sp(160); Layout.maximumWidth: Theme.sp(160); implicitHeight: Theme.sp(28)
                Accessible.name: "Trackpad speed, " + valueText
                from: -1; to: 1
                value: Number(inputPage.ptr("trackpad-speed"))
                valueText: Math.round((value + 1) * 50) + "%"
                onMoved: v => { inputPage.pendingPadSpeed = v; padSpeedLater.restart(); }
            }
        }
        SettingsRow {
            label: "Trackpad acceleration"
            detail: "Adaptive feels like a MacBook trackpad"
            Segmented {
                options: [{ id: "adaptive", label: "Adaptive" }, { id: "flat", label: "Flat" }]
                current: inputPage.ptr("trackpad-accel")
                onPicked: id => inputPage.setPtr("trackpad-accel", id)
            }
        }
        SettingsRow {
            label: "Natural scrolling"
            detail: "Content moves with your fingers"
            Toggle { on: inputPage.ptr("trackpad-natural") === "on"; onToggled: inputPage.setPtr("trackpad-natural", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Scroll speed"
            Segmented {
                options: [{ id: "0.4", label: "Slow" }, { id: "0.7", label: "Normal" }, { id: "1.2", label: "Fast" }]
                current: inputPage.ptr("trackpad-scroll")
                onPicked: id => inputPage.setPtr("trackpad-scroll", id)
            }
        }
        SettingsRow {
            label: "Tap to click"
            detail: "Two fingers right-click"
            Toggle { on: inputPage.ptr("tap") === "on"; onToggled: inputPage.setPtr("tap", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Tap and drag"
            detail: "Double-tap and hold to drag"
            Toggle { on: inputPage.ptr("tap-drag") === "on"; onToggled: inputPage.setPtr("tap-drag", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Drag lock"
            detail: "Keep holding a drag briefly after lifting your finger"
            Segmented {
                options: [{ id: "off", label: "Off" }, { id: "timeout", label: "Brief" }, { id: "sticky", label: "Tap to drop" }]
                current: inputPage.ptr("drag-lock")
                onPicked: id => inputPage.setPtr("drag-lock", id)
            }
        }
        SettingsRow {
            label: "Three-finger drag"
            detail: "Drag windows and text with three fingers (replaces 3-finger swipes when set to 3)"
            Segmented {
                options: [{ id: "off", label: "Off" }, { id: "3fg", label: "3 fingers" }, { id: "4fg", label: "4 fingers" }]
                current: inputPage.ptr("drag-3fg")
                onPicked: id => inputPage.setPtr("drag-3fg", id)
            }
        }
        SettingsRow {
            label: "Palm rejection"
            detail: "Ignore accidental trackpad touches while typing"
            Toggle { on: inputPage.ptr("palm-reject") === "on"; onToggled: inputPage.setPtr("palm-reject", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Gesture typing guard"
            detail: "Pause swipe gestures right after a keypress"
            Segmented {
                options: [{ id: "0", label: "Off" }, { id: "250", label: "250 ms" }, { id: "350", label: "350 ms" }, { id: "600", label: "600 ms" }]
                current: inputPage.ptr("typing-guard")
                onPicked: id => inputPage.setPtr("typing-guard", id)
            }
        }
        SettingsRow {
            label: "Click style"
            detail: "Click anywhere with two fingers for right-click, or use bottom-right corner"
            Segmented {
                options: [{ id: "on", label: "Two-finger" }, { id: "off", label: "Corner" }]
                current: inputPage.ptr("clickfinger")
                onPicked: id => inputPage.setPtr("clickfinger", id)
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
                Accessible.name: "Mouse speed, " + valueText
                from: -1; to: 1
                value: Number(inputPage.ptr("speed"))
                valueText: Math.round((value + 1) * 50) + "%"
                onMoved: v => { inputPage.pendingMouseSpeed = v; mouseSpeedLater.restart(); }
            }
        }
        SettingsRow {
            label: "Mouse acceleration"
            Segmented {
                options: [{ id: "flat", label: "Flat" }, { id: "adaptive", label: "Adaptive" }]
                current: inputPage.ptr("accel")
                onPicked: id => inputPage.setPtr("accel", id)
            }
        }
        SettingsRow {
            label: "Natural scrolling with a mouse"
            Toggle { on: inputPage.ptr("mouse-natural") === "on"; onToggled: inputPage.setPtr("mouse-natural", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Mouse wheel speed"
            Segmented {
                options: [{ id: "0.6", label: "Slow" }, { id: "1", label: "Normal" }, { id: "1.6", label: "Fast" }]
                current: inputPage.ptr("mouse-scroll")
                onPicked: id => inputPage.setPtr("mouse-scroll", id)
            }
        }
        SettingsRow {
            label: "Wheel smoothing"
            detail: "Prevents high-resolution scroll wheels from jumping"
            Segmented {
                options: [{ id: "auto", label: "Auto" }, { id: "raw", label: "Raw" }, { id: "discrete", label: "Discrete" }]
                current: inputPage.ptr("scroll-smooth")
                onPicked: id => inputPage.setPtr("scroll-smooth", id)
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
            Toggle { on: inputPage.mouseOpt("middle-paste") === "on"; onToggled: inputPage.setMouse("middle-paste", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Thumb buttons"
            detail: "Smart keeps Back/Forward in browsers, files and editors, and steps workspaces elsewhere"
            Segmented {
                options: Catalog.THUMB_MODES.slice(0, 5)
                current: inputPage.mouseOpt("thumb")
                onPicked: id => inputPage.setMouse("thumb", id)
            }
        }
        SettingsRow {
            label: "Wheel tilt"
            detail: "Horizontal scroll tilt left and right"
            Segmented {
                options: Catalog.TILT_MODES
                current: inputPage.mouseOpt("tilt")
                onPicked: id => inputPage.setMouse("tilt", id)
            }
        }
        SettingsRow {
            label: "Drag to edge to tile"
            detail: "Drop a floating window on the left, right or top screen edge to snap-tile or maximize"
            Toggle { on: inputPage.mouseOpt("edge-tile") === "on"; onToggled: inputPage.setMouse("edge-tile", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Double-click empty gap"
            detail: "Action when double-clicking open wallpaper outside any window"
            Segmented {
                options: Catalog.GAP_CLICK_MODES
                current: inputPage.mouseOpt("gap-double-click")
                onPicked: id => inputPage.setMouse("gap-double-click", id)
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
                    current: inputPage.mouseOpt(modelData.key)
                    onPicked: id => inputPage.setMouse(modelData.key, id)
                }
            }
        }
    }

    SettingsGroup {
        title: "Keys & Mac mode"
        SettingsRow {
            key: "macKeys"
            label: "Mac key set"
            detail: "Super acts like Command for copy, paste, tabs, close and switching apps without breaking terminals"
            Toggle { on: Settings.macKeys; onToggled: Settings.set("macKeys", !Settings.macKeys) }
        }
        Repeater {
            model: Settings.macKeys ? Catalog.MAC_KEY_SUMMARY : []
            SettingsRow {
                required property var modelData
                label: modelData.text
                Row {
                    spacing: Theme.s1
                    Repeater {
                        model: modelData.keys
                        KeyCap { required property var modelData; text: modelData }
                    }
                }
            }
        }
        SettingsRow {
            label: "Starter shortcuts"
            detail: SM.STARTER.length + " everyday shortcuts shown first in the shortcuts sheet"
            Row {
                spacing: Theme.s2
                Button { height: Theme.sp(30); size: Theme.tSub; kind: "secondary"; text: "Shortcuts sheet"; onClicked: Island.open("keys", "", "pointer") }
                Button { height: Theme.sp(30); size: Theme.tSub; text: "Edit shortcuts"; onClicked: settings.goTo("shortcuts") }
            }
        }
    }
}
