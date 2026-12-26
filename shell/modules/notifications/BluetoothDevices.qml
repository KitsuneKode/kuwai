import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/bluetooth.mjs" as Bt
import "../../services/announce.mjs" as Said
import "../../services/outputs.mjs" as OutputModel

Item {
    id: bt
    property KeyGroup keyGroup: KeyGroup {}

    property var center: null
    property var stage: null
    property bool scanning: true
    readonly property var adapter: stage ? stage.adapter : BluetoothState.adapter
    readonly property var devices: stage ? stage.devices : Bluetooth.devices.values
    readonly property bool on: !!adapter && adapter.enabled
    readonly property bool wantScan: on && visible && scanning && !stage
    readonly property bool discovering: !!adapter && !!adapter.discovering
    property bool showUnnamed: false
    property string _scannerId: ""
    property var localWantConnect: ({})
    property var localErrors: ({})
    readonly property var wantConnect: stage ? localWantConnect : BluetoothState.wantConnect
    readonly property var errors: stage ? localErrors : BluetoothState.errors
    onErrorsChanged: { const at = Object.keys(errors).filter(a => errors[a]).pop(), d = at ? devices.find(x => x.address === at) : null; if (d) Announce.say(d.name + ". " + errors[at], { key: "bluetooth" }); }
    readonly property var pairingPrompt: stage ? (stage.pairingPrompt || null) : BluetoothState.pairingPrompt
    function replyPairing(accept, value) {
        if (stage) {
            if (typeof stage.replyPairing === "function") stage.replyPairing(accept, value);
            return;
        }
        BluetoothState.confirmPairing(accept, value);
    }
    function dismissPairing() {
        if (stage) {
            if (typeof stage.dismissPairing === "function") stage.dismissPairing();
            return;
        }
        BluetoothState.dismissPairing();
    }
    implicitWidth: Theme.panelS
    implicitHeight: col.implicitHeight

    function syncLease() {
        if (stage) return;
        if (!_scannerId) _scannerId = BluetoothState.allocScanner();
        BluetoothState.setScanner(_scannerId, wantScan);
    }
    function rescan() {
        if (stage) return;
        syncLease();
        BluetoothState.rescan();
    }
    onWantScanChanged: syncLease()
    Component.onCompleted: syncLease()
    Component.onDestruction: if (!stage && _scannerId) BluetoothState.setScanner(_scannerId, false)

    function label(d) { return Bt.label(d); }
    function named(d) { return Bt.named(d); }
    function matches(d) {
        if (!center || !center.query) return true;
        return center.matchesText(Bt.searchText(d));
    }
    readonly property var mine: on ? devices.filter(d => (d.paired || d.connected) && matches(d))
        .sort((x, y) => (y.connected - x.connected) || label(x).localeCompare(label(y))) : []
    readonly property var rawNearby: on ? devices.filter(d => !d.paired && !d.connected) : []
    readonly property var namedNearby: rawNearby.filter(d => named(d) && matches(d))
        .sort((x, y) => label(x).localeCompare(label(y))).slice(0, 12)
    readonly property var unnamedNearby: rawNearby.filter(d => !named(d) && matches(d))
        .sort((x, y) => label(x).localeCompare(label(y))).slice(0, 8)
    readonly property var nearby: showUnnamed ? namedNearby.concat(unnamedNearby) : namedNearby
    function busy(d) { return !!d && (d.pairing || d.state === BluetoothDeviceState.Connecting || d.state === BluetoothDeviceState.Disconnecting); }
    function setLocalError(addr, msg) {
        const next = Object.assign({}, localErrors);
        if (msg) next[addr] = msg;
        else delete next[addr];
        localErrors = next;
    }
    function setLocalWantConnect(addr, onVal) {
        const next = Object.assign({}, localWantConnect);
        if (onVal) next[addr] = true;
        else delete next[addr];
        localWantConnect = next;
    }
    function act(d) {
        if (!d || busy(d)) return;
        if (!stage) { BluetoothState.act(d); return; }
        setLocalError(d.address, "");
        if (!d.paired) {
            setLocalWantConnect(d.address, true);
            d.pair();
        } else if (d.connected) {
            setLocalWantConnect(d.address, false);
            d.disconnect();
        } else {
            setLocalWantConnect(d.address, true);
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
        : (!stage && BluetoothState.retrying) ? "Starting Bluetooth scan…"
        : unnamedNearby.length > 0 ? "No named devices found nearby."
        : "No nearby devices found. Put the device in pairing mode and rescan."

    Variants {
        model: bt.stage ? bt.devices : []
        QtObject {
            required property var modelData
            readonly property var dev: modelData
            readonly property Connections live: Connections {
                target: dev && dev.objectName !== undefined ? dev : null
                ignoreUnknownSignals: true
                function onPairedChanged() {
                    if (dev.paired && bt.localWantConnect[dev.address]) {
                        if (!/(input|keyboard|mouse|hid)/i.test(String(dev.icon || ""))) dev.trusted = true;
                        bt.setLocalError(dev.address, "");
                        if (!dev.connected) dev.connect();
                    }
                }
                function onPairingChanged() {
                    if (!dev.pairing && !dev.paired && bt.localWantConnect[dev.address]) {
                        bt.setLocalWantConnect(dev.address, false);
                        bt.setLocalError(dev.address, "Couldn't pair — put it in pairing mode");
                    }
                }
                function onConnectedChanged() {
                    if (dev.connected) {
                        bt.setLocalWantConnect(dev.address, false);
                        bt.setLocalError(dev.address, "");
                    }
                }
                function onStateChanged() {
                    if (dev.state === BluetoothDeviceState.Disconnected && !dev.pairing && dev.paired && bt.localWantConnect[dev.address]) {
                        bt.setLocalWantConnect(dev.address, false);
                        bt.setLocalError(dev.address, "Couldn't connect — check power and range");
                    }
                }
            }
        }
    }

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
            if (typeof stage !== "undefined" && stage) {
                if (typeof setLocalError === "function") setLocalError(target.address, "");
                if (typeof setLocalWantConnect === "function") setLocalWantConnect(target.address, false);
            } else if (typeof BluetoothState !== "undefined") {
                BluetoothState.clearDevice(target.address);
            }
            target.forget();
        }
    }
    ConfirmationDialog {
        id: forgetDialog
        title: bt.forgetTarget ? "Forget " + bt.label(bt.forgetTarget) + "?" : ""
        message: "You'll pair it again to connect."
        onConfirmed: bt.confirmForget()
        onRejected: bt.forgetTarget = null
    }

    component Section: Label { x: 4; size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary }
    component DeviceRow: Rectangle {
        id: row
        required property var dev
        objectName: "bt-row " + (row.dev.name || row.dev.address || "")
        width: col.width
        height: lrow.implicitHeight
        radius: Theme.r2
        color: row.activeFocus && bt.hoverRow !== row ? Theme.rowHover : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        activeFocusOnTab: true
        Keys.onDeletePressed: if (!bt.busy(row.dev)) bt.requestForget(row.dev)
        FocusRing { cornerRadius: Theme.r2 }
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
                name: {
                    const ic = String(row.dev.icon || "");
                    if (ic.indexOf("mouse") >= 0) return "mouse";
                    if (ic.indexOf("input") >= 0) return "keyboard";
                    if (ic.indexOf("phone") === 0) return "device-mobile";
                    const sound = OutputModel.soundKind((row.dev.name || "") + " " + ic);
                    if (sound) return OutputModel.deviceIcon(sound);
                    if (ic.indexOf("audio") >= 0) return "headphones";
                    return "bluetooth";
                }
                size: Theme.sp(Theme.glyphM)
                color: row.dev.connected ? Theme.accent : Theme.textSecondary
            }
            title: bt.label(row.dev)
            sub: bt.status(row.dev)
            subColor: bt.busy(row.dev) ? Theme.accent
                : bt.errors[row.dev.address] ? Theme.orange
                : row.dev.connected && row.dev.batteryAvailable && Battery.accessory(row.dev.battery).level !== "normal" ? Battery.accessoryTone(row.dev.battery) : Theme.textTertiary
            trailOpacity: (row.dev.paired || row.dev.connected) && (rowArea.containsMouse || disconnectBtn.hovered || forget.hovered || row.activeFocus || disconnectBtn.activeFocus || forget.activeFocus) ? 1 : 0
            trail: Row {
                spacing: Theme.s1
                RestMark {
                    id: disconnectBtn
                    visible: row.dev.connected && !bt.busy(row.dev)
                    anchors.verticalCenter: parent.verticalCenter
                    objectName: "bt-disconnect " + (row.dev.name || row.dev.address || "")
                    glyph: "\u{f05ad}"
                    tip: "Disconnect"
                    onClicked: bt.act(row.dev)
                }
                RestMark {
                    id: forget
                    visible: row.dev.paired && !bt.busy(row.dev)
                    anchors.verticalCenter: parent.verticalCenter
                    objectName: "bt-forget " + (row.dev.name || row.dev.address || "")
                    glyph: "\u{f0a7a}"
                    tip: "Forget this device (Delete)"
                    onClicked: bt.requestForget(row.dev)
                }
            }
        }
        Accessible.role: Accessible.Button
        Accessible.name: (bt.busy(row.dev) ? "" : row.dev.connected ? "Disconnect " : row.dev.paired ? "Connect " : "Pair ") + bt.label(row.dev)
        Accessible.description: bt.status(row.dev)
        Accessible.onPressAction: bt.act(row.dev)
    }

    Column {
        id: col
        width: parent.width
        spacing: Theme.s2

        FocusScope {
            id: pairingCard
            visible: bt.on && !!bt.pairingPrompt
            width: parent.width
            implicitHeight: pairingCol.implicitHeight + Theme.s4 * 2
            height: visible ? implicitHeight : 0
            readonly property var prompt: bt.pairingPrompt || ({})
            readonly property bool needsInput: prompt.mode === "prompt" && (prompt.kind === "pin" || prompt.kind === "passkey")
            readonly property bool isDisplay: prompt.mode === "display"
            readonly property bool isService: prompt.kind === "authorize" && !!prompt.uuid
            readonly property bool inputValid: !needsInput || (prompt.kind === "passkey" ? /^\d{1,6}$/.test(pairingInput.text.trim()) : pairingInput.text.trim().length > 0)
            readonly property int promptKey: Number(prompt.id || 0)
            Spring {
                id: cardIn
                tier: Theme.springModerate
                target: 1
                epsilon: 0.005
                Component.onCompleted: settle()
            }
            onPromptKeyChanged: {
                pairingInput.clear();
                if (visible) cardIn.replay(0.0);
                if (visible && prompt.initiated && !needsInput) primaryBtn.forceActiveFocus();
            }
            onVisibleChanged: if (visible) {
                cardIn.replay(0.0);
                if (prompt.initiated && !needsInput) primaryBtn.forceActiveFocus();
            }
            opacity: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, cardIn.value))
            transform: Translate { y: Theme.reduceMotion ? 0 : (1 - Math.max(0, Math.min(1, cardIn.value))) * Theme.s1 }
            Keys.onEscapePressed: bt.dismissPairing()
            Accessible.role: Accessible.AlertMessage
            Accessible.name: pairingTitle.text + (prompt.code ? ", code " + prompt.code : "")
            Spoken {
                live: pairingCard.visible
                text: Said.sentence([pairingTitle.text, pairingCard.prompt.code ? "Code " + String(pairingCard.prompt.code).split("").join(" ") : "", pairingCard.isDisplay ? "Type it on the device" : pairingAsk.text])
            }
            Rectangle {
                anchors.fill: parent
                radius: Theme.r2
                color: Theme.wash(2)
                border.width: 1
                border.color: Theme.edge(3)
            }
            Column {
                id: pairingCol
                x: Theme.s4; y: Theme.s4
                width: parent.width - Theme.s4 * 2
                spacing: Theme.s2
                Item {
                    width: parent.width
                    height: pairingTitle.implicitHeight
                    Label {
                        id: pairingTitle
                        width: parent.width
                        elide: Text.ElideRight
                        text: pairingCard.isService
                            ? (pairingCard.prompt.name || "Bluetooth device")
                            : "Pair with " + (pairingCard.prompt.name || "Bluetooth device")
                        size: Theme.tBody; weight: Theme.wSemibold
                    }
                    HoverHandler { id: titleHover }
                    Tip { text: pairingTitle.text; shown: titleHover.hovered && pairingTitle.truncated; below: true }
                }
                Label {
                    id: pairingAsk
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: pairingCard.prompt.kind === "confirm" ? "Same code on the device?"
                        : pairingCard.isDisplay ? (Number(pairingCard.prompt.entered || 0) > 0
                            ? "Type it on the device · " + pairingCard.prompt.entered + " of " + String(pairingCard.prompt.code || "").length
                            : "Type it on the device")
                        : pairingCard.needsInput ? "Enter the device's code"
                        : Bt.serviceCopy(pairingCard.prompt.uuid, pairingCard.prompt.name || "this device")
                    size: Theme.tSub; color: Theme.textSecondary
                }
                Label {
                    visible: !!pairingCard.prompt.code
                    text: {
                        const c = String(pairingCard.prompt.code || "");
                        return c.length === 6 ? (c.slice(0, 3) + " " + c.slice(3)) : c;
                    }
                    size: Theme.tTitle2; weight: Theme.wSemibold; tabular: true
                    color: Theme.textPrimary
                }
                Ui.Field {
                    id: pairingInput
                    visible: pairingCard.needsInput
                    width: parent.width
                    mono: true
                    placeholder: pairingCard.prompt.kind === "passkey" ? "6-digit passkey" : "Pairing PIN"
                    name: "Bluetooth pairing code"
                    maximumLength: pairingCard.prompt.kind === "passkey" ? 6 : 16
                    inputMethodHints: pairingCard.prompt.kind === "passkey" ? Qt.ImhDigitsOnly : Qt.ImhNoAutoUppercase
                    validator: pairingCard.prompt.kind === "passkey" ? passkeyVal : null
                    onAccepted: if (pairingCard.inputValid) bt.replyPairing(true, text)
                    takesEscape: true
                    onEscaped: bt.dismissPairing()
                    RegularExpressionValidator { id: passkeyVal; regularExpression: /^\d{0,6}$/ }
                }
                Row {
                    width: parent.width
                    spacing: Theme.s2
                    Ui.Button {
                        id: primaryBtn
                        visible: !pairingCard.isDisplay
                        text: pairingCard.prompt.kind === "authorize" ? "Allow" : "Pair"
                        kind: "primary"
                        enabled: pairingCard.inputValid
                        onClicked: bt.replyPairing(true, pairingInput.text)
                    }
                    Ui.Button {
                        text: pairingCard.isDisplay ? "Dismiss" : "Cancel"
                        kind: "secondary"
                        onClicked: bt.dismissPairing()
                    }
                }
            }
        }

        Ui.EmptyState {
            visible: !bt.on
            width: parent.width
            art: "no-bluetooth"
            title: !bt.adapter ? "No Bluetooth adapter" : "Bluetooth is off"
            body: !bt.adapter ? "Plug in an adapter to pair" : "Turn it on above to pair"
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
                anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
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
