// Bluetooth (in the expanded island), signal bars and a battery, in the
// theme's colour (as in the reference). Each has its own tooltip — what's
// connected, the network (name, strength), the battery (charge, time left) —
// and a menu on a click (left or right). No battery, no battery. On a cable
// (or a phone tethered over USB, which is one) with no Wi-Fi up, an Ethernet
// glyph takes the bars' place.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Bluetooth
import qs.config
import qs.components
import qs.services
import "../../services/netExtras.mjs" as Net

Row {
    id: status
    spacing: 8
    // Status is white, like any status bar: the accent means "where you are"
    // (the current workspace) and nothing else. Colour here only says
    // something: green charging, amber low, red very low.
    property color tint: Theme.textPrimary

    readonly property bool hasBattery: Battery.present
    readonly property int pct: Battery.pct
    readonly property bool charging: Battery.charging
    readonly property bool onAC: Battery.charging || Battery.plugged
    readonly property var wifiDev: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property var net: wifiDev ? wifiDev.networks.values.find(n => n.connected) || null : null
    readonly property real signal: net ? net.signalStrength : 0
    readonly property string netTrouble: Net.trouble(Networking.connectivity === NetworkConnectivity.Limited ? "limited" : Networking.connectivity === NetworkConnectivity.Portal ? "portal" : "full")
    readonly property bool wired: !net && Networking.devices.values.some(d => d.type === DeviceType.Wired && d.connected)
    // The island window it sits in (rest or hover); set → click menus.
    property var bar: null
    // Bluetooth shows in the expanded island (at rest it would crowd it).
    property bool showBluetooth: false
    // The lock and login screens: Bluetooth whenever it's on.
    property bool bluetoothWhenOn: false
    // What the battery shows, if not the charge (LockCorner's plug-in sweep).
    property real shownPct: -1
    property bool batteryAside: false
    property bool overPicture: false
    readonly property bool offline: overPicture && !wired && !net
    readonly property Item batteryItem: batItem
    readonly property var bt: Bluetooth.defaultAdapter
    readonly property var btConnected: Bluetooth.devices.values.filter(d => d.connected)
    readonly property string mode: SessionState.values.mode || ""

    Item {
        id: btItem
        visible: !!status.bt && (status.showBluetooth || (status.bluetoothWhenOn && status.bt.enabled))
        width: 14; height: 14
        anchors.verticalCenter: parent.verticalCenter
        Icon {
            anchors.centerIn: parent
            // On with something connected / on / off.
            name: !status.bt || !status.bt.enabled ? "bluetooth-slash" : status.btConnected.length ? "bluetooth-connected" : "bluetooth"
            size: Theme.sp(14)
            color: status.bt && status.bt.enabled ? (status.btConnected.length ? status.tint : Qt.alpha(status.tint, 0.6)) : Qt.alpha(status.tint, 0.3)
        }
        HoverHandler { id: btHover; cursorShape: status.bar ? Qt.PointingHandCursor : Qt.ArrowCursor }
        TapHandler { enabled: !!status.bar; acceptedButtons: Qt.LeftButton | Qt.RightButton; onTapped: (p, b) => { if (b === Qt.RightButton) btMenu.open = !btMenu.open; else Notifs.openControls("bluetooth", "pointer", status.bar.screenName); } }
        Accessible.role: Accessible.ButtonMenu
        Accessible.name: !status.bt ? "Bluetooth" : !status.bt.enabled ? "Bluetooth, off"
            : status.btConnected.length ? "Bluetooth, " + status.btConnected.map(d => (d.name || d.deviceName) + (d.batteryAvailable ? " " + Math.round(d.battery * 100) + "%" : "")).join(", ")
            : "Bluetooth, nothing connected"
        Accessible.onPressAction: if (status.bar) Notifs.openControls("bluetooth", "key", status.bar.screenName)
        Tip {
            text: !status.bt ? "" : !status.bt.enabled ? "Bluetooth is off"
                : status.btConnected.length ? status.btConnected.map(d => (d.name || d.deviceName) + (d.batteryAvailable ? " · " + Math.round(d.battery * 100) + "%" : "")).join("  ·  ")
                : "Bluetooth · nothing connected"
            shown: btHover.hovered && !btMenu.open
            below: true
        }
    }
    Item {
        id: netItem
        width: status.wired || status.offline ? 14 : bars.width; height: 14
        anchors.verticalCenter: parent.verticalCenter
        Icon {
            visible: status.wired || status.offline
            anchors.centerIn: parent
            color: status.tint
            nerd: status.offline ? "wifi-slash" : "plugs-connected"
            size: Theme.sp(14)
        }
        Row {
            id: bars
            visible: !status.wired && !status.offline
            anchors.bottom: parent.bottom
            spacing: 2
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    anchors.bottom: parent.bottom
                    width: 3; radius: 1
                    height: 4 + index * 3
                    color: status.net && status.signal > index * 0.25 ? status.tint : Qt.alpha(status.tint, status.overPicture ? 0.45 : 0.25)
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                }
            }
        }
        HoverHandler { id: netHover; cursorShape: status.bar ? Qt.PointingHandCursor : Qt.ArrowCursor }
        MouseArea { enabled: !!status.bar; anchors { fill: parent; leftMargin: -status.spacing / 2; rightMargin: -status.spacing / 2; topMargin: -Math.max(0, (Theme.hitMin - parent.height) / 2); bottomMargin: -Math.max(0, (Theme.hitMin - parent.height) / 2) } acceptedButtons: status.showBluetooth ? Qt.LeftButton | Qt.RightButton : Qt.RightButton; onClicked: m => { if (m.button === Qt.RightButton) netMenu.open = !netMenu.open; else Notifs.openControls("wifi", "pointer", status.bar.screenName); } }
        Accessible.role: Accessible.ButtonMenu
        Accessible.name: status.wired ? "Network, wired" : !status.wifiDev ? "No Wi-Fi" : status.net ? "Wi-Fi, " + status.net.name + ", " + (status.netTrouble || Math.round(status.signal * 100) + "%") : "Wi-Fi, not connected"
        Accessible.onPressAction: if (status.bar) Notifs.openControls("wifi", "key", status.bar.screenName)
        Tip {
            text: status.wired ? "Wired" : !status.wifiDev ? "No Wi-Fi" : status.net ? status.net.name + " · " + (status.netTrouble || Math.round(status.signal * 100) + "%") : "Not connected"
            shown: netHover.hovered && !netMenu.open
            below: true
        }
    }
    Item {
        id: batItem
        visible: status.hasBattery
        opacity: status.batteryAside ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        anchors.verticalCenter: parent.verticalCenter
        width: batGlyph.implicitWidth; height: batGlyph.implicitHeight
        PowerGlyph {
            id: batGlyph
            anchors.verticalCenter: parent.verticalCenter
            place: "full"
            ink: status.tint
            shownPct: status.shownPct
            overPicture: status.overPicture
        }
        HoverHandler { id: batHover; cursorShape: status.bar ? Qt.PointingHandCursor : Qt.ArrowCursor }
        TapHandler { enabled: !!status.bar; acceptedButtons: status.showBluetooth ? Qt.LeftButton | Qt.RightButton : Qt.RightButton; onTapped: (p, b) => { if (b === Qt.RightButton) batMenu.open = !batMenu.open; else Notifs.openControls("", "pointer", status.bar.screenName); } }
        Accessible.role: Accessible.ButtonMenu
        Accessible.name: "Battery, " + Battery.detail
        Accessible.onPressAction: if (status.bar) Notifs.openControls("", "key", status.bar.screenName)
        Tip {
            text: Battery.detail
            shown: batHover.hovered && !batMenu.open
            below: true
        }
    }

    // ── Menus (the island's own: components/TrayMenu) ──────────────────
    component Menu: TrayMenu {
        window: status.bar
    }
    Menu {
        id: netMenu
        anchorItem: netItem
        items: {
            const dev = status.wifiDev;
            // Everything in range (the scanner runs while this is open), one
            // row per name: connected, then saved, then by strength.
            const seen = {};
            const nets = (dev ? dev.networks.values : [])
                .filter(n => n.name && !seen[n.name] && (seen[n.name] = true))
                .sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (b.signalStrength - a.signalStrength))
                .slice(0, 8);
            const secured = n => n.security !== WifiSecurityType.Open && n.security !== WifiSecurityType.Owe;
            const out = [{ text: status.net ? "Connected to " + status.net.name : Networking.wifiEnabled ? (nets.length ? "Not connected" : "Looking for networks…") : "Wi-Fi is off", enabled: false }];
            if (Networking.wifiEnabled) for (const n of nets) out.push({
                text: n.name + (n.connected ? "" : "  ·  " + Math.round(n.signalStrength * 100) + "%" + (n.known ? "  ·  saved" : secured(n) ? "  ·  locked" : "")),
                glyph: n.connected ? "check" : secured(n) && !n.known ? "lock" : "wifi-high",
                enabled: !n.connected,
                // A new locked network needs its password: Controls asks for it.
                triggered: () => { if (n.known || !secured(n)) n.connect(); else Notifs.toggleCenter("controls", "pointer", status.bar ? status.bar.screenName : ""); }
            });
            out.push({ isSeparator: true });
            out.push({ text: Networking.wifiEnabled ? "Turn Wi-Fi off" : "Turn Wi-Fi on", glyph: Networking.wifiEnabled ? "wifi-slash" : "wifi-high", triggered: () => Networking.wifiEnabled = !Networking.wifiEnabled });
            out.push({ text: "Wi-Fi settings…", glyph: "gear-six", triggered: () => Notifs.toggleCenter("controls", "pointer", status.bar ? status.bar.screenName : "") });
            return out;
        }
    }
    Binding { target: status.wifiDev; property: "scannerEnabled"; value: true; when: status.wifiDev !== null && netMenu.open }
    Menu {
        id: btMenu
        anchorItem: btItem
        items: {
            const a = status.bt;
            if (!a) return [{ text: "No Bluetooth", enabled: false }];
            const devs = Bluetooth.devices.values.filter(d => d.paired || d.connected)
                .sort((x, y) => (y.connected - x.connected) || String(x.name).localeCompare(String(y.name)));
            const out = [{ text: a.enabled ? (status.btConnected.length ? status.btConnected.length + " connected" : "Bluetooth on") : "Bluetooth is off", enabled: false }];
            if (a.enabled) for (const d of devs) out.push({
                // Connecting or disconnecting keeps the menu open (it used to
                // close under you); the row says what's happening.
                text: (d.name || d.deviceName) + (d.state === BluetoothDeviceState.Connecting ? "  ·  connecting…"
                    : d.state === BluetoothDeviceState.Disconnecting ? "  ·  disconnecting…"
                    : d.connected && d.batteryAvailable ? "  ·  " + Math.round(d.battery * 100) + "%" : d.connected ? "" : "  ·  connect"),
                glyph: d.connected ? "check" : "bluetooth",
                keepOpen: true,
                triggered: () => { if (d.connected) d.disconnect(); else d.connect(); }
            });
            out.push({ isSeparator: true });
            out.push({ text: a.enabled ? "Turn Bluetooth off" : "Turn Bluetooth on", glyph: a.enabled ? "bluetooth-x" : "bluetooth", keepOpen: true, triggered: () => a.enabled = !a.enabled });
            // Pairing and the rest in the island itself (blueman for the rare deep setting).
            out.push({ text: "Pair a device…", glyph: "gear-six", triggered: () => Island.open("bluetooth", status.bar ? status.bar.screenName : "", "pointer", "island") });
            return out;
        }
    }
    Menu {
        id: batMenu
        anchorItem: batItem
        items: {
            const modes = [["battery", "Battery saver", "battery-warning"], ["focus", "Focus", "target"], ["default", "As designed", "image"], ["glass", "Glass", "drop"], ["gaming", "Gaming", "game-controller"]];
            const out = [{ text: Battery.detail, enabled: false }, { isSeparator: true }];
            for (const m of modes) out.push({
                text: m[1], glyph: status.mode === m[0] ? "check" : m[2],
                triggered: () => Quickshell.execDetached([Paths.bin + "/kuwai", "mode", m[0]])
            });
            out.push({ isSeparator: true });
            out.push({ text: "Power…", glyph: "power", triggered: () => Island.open("power", status.bar ? status.bar.screenName : "", "pointer", "island") });
            return out;
        }
    }
}
