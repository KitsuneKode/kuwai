// The Controls tab's Wi‑Fi picker, opened from the Wi‑Fi tile's chevron:
// what's around, strongest first (the network you're on, then saved ones).
//
//   ▂▄▆ Home            🔒  Connected      (hover: Disconnect)
//   ▂▄_ Office          🔒  Saved          click: join; hover: Forget
//   ▂__ Café                               click: join
//   ▂▄▆ Neighbour       🔒                 click: asks for the password inline
//
// Scans only while open. NetworkManager does the joining (Quickshell's
// Networking); a failure shows why under the row. Esc closes the password
// field first, then the list.
import QtQuick
import Quickshell
import Quickshell.Networking
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.components.ui
import "../../services/readline.mjs" as Readline

Column {
    id: wifi

    property var forgetTarget: null
    function requestForget(target) {
        if (!target || !target.known) return;
        forgetTarget = target;
        forgetDialog.open();
    }
    function confirmForget() {
        const target = forgetTarget;
        forgetTarget = null;
        if (target && networks.indexOf(target) >= 0 && target.known) target.forget();
    }
    ConfirmationDialog {
        id: forgetDialog
        title: wifi.forgetTarget ? "Forget " + (wifi.forgetTarget.name || "it") + "?" : ""
        message: "You'll sign in again to connect."
        onConfirmed: wifi.confirmForget()
        onRejected: wifi.forgetTarget = null
    }

    required property var center
    property var device: null
    property bool open: false
    property var stage: null
    property var signIn: stage?.signIn || null
    property string editorError: ""
    onRadioChanged: if (!radio) { signIn = null; asking = null; }
    onDeviceChanged: if (!stage) signIn = null
    readonly property bool radio: stage ? stage.on !== false : Networking.wifiEnabled
    readonly property bool present: stage ? stage.adapter !== false : !!device
    readonly property var around: (stage ? stage.networks || [] : device ? device.networks.values : []).filter(n => n && n.name)
    Component.onCompleted: {
        if (!stage) return;
        scanStale = !!stage.stale;
        failed = stage.failed || {};
        asking = around.find(n => n.name === stage.asking) || null;
    }

    width: parent ? parent.width : 0
    spacing: 2

    property var asking: null                  // the network whose password is being typed
    property Item askingRow: null
    property KeyGroup keyGroup: KeyGroup {}
    property Item hoverRow: null
    onStatusChanged: if (open && status && status !== "No match") Announce.say(status, { key: "wifi", wait: Theme.stepMs })
    onFailedChanged: { const why = Object.keys(failed).filter(n => failed[n]).pop(); if (why) Announce.say(why + ". " + failed[why], { key: "wifi" }); }
    property var failed: ({})                  // network name → why it didn't join
    function back() {
        if (signIn) { signIn = null; if (askingRow) askingRow.forceActiveFocus(Qt.TabFocusReason); return true; }
        if (sharing.back()) return true;
        if (asking) { asking = null; if (askingRow) askingRow.forceActiveFocus(Qt.TabFocusReason); return true; }
        return false;
    }
    onOpenChanged: { if (!open) { asking = null; signIn = null; editorError = ""; failed = {}; } scanStale = false; }

    // States: off · scanning · none found (after 8 s, with a rescan) · no
    // match for the search · the list. "Scanning…" used to stay forever.
    readonly property int found: around.length
    property bool scanStale: false
    onFoundChanged: if (found > 0) scanStale = false
    Timer { interval: 8000; running: wifi.open && !wifi.stage && wifi.radio && wifi.found === 0 && !wifi.scanStale; onTriggered: wifi.scanStale = true }
    function rescan() {
        if (!device) return;
        scanStale = false;
        device.scannerEnabled = false;
        Qt.callLater(() => { if (wifi.device) wifi.device.scannerEnabled = true; });
    }
    readonly property bool empty: radio && present && found === 0 && scanStale
    readonly property string status: !radio ? "Wi‑Fi is off"
        : !present ? "No Wi‑Fi adapter"
        : found === 0 ? (scanStale ? "None found" : "Looking for networks…")
        : networks.length === 0 ? "No match" : ""

    Binding { target: wifi.device; property: "scannerEnabled"; value: true; when: wifi.device !== null && wifi.open }

    readonly property var networks: around
        .filter(n => center.matchesText(n.name))
        .sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (b.signalStrength - a.signalStrength))
    function secured(n) { return n.security !== WifiSecurityType.Open && n.security !== WifiSecurityType.Owe; }
    function personal(n) {
        return [WifiSecurityType.WpaPsk, WifiSecurityType.Wpa2Psk, WifiSecurityType.Sae].includes(n.security);
    }
    function advanced() {
        if (!stage && open && !editor.running) editor.running = true;
    }
    Process {
        id: editor
        command: ["sh", "-c", "if command -v nm-connection-editor >/dev/null; then exit 0; elif command -v nmtui >/dev/null; then exit 1; else exit 2; fi"]
        onExited: code => {
            if (!wifi.open) return;
            if (code !== 0 && code !== 1) { wifi.editorError = "No connection editor is installed."; return; }
            Notifs.setCenter(false, "key");
            Apps.run(code === 0 ? ["nm-connection-editor"] : [Paths.bin + "/kuwai-term", "--title", "Network settings", "--", "nmtui", "edit"]);
        }
    }
    function whyNot(reason) {
        switch (reason) {
        case ConnectionFailReason.NoSecrets: return "Check the Wi-Fi password and join again";
        case ConnectionFailReason.WifiAuthTimeout: return "The network took too long to answer";
        case ConnectionFailReason.WifiNetworkLost: return "The network went out of range";
        default: return "The network didn't let this computer in";
        }
    }
    function bars(s) { return s > 0.75 ? "wifi-high" : s > 0.5 ? "wifi-medium" : s > 0.25 ? "wifi-low" : "wifi-none"; }
    function join(n) {
        failed = Object.assign({}, failed, { [n.name]: "" });
        if (n.known || !secured(n)) { asking = null; n.connect(); }
        else if (personal(n)) asking = n;
        else {
            asking = null;
            if ([WifiSecurityType.WpaEap, WifiSecurityType.Wpa2Eap].includes(n.security))
                signIn = { network: n.name };
            else advanced();
        }
    }

    Loader {
        width: wifi.width
        active: !!wifi.signIn
        visible: active
        sourceComponent: WifiSignIn {
            network: wifi.signIn?.network || ""
            adapter: wifi.device?.name || ""
            stage: wifi.stage?.signIn || null
            onDismissed: wifi.back()
            onEdit: wifi.advanced()
        }
    }
    Label {
        width: wifi.width
        visible: !!wifi.editorError
        text: wifi.editorError
        color: Theme.orange
        size: Theme.tSub
        wrapMode: Text.Wrap
    }
    Flow {
        width: wifi.width
        visible: wifi.radio && wifi.present && !wifi.signIn && !wifi.asking
        spacing: Theme.s2
        Button { text: "Hidden network"; kind: "quiet"; onClicked: { wifi.askingRow = this; wifi.signIn = { network: "" }; } }
        Button { text: "Advanced"; kind: "quiet"; onClicked: wifi.advanced() }
    }
    WifiSharing {
        id: sharing
        visible: wifi.radio && wifi.present && !wifi.signIn && !wifi.asking && (!wifi.stage || !!wifi.stage.sharing) && !wifi.center.query
        open: wifi.open && wifi.radio && wifi.present && !wifi.signIn && !wifi.asking && !wifi.center.query
        network: wifi.around.find(n => n.connected)?.name || ""
        stage: wifi.stage ? wifi.stage.sharing || {} : null
    }

    Item {
        width: wifi.width
        visible: !wifi.signIn
        height: Theme.sp(26)
        Label { x: 4; anchors.verticalCenter: parent.verticalCenter; text: "Networks"; size: Theme.tBody; weight: Theme.wSemibold; color: Theme.textSecondary }
        Row {
            anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
            spacing: 8
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: wifi.empty ? "" : wifi.status
                size: Theme.tFootnote
                color: Theme.textTertiary
            }
        }
    }

    SkeletonRows {
        visible: !wifi.signIn && wifi.radio && wifi.present && wifi.found === 0 && !wifi.scanStale
        width: wifi.width
        count: 3
        rowH: Theme.sp(38)
        mark: Theme.sp(Theme.glyphM)
        inset: 10
        lines: [Theme.sp(120)]
    }
    EmptyState {
        visible: !wifi.signIn && wifi.empty
        width: wifi.width
        topPadding: Theme.s2
        bottomPadding: Theme.s3
        art: "offline"
        title: "No networks found"
        body: "Move closer to your router, or check that it’s on"
        actionLabel: "Search again"
        onActionTriggered: wifi.rescan()
    }
    Repeater {
        model: SettledModel { source: wifi.radio ? wifi.networks.slice(0, 12) : []; comparisonMode: ObjectComparison.Identity }

        Item {
            id: row
            required property var modelData
            readonly property var net: modelData
            visible: !wifi.signIn
            readonly property bool busy: net.stateChanging || net.state === ConnectionState.Connecting
            readonly property bool asking: wifi.asking === net
            onAskingChanged: if (asking) wifi.askingRow = row
            readonly property string why: wifi.failed[net.name] || ""
            width: wifi.width
            height: Theme.sp(38) + (asking ? Theme.sp(44) : 0) + (why ? whyLabel.height + Theme.s1 : 0)
            readonly property real textX: strength.x + strength.width + Theme.s2 + 2
            Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            clip: true

            Connections {
                target: wifi.stage ? null : row.net
                function onConnectionFailed(reason) {
                    wifi.failed = Object.assign({}, wifi.failed, { [row.net.name]: wifi.whyNot(reason) });
                    if (reason === ConnectionFailReason.NoSecrets) {
                        if (wifi.personal(row.net)) wifi.asking = row.net;
                        else wifi.failed = Object.assign({}, wifi.failed, { [row.net.name]: "Check sign-in settings in Advanced." });
                    }
                }
                function onConnectedChanged() { if (row.net.connected && wifi.asking === row.net) wifi.asking = null; }
            }

            Rectangle {
                id: band
                width: parent.width
                height: Theme.sp(38)
                radius: Theme.r2
                color: row.net.connected ? Theme.tint(Theme.accent, 0.16) : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
            HoverHandler {
                id: hover
                cursorShape: row.net.connected ? Qt.ArrowCursor : Qt.PointingHandCursor
                onHoveredChanged: {
                    if (hovered && !row.net.connected) wifi.hoverRow = band;
                    else if (wifi.hoverRow === band) wifi.hoverRow = null;
                }
            }
            TapHandler { enabled: !row.net.connected; onTapped: row.beginJoin() }
            // The keyboard reaches all of it (review 2026-11-10, finding 18):
            // Enter or Space joins, → goes to its Disconnect or Forget, and
            // Delete does the same.
            readonly property bool lit: hover.hovered || activeFocus || act.activeFocus
            activeFocusOnTab: true
            function beginJoin() { wifi.askingRow = row; wifi.join(net); }
            function secondary() { if (row.busy) return; if (row.net.connected) row.net.disconnect(); else if (row.net.known) wifi.requestForget(row.net); }
            Keys.onPressed: e => {
                if (!row.asking && (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace)) { row.secondary(); e.accepted = true; }
            }
            Accessible.role: Accessible.Button
            Accessible.name: row.net.name + (row.net.connected ? ", connected" : row.net.known ? ", saved" : "") + (wifi.secured(row.net) ? ", secured" : "")
            Accessible.description: row.net.connected ? "Delete: disconnect" : row.net.known ? "Delete: forget" : ""
            Accessible.onPressAction: if (!row.net.connected) row.beginJoin()
            FocusRing { cornerRadius: 12; gap: 0 }    // the row clips: drawn on its edge, not 3 px out

            Icon {
                id: strength
                x: 10; anchors.verticalCenter: band.verticalCenter
                name: wifi.bars(row.net.signalStrength)
                size: Theme.sp(Theme.glyphM)
                color: row.net.connected ? Theme.accent : Theme.textSecondary
            }
            Label {
                anchors { left: strength.right; leftMargin: 10; right: trail.left; rightMargin: 8; verticalCenter: band.verticalCenter }
                elide: Text.ElideRight
                text: wifi.center.highlight(row.net.name)
                textFormat: Text.StyledText
                size: Theme.tBody
                weight: row.net.connected ? Theme.wSemibold : Theme.wRegular
            }
            Row {
                id: trail
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: band.verticalCenter
                spacing: 8
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.net.state === ConnectionState.Disconnecting ? "Disconnecting…"
                        : row.busy ? "Joining…"
                        : row.net.connected ? (row.lit ? "" : "Connected")
                        : row.net.known && !row.lit ? "Saved" : ""
                    visible: text !== ""
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
                // Hover actions: leave the one you're on; forget a saved one.
                Rectangle {
                    id: act
                    visible: row.lit && !row.busy && (row.net.connected || row.net.known)
                    activeFocusOnTab: true
                    FocusRing { cornerRadius: act.radius }
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.sp(20); radius: height / 2
                    width: actLabel.implicitWidth + 14
                    color: actArea.containsMouse ? Theme.pillHover : Theme.pill
                    Label { id: actLabel; anchors.centerIn: parent; text: row.net.connected ? "Disconnect" : "Forget"; size: Theme.tFootnote; weight: Theme.wMedium }
                    MouseArea {
                        id: actArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: row.secondary()
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: (row.net.connected ? "Disconnect from " : "Forget ") + row.net.name
                    Accessible.onPressAction: row.secondary()
                }
                Icon {
                    visible: wifi.secured(row.net)
                    anchors.verticalCenter: parent.verticalCenter
                    name: "lock-simple"
                    size: Theme.sp(Theme.tFootnote)
                    color: Theme.textTertiary
                }
            }

            Label {
                id: whyLabel
                visible: row.why !== ""
                x: row.textX; y: Theme.sp(36)
                width: parent.width - x - Theme.s2
                wrapMode: Text.Wrap
                text: row.why
                size: Theme.tFootnote
                color: Theme.redText
            }

            // Password, inline under the network it's for.
            Rectangle {
                visible: row.asking
                x: row.textX
                y: Theme.sp(38) + (row.why ? whyLabel.height + Theme.s1 : 0) + 4
                width: parent.width - x - 4
                height: Theme.sp(34)
                radius: Theme.innerRadius(Theme.r2, 4)
                color: Theme.wash(2)
                border.width: 1
                border.color: psk.activeFocus ? Qt.alpha(Theme.accent, 0.6) : Theme.edge(1)
                TextInput {
                    id: psk
                    anchors { left: parent.left; right: joinBtn.left; leftMargin: 10; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    echoMode: TextInput.Password
                    passwordMaskDelay: 0
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhHiddenText | Qt.ImhNoAutoUppercase
                    selectByMouse: false
                    activeFocusOnTab: true
                    Accessible.role: Accessible.EditableText
                    Accessible.passwordEdit: true
                    Accessible.name: "Password for " + (row.net ? row.net.name : "the network")
                    color: Theme.textPrimary
                    font.family: Theme.fontText
                    font.pixelSize: Theme.sp(13)
                    renderType: Text.NativeRendering
                    clip: true
                    onVisibleChanged: { text = ""; if (visible) forceActiveFocus(); }
                    Label { visible: psk.text === ""; anchors.verticalCenter: parent.verticalCenter; text: "Wi-Fi password"; size: Theme.tBody; color: Theme.textSecondary }
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { joinBtn.join(); event.accepted = true; }
                        else Readline.handleKey(psk, event);
                    }
                }
                Rectangle {
                    id: joinBtn
                    anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    height: Theme.sp(26); radius: Theme.r1
                    width: joinLabel.implicitWidth + 20
                    color: psk.text.length >= 8 ? Theme.accentFill : Theme.pill
                    scale: joinArea.pressed ? Theme.pressScale : 1
                    Behavior on scale { NumberAnimation { duration: joinArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    function join() {
                        if (psk.text.length < 8) return;
                        row.net.connectWithPsk(psk.text);
                        wifi.asking = null;
                        wifi.center.ui.search.forceActiveFocus();
                    }
                    Label { id: joinLabel; anchors.centerIn: parent; text: "Join"; size: Theme.tSub; weight: Theme.wSemibold; color: psk.text.length >= 8 ? Theme.contrastInk(Theme.accentFill) : Theme.textPrimary }
                    MouseArea { id: joinArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: joinBtn.join() }
                    activeFocusOnTab: true
                    FocusRing { cornerRadius: joinBtn.radius }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Join " + row.net.name
                    Accessible.description: psk.text.length >= 8 ? "" : "The password needs 8 characters or more"
                    Accessible.onPressAction: joinBtn.join()
                }
            }
        }
    }

    Item {
        width: 0; height: 0
        FluidHighlight { target: wifi.hoverRow; radius: Theme.r2 }
    }
}
