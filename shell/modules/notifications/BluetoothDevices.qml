import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Item {
    id: bt

    property var center: null
    property var stage: null
    property bool scanning: true
    readonly property var adapter: stage ? stage.adapter : Bluetooth.defaultAdapter
    readonly property var devices: stage ? stage.devices : Bluetooth.devices.values
    readonly property bool on: !!adapter && adapter.enabled
    readonly property bool wantScan: on && visible && scanning && !stage && !scanPaused
    readonly property bool discovering: !!adapter && !!adapter.discovering
    property bool scanPaused: false
    property bool showUnnamed: false
    property int retryCount: 0
    property var wantConnect: ({})
    property var errors: ({})
    implicitWidth: Theme.panelS
    implicitHeight: col.implicitHeight

    function syncScan() {
        if (stage || !adapter) return;
        if (!wantScan) {
            retryScan.stop();
            scanTimeout.stop();
            if (adapter.discovering) adapter.discovering = false;
            return;
        }
        if (!adapter.discovering) {
            adapter.discovering = true;
            if (!adapter.discovering && retryCount < 8) retryScan.restart();
        }
        if (adapter.discovering) {
            retryCount = 0;
            retryScan.stop();
            if (namedNearby.length === 0) scanTimeout.restart();
        }
    }
    function rescan() {
        if (stage || !adapter || !on) return;
        scanPaused = false;
        retryCount = 0;
        if (adapter.discovering) adapter.discovering = false;
        Qt.callLater(() => { if (bt.wantScan) bt.syncScan(); });
    }
    onWantScanChanged: {
        if (wantScan) retryCount = 0;
        syncScan();
    }
    onOnChanged: {
        scanPaused = false;
        retryCount = 0;
        if (on && wantScan) retryScan.restart();
        else syncScan();
    }
    onVisibleChanged: if (!visible) { scanPaused = false; syncScan(); }
    onDiscoveringChanged: {
        if (discovering) {
            retryCount = 0;
            retryScan.stop();
            if (wantScan && namedNearby.length === 0) scanTimeout.restart();
        } else if (wantScan && retryCount < 8) {
            retryScan.restart();
        }
    }
    Component.onCompleted: if (wantScan) syncScan()
    Component.onDestruction: {
        retryScan.stop();
        scanTimeout.stop();
        if (!stage && adapter && adapter.discovering) adapter.discovering = false;
    }
    Timer {
        id: retryScan
        interval: 700
        onTriggered: {
            if (!bt.wantScan || !bt.adapter || bt.adapter.discovering) return;
            bt.retryCount++;
            bt.adapter.discovering = true;
            if (!bt.adapter.discovering && bt.retryCount < 8) restart();
            else if (!bt.adapter.discovering) bt.scanPaused = true;
        }
    }
    Timer {
        id: scanTimeout
        interval: 15000
        onTriggered: if (bt.wantScan && bt.namedNearby.length === 0) bt.scanPaused = true
    }

    function label(d) { return d.name || d.deviceName || d.address; }
    function named(d) {
        const n = d.name || d.deviceName || "";
        if (n !== "" && !/^([0-9A-F]{2}[-:_]){5}[0-9A-F]{2}$/i.test(n)) return true;
        const ic = String(d.icon || "");
        return /(audio|headphone|headset|input|mouse|keyboard|phone|gaming|speaker|computer)/i.test(ic);
    }
    function matches(d) {
        if (!center || !center.query) return true;
        return center.matchesText(label(d) + " " + (d.address || ""));
    }
    readonly property var mine: on ? devices.filter(d => (d.paired || d.connected) && matches(d))
        .sort((x, y) => (y.connected - x.connected) || label(x).localeCompare(label(y))) : []
    readonly property var rawNearby: on ? devices.filter(d => !d.paired && !d.connected) : []
    readonly property var namedNearby: rawNearby.filter(d => named(d) && matches(d))
        .sort((x, y) => label(x).localeCompare(label(y))).slice(0, 12)
    readonly property var unnamedNearby: rawNearby.filter(d => !named(d) && matches(d))
        .sort((x, y) => label(x).localeCompare(label(y))).slice(0, 8)
    readonly property var nearby: showUnnamed ? namedNearby.concat(unnamedNearby) : namedNearby
    onNamedNearbyChanged: if (namedNearby.length > 0) scanTimeout.stop()
    function busy(d) { return d.pairing || d.state === BluetoothDeviceState.Connecting || d.state === BluetoothDeviceState.Disconnecting; }
    function setError(addr, msg) {
        const next = Object.assign({}, errors);
        if (msg) next[addr] = msg;
        else delete next[addr];
        errors = next;
    }
    function setWantConnect(addr, onVal) {
        const next = Object.assign({}, wantConnect);
        if (onVal) next[addr] = true;
        else delete next[addr];
        wantConnect = next;
    }
    function act(d) {
        if (!d || busy(d)) return;
        setError(d.address, "");
        if (!d.paired) {
            d.trusted = true;
            setWantConnect(d.address, true);
            d.pair();
        } else if (d.connected) {
            setWantConnect(d.address, false);
            d.disconnect();
        } else {
            setWantConnect(d.address, true);
            d.connect();
        }
    }
    function status(d) {
        if (d.pairing) return "Pairing…";
        if (d.state === BluetoothDeviceState.Connecting) return "Connecting…";
        if (d.state === BluetoothDeviceState.Disconnecting) return "Disconnecting…";
        if (errors[d.address]) return errors[d.address];
        if (d.connected) return "Connected" + (d.batteryAvailable ? " · " + Math.round(d.battery * 100) + "%" : "");
        return d.paired ? "Not connected" : "Select to pair";
    }
    readonly property string emptyNearbyText: !on ? ""
        : (center && center.query) ? "No match"
        : discovering ? "Looking… put the device in pairing mode."
        : retryScan.running ? "Starting Bluetooth scan…"
        : unnamedNearby.length > 0 ? "No named devices found nearby."
        : "No nearby devices found. Put the device in pairing mode and rescan."

    property var forgetTarget: null
    property Item hoverRow: null
    FluidHighlight { target: bt.hoverRow; radius: Theme.r2 }
    function requestForget(d) {
        if (!d || !d.paired) return;
        forgetTarget = d;
        forgetDialog.open();
    }
    readonly property var all: mine.concat(nearby)
    function confirmForget() {
        const target = forgetTarget;
        forgetTarget = null;
        if (target && all.indexOf(target) >= 0 && target.paired) {
            if (typeof setError === "function") setError(target.address, "");
            if (typeof setWantConnect === "function") setWantConnect(target.address, false);
            target.forget();
        }
    }
    ConfirmationDialog {
        id: forgetDialog
        title: bt.forgetTarget ? "Forget " + (bt.forgetTarget.name || "it") + "?" : ""
        message: "You'll pair it again to connect."
        onConfirmed: bt.confirmForget()
        onRejected: bt.forgetTarget = null
    }

    component Section: Label { x: 4; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
    component DeviceRow: Rectangle {
        id: row
        required property var dev
        width: col.width
        height: lrow.implicitHeight
        radius: Theme.r2
        color: row.activeFocus && bt.hoverRow !== row ? Theme.rowHover : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        activeFocusOnTab: true
        Keys.onReturnPressed: bt.act(row.dev)
        Keys.onEnterPressed: bt.act(row.dev)
        Keys.onSpacePressed: bt.act(row.dev)
        Keys.onDeletePressed: bt.requestForget(row.dev)
        Keys.onPressed: e => { if (e.key === Qt.Key_R && !(e.modifiers & Qt.ControlModifier)) { bt.rescan(); e.accepted = true; } }
        FocusRing { cornerRadius: Theme.r2 }
        Connections {
            target: row.dev
            ignoreUnknownSignals: true
            function onPairedChanged() {
                if (row.dev.paired && bt.wantConnect[row.dev.address]) {
                    bt.setError(row.dev.address, "");
                    if (!row.dev.connected) row.dev.connect();
                }
            }
            function onPairingChanged() {
                if (!row.dev.pairing && !row.dev.paired && bt.wantConnect[row.dev.address]) {
                    bt.setWantConnect(row.dev.address, false);
                    bt.setError(row.dev.address, "Couldn't pair — put it in pairing mode");
                }
            }
            function onConnectedChanged() {
                if (row.dev.connected) {
                    bt.setWantConnect(row.dev.address, false);
                    bt.setError(row.dev.address, "");
                }
            }
            function onStateChanged() {
                if (row.dev.state === BluetoothDeviceState.Disconnected && !row.dev.pairing && row.dev.paired && bt.wantConnect[row.dev.address]) {
                    bt.setWantConnect(row.dev.address, false);
                    bt.setError(row.dev.address, "Couldn't connect — check power and range");
                }
            }
        }
        MouseArea {
            id: rowArea
            onContainsMouseChanged: {
                if (containsMouse) bt.hoverRow = row;
                else if (bt.hoverRow === row) bt.hoverRow = null;
            }
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: bt.busy(row.dev) ? Qt.BusyCursor : Qt.PointingHandCursor
            onClicked: bt.act(row.dev)
        }
        ListRow {
            id: lrow
            width: parent.width
            lead: Icon {
                anchors.centerIn: parent
                name: String(row.dev.icon || "").indexOf("audio") >= 0 ? "headphones"
                    : String(row.dev.icon || "").indexOf("mouse") >= 0 ? "mouse"
                    : String(row.dev.icon || "").indexOf("input") >= 0 ? "keyboard"
                    : String(row.dev.icon || "").indexOf("phone") >= 0 ? "device-mobile" : "bluetooth"
                size: Theme.glyphM
                color: row.dev.connected ? Theme.accent : Theme.textSecondary
            }
            title: bt.label(row.dev)
            sub: bt.status(row.dev)
            subColor: bt.busy(row.dev) ? Theme.accent
                : bt.errors[row.dev.address] ? Theme.orange
                : row.dev.connected && row.dev.batteryAvailable && row.dev.battery < 0.2 ? Theme.red : Theme.textTertiary
            trailOpacity: row.dev.paired && (rowArea.containsMouse || forget.hovered || row.activeFocus) ? 1 : 0
            trail: RestMark {
                id: forget
                glyph: "\u{f0a7a}"
                tip: "Forget this device (Delete)"
                onClicked: bt.requestForget(row.dev)
            }
        }
        Accessible.role: Accessible.ListItem
        Accessible.name: bt.label(row.dev)
        Accessible.description: bt.status(row.dev)
        Accessible.onPressAction: bt.act(row.dev)
    }

    Column {
        id: col
        width: parent.width
        spacing: Theme.s2

        Ui.EmptyState {
            visible: !bt.on
            width: parent.width
            icon: "bluetooth"
            title: !bt.adapter ? "No Bluetooth adapter." : "Bluetooth is off."
            body: !bt.adapter ? "Connect a Bluetooth adapter to pair devices." : "Turn Bluetooth on above to connect or pair nearby devices."
        }
        Section { visible: bt.mine.length > 0; text: "My devices" }
        Column {
            visible: bt.mine.length > 0
            width: parent.width
            spacing: 2
            Repeater {
                model: SettledModel { source: bt.mine; comparisonMode: ObjectComparison.Identity }
                delegate: DeviceRow { required property var modelData; dev: modelData }
            }
        }
        Item {
            visible: bt.on
            width: parent.width
            height: Theme.sp(22)
            Row {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: Theme.s2
                Section { anchors.verticalCenter: parent.verticalCenter; text: "Nearby" }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: bt.discovering
                    width: 6; height: 6; radius: 3
                    color: Theme.accent
                    SequentialAnimation on opacity {
                        running: parent.visible && bt.visible && !Theme.reduceMotion
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.3; duration: Theme.breatheMs * 2; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                        NumberAnimation { to: 1; duration: Theme.breatheMs * 2; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                    }
                }
            }
            Row {
                anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                spacing: Theme.s3
                Label {
                    visible: bt.unnamedNearby.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: bt.showUnnamed ? "Hide unnamed" : "Show " + bt.unnamedNearby.length + " unnamed"
                    size: Theme.tFootnote; weight: Theme.wMedium
                    color: unnamedArea.containsMouse ? Theme.textPrimary : Theme.textTertiary
                    MouseArea { id: unnamedArea; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bt.showUnnamed = !bt.showUnnamed }
                    activeFocusOnTab: visible
                    Keys.onReturnPressed: bt.showUnnamed = !bt.showUnnamed
                    Keys.onSpacePressed: bt.showUnnamed = !bt.showUnnamed
                    Accessible.role: Accessible.Button
                    Accessible.name: bt.showUnnamed ? "Hide unnamed nearby devices" : "Show " + bt.unnamedNearby.length + " unnamed nearby devices"
                    Accessible.onPressAction: bt.showUnnamed = !bt.showUnnamed
                    FocusRing { cornerRadius: 6 }
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: bt.discovering ? "Scanning" : "Rescan"
                    size: Theme.tFootnote; weight: Theme.wSemibold
                    color: bt.discovering ? Theme.textTertiary : rescanArea.containsMouse ? Theme.textPrimary : Theme.accent
                    MouseArea { id: rescanArea; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bt.rescan() }
                    activeFocusOnTab: bt.on
                    Keys.onReturnPressed: bt.rescan()
                    Keys.onSpacePressed: bt.rescan()
                    Accessible.role: Accessible.Button
                    Accessible.name: "Rescan for nearby Bluetooth devices"
                    Accessible.onPressAction: bt.rescan()
                    FocusRing { cornerRadius: 6 }
                }
            }
        }
        Label {
            visible: bt.on && bt.nearby.length === 0
            x: 4
            width: parent.width - 8
            wrapMode: Text.Wrap
            text: bt.emptyNearbyText
            size: Theme.tSub; color: Theme.textTertiary
        }
        Column {
            visible: bt.nearby.length > 0
            width: parent.width
            spacing: 2
            Repeater {
                model: SettledModel { source: bt.nearby; comparisonMode: ObjectComparison.Identity }
                delegate: DeviceRow { required property var modelData; dev: modelData }
            }
        }
    }
}
