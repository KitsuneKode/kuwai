// The center's Controls tab (Control Center's job):
//
//   [ Wi‑Fi ] [ Bluetooth ]          toggle tiles: tap toggles; tinted when on
//   [ Focus ] [ Night Shift ]        (Apple's blue, Focus indigo, Night orange,
//   [ Caffeine ] [ Power mode ]       Caffeine yellow; Power by mode, Fn+Q's too)
//   Battery     82% · 2h 10m left · charging
//   Brightness  one slider per monitor
//   Warmth      Night Shift colour temperature
//   Bluetooth   paired devices with battery; tap to connect / disconnect
//
// Wi‑Fi: Quickshell.Networking (NetworkManager). Bluetooth: Quickshell's
// BlueZ binding. Battery / power profile: UPower. Brightness: the brightness
// controller; Night Shift: Hyprland's hyprsunset (services/Display).
// Caffeine: an idle inhibitor (services/Caffeine).
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../island" as Bar
import "../../services/sizes.mjs" as Sizes
import "../../services/bluetooth.mjs" as Bt
import "../../services/announce.mjs" as Said
import "../../services/outputs.mjs" as OutputModel

Item {
    id: view

    required property var center
    property bool hosting: true
    readonly property bool shown: hosting && center.open && center.tab === "controls"
    onShownChanged: { NetExtras.watch(shown); if (shown) PowerMode.recheck(); }
    Component.onDestruction: if (shown) NetExtras.watch(false)
    readonly property bool iwd: NetExtras.backend === "iwd"
    readonly property var vpnOn: NetExtras.vpns.filter(v => v.active)
    Binding { target: Display; property: "watching"; value: view.shown; when: view.hosting }
    function validModule(m) {
        if (m === "wifi") return wifiDevice ? m : "";
        if (m === "bluetooth") return adapter ? m : "";
        return m === "vpn" || m === "printers" || m === "caffeine" ? m : "";
    }
    onWifiDeviceChanged: if (wifiOpen && !wifiDevice) module = ""
    onAdapterChanged: if (btOpen && !adapter) module = ""
    Component.onCompleted: {
        Hyprland.refreshMonitors();
        if (shown) PowerMode.recheck();
        if (Notifs.centerModule) { module = validModule(Notifs.centerModule); Notifs.centerModule = ""; }
    }

    // The keyboard: ↓ or ⇥ from the search field enters the tiles, sliders
    // and rows (arrows go to the nearest, Space/↵ press it, a slider takes ←→);
    // Esc steps back (a password, the network list), then to the search, as
    // does typing (components/KeyPath).
    property Item searchField: null
    property var openSearch: null
    KeyPath { id: keys; scope: view; home: view.searchField; openHome: () => view.openSearch ? view.openSearch() : keys.goHome("") }
    function key(event, queryEmpty) {
        const k = event.key;
        if (k === Qt.Key_Down || k === Qt.Key_Tab) return keys.enter(true);
        if (k === Qt.Key_Backtab) return keys.enter(false);
        return false;
    }
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Escape && view.back()) { e.accepted = true; return; }
        if (keys.route(e)) e.accepted = true;
    }
    readonly property Item focusedItem: Window.activeFocusItem
    onFocusedItemChanged: if (focusedItem && keys.owns(focusedItem)) keys.reveal(focusedItem)
    function revealPresets() {
        flick.contentY = Math.max(0, Math.min(presetsSection.mapToItem(flick.contentItem, 0, 0).y, flick.contentHeight - flick.height));
    }
    function reset() { opener = null; flick.contentY = 0; module = validModule(Notifs.centerModule); Notifs.centerModule = ""; }
    Connections {
        target: Notifs
        function onCenterModuleChanged() { if (Notifs.centerModule && view.shown) { view.module = view.validModule(Notifs.centerModule); Notifs.centerModule = ""; } }
    }
    function selectFirst() {}
    property bool quietFocus: false
    function focusFirst() {
        quietFocus = true;
        const done = keys.enter(true);
        quietFocus = false;
        return done;
    }
    // Esc: the password field, then the network list, then (false) close.
    function back() {
        if (wifiOpen && wifiSlot.item?.back()) return true;
        if (module !== "") { module = ""; return true; }
        return false;
    }
    // Typing a search opens the network list, so a network can be found.
    property string module: ""
    readonly property var sink: PwState.defaultSink
    readonly property var sinkAudio: sink ? sink.audio : null
    PwObjectTracker { objects: view.sink ? [view.sink] : [] }
    readonly property bool wifiOpen: module === "wifi"
    readonly property bool btOpen: module === "bluetooth"
    function openModule(m) { module = module === m ? "" : m; }
    property bool quietSwap: false
    readonly property real swap: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, swapSpring.value))
    Spring { id: swapSpring; tier: Theme.springModerate; target: 1; epsilon: 0.005; Component.onCompleted: settle() }
    property Item opener: null
    onModuleChanged: {
        const held = view.focusedItem && keys.owns(view.focusedItem) ? view.focusedItem : null;
        if (module !== "" && held) {
            if (!opener) opener = held;
            Qt.callLater(() => { if (moduleBack.visible) moduleBack.forceActiveFocus(Qt.TabFocusReason); });
        } else if (module === "" && opener) {
            const to = opener;
            opener = null;
            if (held) Qt.callLater(() => { if (to && to.visible) to.forceActiveFocus(Qt.TabFocusReason); });
        }
        flick.contentY = 0;
        if (Theme.reduceMotion || quietSwap) { swapSpring.settle(); return; }
        swapSpring.value = Math.min(swapSpring.value, 0.4);
        swapSpring.settled = false;
    }
    readonly property string spoken: {
        if (!shown || center.query === "") return "";
        const names = [...(BluetoothState.testStage ? BluetoothState.testStage.devices : Bluetooth.devices.values).filter(d => center.matchesText(Bt.searchText(d))),
            ...(wifiDevice ? wifiDevice.networks.values.filter(n => center.matchesText(n.name)) : [])].map(d => d.name).filter(Boolean);
        return [Said.results(names.length), ...names.slice(0, 3)].join(", ");
    }
    Connections {
        target: view.center
        function onQueryChanged() {
            if (!view.shown || view.center.query === "") return;
            const bt = Bluetooth.devices.values.some(d => view.center.matchesText(Bt.searchText(d)));
            const wifi = !!view.wifiDevice && view.wifiDevice.networks.values.some(n => view.center.matchesText(n.name));
            if (view.module === "bluetooth" && (bt || !wifi)) return;
            view.quietSwap = true;
            view.module = view.validModule(bt && !wifi ? "bluetooth" : "wifi");
            view.quietSwap = false;
        }
    }

    function modelOf(name) {
        const m = Hyprland.monitors.values.find(x => x.name === name);
        const o = m && m.lastIpcObject ? m.lastIpcObject : {};
        return o.model || "";
    }

    // ── State ────────────────────────────────────────────────────────────
    property var wifiDevice: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property var wifiNetwork: wifiDevice ? wifiDevice.networks.values.find(n => n.connected) || null : null
    property var adapter: BluetoothState.testStage ? BluetoothState.testStage.adapter : Bluetooth.defaultAdapter
    readonly property var btDevices: Bluetooth.devices.values.filter(d => d.paired || d.connected)
        .sort((a, b) => (b.connected - a.connected) || a.name.localeCompare(b.name))
    readonly property var btConnected: btDevices.filter(d => d.connected)
    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: battery && battery.isLaptopBattery && battery.isPresent
    function pct(p) { return Math.round((p > 1 ? p : p * 100)); }
    function duration(s) {
        if (!(s > 0)) return "";
        const h = Math.floor(s / 3600), m = Math.round((s % 3600) / 60);
        return h ? `${h}h ${m}m` : `${m}m`;
    }
    readonly property bool profilesAvailable: PowerMode.available
    readonly property var powerLook: ({
        extreme: { icon: "rocket-launch", tone: Theme.red },
        performance: { icon: "speedometer", tone: Theme.orange },
        balanced: { icon: "scales", tone: Theme.accent },
        "power-saver": { icon: "leaf", tone: Theme.green },
        custom: { icon: "sliders", tone: Theme.accent }
    })[PowerMode.kind]
    readonly property var mic: PwState.defaultSource
    PwObjectTracker { objects: [view.mic].filter(n => n) }
    readonly property bool micMuted: mic && mic.audio ? mic.audio.muted : false


    readonly property real naturalHeight: column.implicitHeight + 8
    // More that way: the rows fade, and a thumb shows while it scrolls.
    ScrollFade { flickable: flick }
    ScrollHint { flickable: flick; inside: true }
    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        contentHeight: column.implicitHeight + 8
        boundsBehavior: Flickable.DragAndOvershootBounds

        Column {
            id: column
            width: parent.width
            spacing: 22

            // ── Toggles ──────────────────────────────────────────────────
            Grid {
                property KeyGroup keyGroup: KeyGroup {}
                width: parent.width
                columns: view.tileCols
                columnSpacing: 8
                rowSpacing: 8
                visible: view.module === ""
                opacity: view.swap
                scale: 0.985 + 0.015 * view.swap
                transformOrigin: Item.Top

                Tile {
                    visible: view.iwd || !!view.wifiDevice
                    icon: (view.iwd ? NetExtras.iwdPowered : Networking.wifiEnabled) ? "wifi-high" : "wifi-slash"
                    title: "Wi‑Fi"
                    subtitle: view.iwd ? (!NetExtras.iwdPowered ? "Off" : NetExtras.iwdNetwork || "Not connected")
                            : !Networking.wifiEnabled ? "Off" : view.wifiNetwork ? view.wifiNetwork.name : "Not connected"
                    on: view.iwd ? NetExtras.iwdPowered : Networking.wifiEnabled
                    expandable: true
                    moreText: view.iwd ? "Choose a network (iwd)" : "Show networks"
                    expanded: view.wifiOpen
                    onToggled: if (view.iwd) NetExtras.setIwdPower(!NetExtras.iwdPowered); else Networking.wifiEnabled = !Networking.wifiEnabled
                    onOpened: if (view.iwd) NetExtras.iwdPicker(); else view.openModule("wifi")
                }
                Tile {
                    visible: !!view.adapter
                    icon: view.adapter && view.adapter.enabled ? "bluetooth" : "bluetooth-x"
                    title: "Bluetooth"
                    subtitle: !(view.adapter && view.adapter.enabled) ? "Off"
                            : view.btConnected.length === 1 ? view.btConnected[0].name
                            : view.btConnected.length ? view.btConnected.length + " connected" : "On"
                    on: !!(view.adapter && view.adapter.enabled)
                    expandable: true
                    moreText: "Show devices"
                    expanded: view.btOpen
                    onToggled: if (view.adapter) view.adapter.enabled = !view.adapter.enabled
                    onOpened: view.openModule("bluetooth")
                }
                Tile {
                    visible: NetExtras.vpns.length > 0
                    icon: "shield-check"
                    title: "VPN"
                    subtitle: view.vpnOn.length ? view.vpnOn.map(v => v.name).join(", ") : "Off"
                    on: view.vpnOn.length > 0
                    expandable: true
                    moreText: "Show connections"
                    expanded: view.module === "vpn"
                    onToggled: {
                        if (view.vpnOn.length) for (const v of view.vpnOn) NetExtras.setVpn(v.uuid, false);
                        else NetExtras.setVpn(NetExtras.vpns[0].uuid, true);
                    }
                    onOpened: view.openModule("vpn")
                }
                Tile {
                    visible: NetExtras.printers.length > 0
                    icon: "printer"
                    title: "Printers"
                    subtitle: NetExtras.jobs.length ? NetExtras.jobs.length + (NetExtras.jobs.length === 1 ? " job printing" : " jobs printing")
                            : ((NetExtras.printers.find(p => p.default) || NetExtras.printers[0] || {}).name || "").replace(/_/g, " ")
                    on: NetExtras.jobs.length > 0
                    expandable: true
                    moreText: "Show printers"
                    expanded: view.module === "printers"
                    onToggled: view.openModule("printers")
                    onOpened: view.openModule("printers")
                }
                Tile {
                    icon: "moon-stars"
                    title: "Do Not Disturb"
                    subtitle: Notifs.dndNote
                    on: Notifs.dnd
                    tone: Theme.textPrimary
                    onToggled: Notifs.toggleUserDnd()
                }
                Tile {
                    icon: "sun-horizon"
                    title: "Night Shift"
                    subtitle: Display.nightHeld ? "Paused · " + Display.presetInfo(Display.preset).label : Display.nightOn ? Display.temperature + " K" : "Off"
                    on: Display.nightOn
                    tone: Theme.accent
                    onToggled: Display.toggleNight()
                }
                Tile {
                    icon: Caffeine.icon
                    title: Caffeine.on ? Caffeine.label : "Caffeine"
                    subtitle: Caffeine.holdsUnlocked ? "Lock paused · " + Caffeine.endsText
                            : Caffeine.needsPower ? "Plug in first" : Caffeine.on ? Caffeine.purpose + ", " + Caffeine.endsText : "Off"
                    on: Caffeine.on
                    tone: Theme.yellow
                    expandable: true
                    moreText: "Stay awake and duration"
                    expanded: view.module === "caffeine"
                    onToggled: Caffeine.needsPower && !Caffeine.on ? Island.openSettings("power") : Caffeine.toggle()
                    onOpened: view.openModule("caffeine")
                }
                Tile {
                    visible: !!view.mic && !!view.mic.audio
                    icon: view.micMuted ? "microphone-slash" : "microphone"
                    title: "Microphone"
                    subtitle: view.micMuted ? "Muted" : (view.mic ? OutputModel.cleanMicName(view.mic.nickname || view.mic.description || view.mic.name || "") : "None")
                    on: !view.micMuted && view.mic !== null
                    tone: Theme.green
                    onToggled: if (view.mic && view.mic.audio) view.mic.audio.muted = !view.mic.audio.muted
                }
                Tile {
                    visible: view.profilesAvailable
                    icon: view.powerLook.icon
                    title: "Power"
                    subtitle: PowerMode.label || "Balanced"
                    on: PowerMode.kind !== "balanced"
                    tone: view.powerLook.tone
                    // Tap cycles Saver → Balanced → Performance; Extreme and Custom go on to Saver.
                    onToggled: {
                        if (!view.profilesAvailable) return;
                        const names = ["power-saver", "balanced", "performance"];
                        const i = names.indexOf(PowerMode.kind);
                        PowerMode.set(names[(i + 1) % 3]);
                    }
                }
            }

            // ── A tile's module (its chevron): back, its switch, then its list ──
            Item {
                visible: view.module !== ""
                opacity: view.swap
                width: parent.width
                height: Theme.sp(40)
                Button {
                    id: moduleBack
                    anchors { left: parent.left; leftMargin: Theme.s1; verticalCenter: parent.verticalCenter }
                    kind: "quiet"
                    icon: "caret-left"
                    label: "Back to Controls"
                    onClicked: view.module = ""
                }
                Label {
                    anchors { left: moduleBack.right; leftMargin: Theme.s2; right: moduleSwitch.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: ({ wifi: "Wi‑Fi", bluetooth: "Bluetooth", vpn: "VPN", printers: "Printers", caffeine: "Keep awake" })[view.module] || ""
                    size: Theme.tHeadline
                    weight: Theme.wSemibold
                }
                Toggle {
                    id: moduleSwitch
                    visible: view.wifiOpen || view.btOpen
                    anchors { right: parent.right; rightMargin: Theme.s1; verticalCenter: parent.verticalCenter }
                    label: view.btOpen ? "Bluetooth" : "Wi‑Fi"
                    on: view.btOpen ? !!(view.adapter && view.adapter.enabled) : view.iwd ? NetExtras.iwdPowered : Networking.wifiEnabled
                    onToggled: {
                        if (view.btOpen) { if (view.adapter) view.adapter.enabled = !view.adapter.enabled; }
                        else if (view.iwd) NetExtras.setIwdPower(!NetExtras.iwdPowered);
                        else Networking.wifiEnabled = !Networking.wifiEnabled;
                    }
                }
            }
            Item {
                width: parent.width
                height: view.wifiOpen && wifiSlot.item ? wifiSlot.item.implicitHeight : 0
                visible: height > 0.5
                clip: true
                Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Later {
                    id: wifiSlot
                    wanted: view.wifiOpen
                    width: parent.width
                    opacity: view.wifiOpen ? view.swap : 0
                    sourceComponent: WifiList {
                        center: view.center
                        device: view.wifiDevice
                        open: view.wifiOpen && view.shown
                    }
                }
            }

            Column {
            width: parent.width
            spacing: 22
            visible: view.module === ""
            opacity: view.swap
            // ── Battery ──────────────────────────────────────────────────
            Rectangle {
                visible: view.hasBattery
                width: parent.width
                height: Theme.sp(52)
                radius: Theme.r3
                color: Theme.wash(1)
                border.width: 1
                border.color: Theme.edge(0)
                readonly property int level: view.hasBattery ? view.pct(view.battery.percentage) : 0
                readonly property bool charging: view.hasBattery && (view.battery.state === UPowerDeviceState.Charging || view.battery.state === UPowerDeviceState.FullyCharged)

                // Battery glyph drawn as a capsule that fills
                Item {
                    id: cell
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34; height: 16
                    Rectangle {
                        anchors.fill: parent
                        radius: 5
                        color: "transparent"
                        border.width: 1.5
                        border.color: Theme.ink(0.5)
                    }
                    Rectangle {
                        x: 3; y: 3
                        height: parent.height - 6
                        width: Math.max(2, (parent.width - 6) * parent.parent.level / 100)
                        radius: 2.5
                        color: parent.parent.charging ? Theme.green : parent.parent.level <= 20 ? Theme.red : Theme.textPrimary
                    }
                    Rectangle { x: parent.width + 1; anchors.verticalCenter: parent.verticalCenter; width: 2; height: 6; radius: 1; color: Theme.ink(0.5) }
                }
                Column {
                    anchors { left: cell.right; leftMargin: 14; verticalCenter: parent.verticalCenter }
                    spacing: 1
                    RollingNumber {
                        value: parent.parent.level
                        suffix: "%"
                        size: Theme.tCallout
                        weight: Theme.wSemibold
                    }
                    Label {
                        text: {
                            const b = view.battery;
                            if (!view.hasBattery) return "";
                            if (b.state === UPowerDeviceState.FullyCharged) return "Fully charged";
                            if (b.state === UPowerDeviceState.Charging) return "Charging" + (b.timeToFull > 0 ? " · full in " + view.duration(b.timeToFull) : "");
                            // Plugged in but not charging: held at a charge limit
                            // (pending-charge) or just topping off. Not "on battery".
                            if (!UPower.onBattery) return b.state === UPowerDeviceState.PendingCharge ? "Plugged in · holding charge" : "Plugged in";
                            return b.timeToEmpty > 0 ? view.duration(b.timeToEmpty) + " left" : "On battery";
                        }
                        size: Theme.tSub
                        color: Theme.textTertiary
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 8
                visible: !!view.sinkAudio || outputPicker.devices.length > 1
                Label { x: 4; text: "Sound"; size: Theme.tCallout; weight: Theme.wSemibold; color: Theme.textSecondary }
                Row {
                    width: parent.width
                    spacing: Theme.s2
                    visible: !!view.sinkAudio
                    Slider {
                        readonly property var outDev: AudioRoute.output ? Outputs.dev(AudioRoute.output.name) : null
                        width: parent.width - (outputSwitch.visible ? outputSwitch.width + Theme.s2 : 0)
                        from: 0; to: 1; stepSize: 0.01
                        value: view.sinkAudio ? view.sinkAudio.volume : 0
                        dim: view.sinkAudio ? view.sinkAudio.muted : false
                        icon: dim ? "speaker-none" : (outDev ? outDev.glyph : (AudioRoute.output ? Outputs.deviceIcon(AudioRoute.output.name) : "speaker-high"))
                        label: outDev ? outDev.title : (AudioRoute.summary && AudioRoute.summary.title ? AudioRoute.summary.title : (view.sink ? OutputModel.cleanDeviceName(view.sink.nickname || view.sink.description || view.sink.name) : "Output"))
                        valueText: dim ? "Muted" : Math.round(value * 100) + "%"
                        fillColor: Qt.alpha(Theme.accent, 0.3)
                        onMoved: v => { if (view.sinkAudio) view.sinkAudio.volume = Outputs.clampVolume(AudioRoute.output ? AudioRoute.output.name : "", v); }
                        onRightClicked: if (view.sinkAudio) view.sinkAudio.muted = !view.sinkAudio.muted
                    }
                    Button {
                        id: outputSwitch
                        readonly property var nextDevice: {
                            const list = outputPicker.devices;
                            if (list.length < 2) return null;
                            const idx = list.findIndex(d => d.name === Outputs.inUse);
                            return list[(idx + 1) % list.length];
                        }
                        visible: outputPicker.devices.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        kind: "secondary"
                        icon: "caret-right"
                        label: nextDevice ? "Switch sound output to " + nextDevice.title : "Sound outputs"
                        onClicked: {
                            if (nextDevice) Outputs.play(nextDevice.name);
                            else Notifs.centerTab = "sound";
                        }
                    }
                }
                Flow {
                    id: outputPicker
                    readonly property var devices: view.shown ? Outputs.rows.filter(d => d.present) : []
                    visible: devices.length > 1
                    width: parent.width
                    spacing: Theme.s1
                    Repeater {
                        model: outputPicker.devices
                        Button {
                            required property var modelData
                            readonly property bool selected: Outputs.inUse === modelData.name
                            width: Math.floor((outputPicker.width - Theme.s1) / 2)
                            kind: selected ? "primary" : "secondary"
                            icon: selected ? "check" : (modelData.icon || OutputModel.deviceIcon(modelData.form))
                            label: (selected ? "Playing on " : "Play on ") + modelData.title
                            text: modelData.title
                            elideText: true
                            size: Theme.tSub
                            onClicked: if (!selected) Outputs.play(modelData.name)
                        }
                    }
                }
            }

            // ── Brightness ───────────────────────────────────────────────
            Column {
                width: parent.width
                spacing: 8

                Item {
                    width: parent.width
                    height: Math.max(brightnessTitle.implicitHeight, rescanAll.visible ? rescanAll.height : 0)
                    Label {
                        id: brightnessTitle
                        x: Theme.s1
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Brightness"
                        size: Theme.tCallout
                        weight: Theme.wSemibold
                        color: Theme.textSecondary
                    }
                    Button {
                        id: rescanAll
                        visible: Display.outputs.some(o => !o.internal || o.error !== "")
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        height: Theme.sp(Theme.s5)
                        kind: "quiet"
                        size: Theme.tFootnote
                        icon: "arrows-clockwise"
                        busy: Display.rescanning
                        enabled: !Display.rescanning
                        text: Display.rescanning ? "Scanning…" : "Rescan"
                        label: "Find external displays again"
                        onClicked: Display.rescan()
                    }
                }
                Repeater {
                    model: Display.outputNames
                    Column {
                        id: out
                        visible: !info.internal || (!info.error && info.available !== false)
                        required property string modelData
                        readonly property var info: Display.outputMap[modelData] || ({ name: modelData, value: 0, internal: false, error: "" })
                        width: column.width
                        spacing: 4
                        Slider {
                            width: parent.width
                            from: 0; to: 100; stepSize: 1
                            visible: out.info.available !== false && !out.info.error
                            value: out.info.value
                            icon: out.info.internal ? "laptop" : "monitor"
                            label: out.info.internal ? "Built-in Display" : (view.modelOf(out.info.name) || out.info.name)
                            valueText: Math.round(out.info.value) + "%"
                            fillColor: Theme.wash(4)
                            onMoved: v => Display.setBrightness(out.info.name, v)
                        }
                        Item {
                            visible: out.info.error !== ""
                            x: Theme.s1
                            width: parent.width - Theme.s2
                            height: Math.max(errorText.implicitHeight, retry.visible ? retry.height : 0)
                            Label {
                                id: errorText
                                anchors { left: parent.left; right: retry.visible ? retry.left : parent.right; rightMargin: retry.visible ? Theme.s2 : 0; verticalCenter: parent.verticalCenter }
                                wrapMode: Text.Wrap
                                text: {
                                    const raw = String(out.info.error || "");
                                    if (!raw) return "";
                                    if (/permission|denied|access/i.test(raw)) return "Brightness control isn't allowed for this display";
                                    if (/ddc|i2c|vcp|timeout/i.test(raw)) return "Monitor didn't answer brightness control";
                                    return "Brightness control unavailable";
                                }
                                size: Theme.tFootnote
                                color: Theme.caution
                            }
                            Button {
                                id: retry
                                visible: !out.info.internal
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                height: Theme.sp(Theme.s5)
                                kind: "quiet"
                                size: Theme.tFootnote
                                enabled: !Display.rescanning
                                busy: Display.rescanning
                                text: Display.rescanning ? "Scanning…" : "Scan again"
                                label: "Scan again for " + (view.modelOf(out.info.name) || out.info.name)
                                onClicked: Display.rescan()
                            }
                        }
                    }
                }
                Skeleton {
                    visible: Display.outputs.length === 0 && !Display.outputsRead
                    width: parent.width; height: 36; radius: Theme.r2
                }
                Label {
                    visible: Display.outputs.length === 0 && Display.outputsRead
                    x: 4
                    width: parent.width - 8
                    wrapMode: Text.Wrap
                    text: "Set on each screen"
                    size: Theme.tSub
                    color: Theme.textTertiary
                }
                Slider {
                    width: parent.width
                    from: 6500; to: 2500; stepSize: 100
                    value: Display.temperature
                    enabled: !Display.nightHeld
                    dim: Display.nightHeld
                    icon: "sun"
                    label: "Warmth"
                    valueText: Display.nightHeld ? "Held" : (Display.nightOn ? Display.temperature + " K" : "Off")
                    fillColor: Qt.alpha(Theme.orange, 0.28 + 0.4 * Math.max(0, (6500 - Display.temperature) / 4000))
                    onMoved: v => Display.setTemperature(v)
                }
                Slider {
                    width: parent.width
                    from: 100; to: 55; stepSize: 1
                    value: Display.gamma
                    enabled: !Display.dimHeld
                    dim: Display.dimHeld
                    icon: "moon"
                    label: "Dim"
                    valueText: Display.dimLabel
                    onMoved: v => Display.setDim(v)
                    Accessible.description: "Dims below the backlight, never under 55 percent"
                }
            }

            // ── Display preset (kuwai.display) ───────────────────────────
            // What the screens are for right now. The line under it says what
            // the preset does, and the rows are Hyprland's own readback.
            Column {
                id: presetsSection
                width: parent.width
                spacing: 8

                Label { x: 4; text: "Display"; size: Theme.tCallout; weight: Theme.wSemibold; color: Theme.textSecondary }
                Segmented {
                    width: parent.width
                    label: "Display preset"
                    options: Display.topPresets
                    current: Display.creator ? "accurate" : Display.preset
                    onPicked: id => Display.pickTop(id)
                }
                Later {
                    wanted: Display.creator
                    visible: wanted
                    width: parent.width
                    sourceComponent: Segmented {
                        label: "Accurate workflow"
                        options: Display.creatorPresets
                        current: Display.preset
                        onPicked: id => Display.setPreset(id)
                    }
                }
                Label {
                    visible: Display.requestedPreset !== "" || Display.presetError !== ""
                    width: parent.width - 8
                    x: 4
                    wrapMode: Text.WordWrap
                    text: Display.presetError || "Applying " + Display.presetInfo(Display.requestedPreset).label + "…"
                    color: Display.presetError ? Theme.orange : Theme.textSecondary
                    size: Theme.tSub
                }
                Label {
                    x: 4
                    width: parent.width - 8
                    wrapMode: Text.WordWrap
                    text: Display.presetInfo(Display.preset).about
                        + (Display.auto !== "" && Display.choice === "everyday"
                           ? "\nAutomatic" + (Display.autoWhy ? " · " + Display.autoWhy + (Display.auto === "accurate" ? " is open" : "") : "")
                             + " · Everyday to override"
                           : "")
                        + (Display.profileNote !== "" ? "\n" + Display.profileNote : "")
                    size: Theme.tSub
                    color: Theme.textTertiary
                }
                Repeater {
                    model: Display.screenConfigs
                    Column {
                        id: sig
                        required property var modelData
                        readonly property var signalInfo: Display.screens[modelData.name]
                        readonly property bool preview: Display.previewScreen === modelData.name
                        readonly property bool chosen: preview || !!modelData.hdr
                        readonly property bool capable: ["supported", "configured"].includes(modelData.hdrSupport)
                        width: parent.width
                        spacing: Theme.s1
                        Row {
                            width: parent.width
                            spacing: Theme.s2
                            Column {
                                width: parent.width - hdrSwitch.width - parent.spacing
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.s1
                                Label {
                                    width: parent.width
                                    text: sig.modelData.name + (sig.signalInfo ? "  ·  " + sig.signalInfo.hz + " Hz  ·  " + sig.signalInfo.depth + "-bit" + (sig.signalInfo.vrr ? "  ·  VRR" : "") : "")
                                    size: Theme.tBody
                                    wrapMode: Text.Wrap
                                    weight: Theme.wMedium
                                }
                                Label {
                                    width: parent.width
                                    text: Display.hdrDetail(sig.modelData)
                                    size: Theme.tSub
                                    wrapMode: Text.Wrap
                                    color: Theme.textSecondary
                                }
                            }
                            Toggle {
                                id: hdrSwitch
                                anchors.verticalCenter: parent.verticalCenter
                                label: "HDR on " + sig.modelData.name
                                on: sig.chosen
                                enabled: !Display.hdrHeld && !Display.hdrPending && (sig.chosen || (sig.capable && !Display.hdrChoice))
                                onToggled: Display.setHdr(!sig.chosen, sig.modelData.name)
                            }
                        }
                        Row {
                            visible: sig.preview
                            spacing: Theme.s2
                            Button { text: "Keep HDR"; primary: true; enabled: Display.hdrSeconds > 0 && !!Display.hdrOn[sig.modelData.name]; onClicked: Display.keepHdr() }
                            Button { text: "Revert · " + Display.hdrSeconds + " s"; onClicked: Display.setHdr(false) }
                        }
                    }
                }
                Label {
                    visible: Display.hdrActive && (Display.nightOn || Display.dimOn)
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "Turn off Night Shift and Dim to judge HDR brightness."
                    color: Theme.textSecondary
                    size: Theme.tSub
                }
                Label {
                    visible: !!Display.hdrError || Display.hdrPending
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: Display.hdrError || (Display.hdrRequested ? "Turning HDR on…" : "Returning to SDR…")
                    color: Display.hdrError ? Theme.orange : Theme.textSecondary
                    size: Theme.tSub
                }
                Button {
                    visible: Display.hdrActive && !Display.hdrPreview && !Display.screenConfigs.some(o => o.hdr)
                    text: "Clear saved HDR choice"
                    onClicked: Display.setHdr(false)
                }
            }

            Column {
                visible: tray.count > 0
                width: parent.width
                spacing: Theme.s2
                Label { text: "System tray"; size: Theme.tCallout; weight: Theme.wSemibold; color: Theme.textSecondary }
                Bar.TrayRow {
                    id: tray
                    window: view.Window.window
                    width: parent.width
                    iconSize: Theme.s5
                    targetSize: Math.max(Theme.controlMin, Theme.hitMin + Theme.s2)
                    spacing: Theme.s2
                }
            }
            }
            Later {
                wanted: view.module === "vpn"
                visible: wanted
                width: parent.width
                opacity: view.swap
                sourceComponent: SettingsGroup {
                    Repeater {
                        model: NetExtras.vpns
                        SettingsRow {
                            required property var modelData
                            label: modelData.name
                            detail: modelData.kind + (modelData.active ? " · connected" : "")
                            Toggle { on: modelData.active; label: modelData.name; onToggled: NetExtras.setVpn(modelData.uuid, !modelData.active) }
                        }
                    }
                }
            }
            Later {
                wanted: view.module === "caffeine"
                visible: wanted
                width: parent.width
                opacity: view.swap
                sourceComponent: SettingsGroup {
                    SettingsRow {
                        label: "Caffeine"
                        detail: Caffeine.mode === "normal" ? Caffeine.purpose + ", " + Caffeine.endsText : "No sleep · Automatic lock still applies"
                        Toggle { on: Caffeine.mode === "normal"; label: "Caffeine"; onToggled: { if (Caffeine.mode === "normal") Caffeine.stop(); else Caffeine.start(Settings.caffeineFor); } }
                    }
                    SettingsRow {
                        label: "Stay awake"
                        detail: Caffeine.stayAwake ? "Automatic lock paused · " + Caffeine.endsText : "Screen on and unlocked · Automatic lock paused"
                        Segmented {
                            options: [{ id: "off", label: "Off" }, { id: "hour", label: "1 hour" }, { id: "until", label: "Until off" }]
                            current: !Caffeine.stayAwake ? "off" : Caffeine.until > 0 ? "hour" : "until"
                            onPicked: id => Caffeine.stay(id)
                        }
                    }
                    SettingsRow {
                        label: "Presentation"
                        detail: Caffeine.presenting ? "Lock paused, notifications held · " + Caffeine.endsText : "Stay awake and hold notifications for one hour"
                        Button {
                            height: Theme.sp(30); size: Theme.tSub
                            text: Caffeine.presenting ? "End" : "Present"
                            onClicked: { if (Caffeine.presenting) Caffeine.stop(); else Caffeine.present("hour"); }
                        }
                    }
                }
            }
            Later {
                wanted: view.module === "printers"
                visible: wanted
                width: parent.width
                opacity: view.swap
                sourceComponent: Column {
                    spacing: Theme.s2
                    SettingsGroup {
                        Repeater {
                            model: NetExtras.printers
                            SettingsRow {
                                required property var modelData
                                label: modelData.name.replace(/_/g, " ")
                                detail: (modelData.default ? "Default · " : "") + (modelData.state === "disabled" ? "Paused" : modelData.state === "printing" ? "Printing" : "Ready")
                                Button {
                                    visible: !modelData.default
                                    height: Theme.sp(30); size: Theme.tSub
                                    text: "Make default"
                                    onClicked: NetExtras.setDefaultPrinter(modelData.name)
                                }
                            }
                        }
                    }
                    SettingsGroup {
                        visible: NetExtras.jobs.length > 0
                        title: "Waiting to print"
                        Repeater {
                            model: NetExtras.jobs
                            SettingsRow {
                                required property var modelData
                                label: modelData.id
                                detail: modelData.printer.replace(/_/g, " ") + " · " + Sizes.bytes(modelData.bytes)
                                Button { height: Theme.sp(30); size: Theme.tSub; text: "Cancel"; onClicked: NetExtras.cancelJob(modelData.id) }
                            }
                        }
                    }
                }
            }
            Later {
                wanted: view.btOpen
                visible: wanted
                width: parent.width
                opacity: view.swap
                sourceComponent: BluetoothDevices {
                    stage: BluetoothState.testStage
                    center: view.center
                    scanning: view.shown && view.btOpen
                }
            }
        }
    }

    // A Control Center tile (components/ui/ControlTile): two to a row, one at large text.
    readonly property int tileCols: Theme.textScale >= 1.5 ? 1 : 2
    component Tile: ControlTile {
        id: t
        width: (view.width - 8 * (view.tileCols - 1)) / view.tileCols
        onTip: (shown, text) => { if (!(shown && view.quietFocus)) view.center.tip(t, shown, text); }
    }
}
