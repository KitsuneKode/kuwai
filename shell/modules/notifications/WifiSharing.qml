import QtQuick
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Column {
    id: share
    required property bool open
    property var stage: null
    property string network: ""
    readonly property bool blocked: stage ? !!stage.blocked : Saver.sessionAway || Notifs.sharing || Clipboard.recSince > 0
    readonly property bool live: open && !stage
    property var info: stage?.info || null
    property string pending: stage?.pending || ""
    property string error: stage?.error || ""
    property string prompt: stage?.prompt || ""
    property string png: stage?.png || ""
    property bool received: false
    property bool refreshNeeded: false
    readonly property bool showing: open && visible && !blocked && png !== ""
    readonly property bool active: info?.hotspot === "active"
    readonly property bool busy: pending !== ""
    readonly property string message: ({
        changed: "The network changed. Refresh and try again.",
        disconnected: "Connect to Wi-Fi first.",
        unsupported: "Only personal Wi-Fi passwords can be shared.",
        secret: "The saved password isn’t available.",
        encoder: "QR codes aren’t set up on this computer.",
        busy: "A second Wi-Fi adapter must be idle.",
        unavailable: "A hotspot needs an internet connection and a second Wi-Fi adapter that supports sharing.",
        inactive: "The hotspot is already off.",
        start_failed: "Couldn’t start the hotspot. Check internet sharing and try again.",
        stop_failed: "The hotspot may still be on. Refresh to check."
    })[error] || "Wi-Fi sharing isn’t available. Check your network settings."
    readonly property string detail: {
        if (error) return message;
        if (pending === "start") return "Starting hotspot…";
        if (pending === "stop") return "Stopping hotspot…";
        if (pending === "qr") return "Preparing code…";
        if (!info) return "Checking connection…";
        if (prompt === "start") return "Share your internet with a new password. The hotspot stays on until you stop it or disconnect.";
        if (prompt === "stop") return "Devices using this hotspot will disconnect.";
        if (blocked) return "Codes are hidden while sharing or recording your screen.";
        if (showing) return "Scan to join. Anyone with this code can read the password. Hides in one minute.";
        if (active) return "Hotspot on · Show the code to connect a device.";
        if (!info.ssid) return "Connect to Wi-Fi to share a password.";
        if (!info.canShare) return "This network has no shareable personal password.";
        return [info.band, info.signal > 0 ? info.signal + "% signal" : ""].filter(Boolean).join(" · ");
    }
    width: parent ? parent.width : 0
    spacing: Theme.s2
    function clearPrivate() {
        png = "";
        prompt = "";
        if (pending === "qr") pending = "";
    }
    function back() {
        if (!png && !prompt && pending !== "qr" && (!error || !info)) return false;
        const wasPrompt = !!prompt;
        clearPrivate();
        error = "";
        const target = wasPrompt || !showCode.visible ? hotspot : showCode;
        if (target.visible) target.forceActiveFocus(Qt.TabFocusReason);
        return true;
    }
    function refresh() {
        if (!live) return;
        if (worker.running || busy) { refreshNeeded = true; return; }
        run("status");
    }
    function run(action) {
        if (!live || busy || worker.running || !["qr", "status", "start", "stop"].includes(action)) return;
        if (action === "qr" && (blocked || !visible || !info?.canShare || !info.ssid)) return;
        if (action === "start" && (blocked || prompt !== "start" || info?.hotspot !== "ready")) return;
        if (action === "stop" && (prompt !== "stop" || !active)) return;
        clearPrivate();
        error = "";
        pending = action;
        received = false;
        worker.command = ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-wifi-share", action].concat(action === "qr" ? [info.ssid] : []);
        worker.running = true;
    }
    function accept(result) {
        if (!live || !pending || received) return;
        received = true;
        if (result?.ok !== true) {
            error = result?.code || "backend";
            if (pending === "start" || pending === "stop") info = null;
            return;
        }
        if (pending === "qr") {
            if (blocked || !visible || refreshNeeded) return;
            if (result.ssid !== info?.ssid || result.hotspot !== info?.hotspot) { error = "changed"; return; }
            if (typeof result.png !== "string" || result.png.length > 131072 || !/^iVBORw0KGgo[A-Za-z0-9+/]+=*$/.test(result.png)) { error = "encoder"; return; }
            png = result.png;
        } else {
            info = { ssid: result.ssid, canShare: result.canShare, hotspot: result.hotspot, band: result.band, signal: result.signal };
        }
    }
    function finished() {
        if (pending && !received && live) error = "backend";
        pending = "";
        if (showing) showCode.forceActiveFocus(Qt.TabFocusReason);
        if (refreshNeeded) { refreshNeeded = false; Qt.callLater(refresh); }
    }
    Component.onCompleted: Qt.callLater(refresh)
    onLiveChanged: {
        if (live) Qt.callLater(refresh);
        else {
            clearPrivate();
            pending = "";
            error = "";
            info = null;
        }
    }
    onNetworkChanged: if (live && (info || busy)) { clearPrivate(); refresh(); }
    onBlockedChanged: if (blocked) clearPrivate()
    onVisibleChanged: if (!visible && !stage) clearPrivate()
    Timer { interval: 60000; running: share.showing && !share.stage; onTriggered: share.back() }
    Process {
        id: worker
        stdout: SplitParser {
            onRead: line => {
                try { share.accept(JSON.parse(line)); }
                catch (_) { share.accept(null); }
            }
        }
        onExited: share.finished()
    }

    Ui.Card {
        width: parent.width
        padding: Theme.s3
        spacing: Theme.s2
        Row {
            width: parent.width
            spacing: Theme.s2
            Icon {
                id: mark
                name: share.active ? "broadcast" : "wifi-high"
                size: Theme.sp(Theme.glyphM)
                color: share.active ? Theme.green : Theme.accent
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                width: parent.width - mark.width - retry.width - 2 * Theme.s2
                anchors.verticalCenter: parent.verticalCenter
                size: Theme.tBody
                weight: Theme.wSemibold
                text: share.prompt === "start" ? "Start hotspot?" : share.prompt === "stop" ? "Stop hotspot?"
                    : share.info?.ssid || "Wi-Fi sharing"
                elide: Text.ElideRight
                Tip { text: parent.text; shown: titleHover.hovered && parent.truncated }
                HoverHandler { id: titleHover }
            }
            Ui.Button {
                id: retry
                kind: "quiet"
                icon: "arrow-clockwise"
                label: "Refresh connection"
                enabled: !share.busy
                onClicked: share.refresh()
            }
        }
        Label {
            width: parent.width
            text: share.detail
            visible: text !== ""
            wrapMode: Text.Wrap
            size: Theme.tSub
            color: share.error ? Theme.orange : Theme.textSecondary
        }
        Image {
            visible: share.showing
            source: share.showing ? "data:image/png;base64," + share.png : ""
            width: Math.min(parent.width, Theme.sp(196), 256)
            height: width
            x: Math.round((parent.width - width) / 2)
            fillMode: Image.PreserveAspectFit
            cache: false
            smooth: false
            Accessible.role: Accessible.Graphic
            Accessible.name: "Wi-Fi join code"
        }
        Flow {
            width: parent.width
            spacing: Theme.s2
            visible: !!share.info
            enabled: !share.busy
            Ui.Button {
                id: showCode
                visible: !share.prompt && !share.blocked && !!share.info?.canShare
                text: share.showing ? "Hide code" : "Share Wi-Fi"
                icon: share.showing ? "eye-slash" : "qr-code"
                agentHidden: true
                agentSecret: true
                onClicked: share.showing ? share.back() : share.run("qr")
            }
            Ui.Button {
                id: hotspot
                visible: !share.prompt && !share.showing && (share.active || (!share.blocked && share.info?.hotspot === "ready"))
                text: share.active ? "Stop hotspot" : "Hotspot"
                icon: "broadcast"
                kind: "quiet"
                agentHidden: true
                onClicked: {
                    const state = share.info.hotspot;
                    if (state === "ready" || state === "active") {
                        share.error = "";
                        share.prompt = share.active ? "stop" : "start";
                        cancel.forceActiveFocus(Qt.TabFocusReason);
                    } else share.error = state;
                }
            }
            Ui.Button {
                id: cancel
                visible: !!share.prompt
                text: "Cancel"
                onClicked: share.back()
            }
            Ui.Button {
                visible: !!share.prompt
                agentHidden: true
                text: share.prompt === "stop" ? "Stop" : "Start"
                kind: share.prompt === "stop" ? "danger" : "primary"
                onClicked: share.run(share.prompt)
            }
        }
    }
}
