import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Item {
    id: nv
    property real maxHeight: 400
    property var info: null
    property bool failed: false
    property var result: null
    property bool checking: false
    property var wanHist: []
    property var gwHist: []
    property string copied: ""
    implicitWidth: Theme.panelM
    implicitHeight: Math.min(maxHeight, col.implicitHeight)
    height: implicitHeight

    Timer { id: copyClear; interval: Theme.copiedMs; onTriggered: nv.copied = "" }
    function copyVal(label, val) {
        if (!val) return;
        Clipboard.copyText(val);
        copied = label;
        copyClear.restart();
    }
    function openSsh(host) {
        if (!host) return;
        const term = Quickshell.env("KUWAI_TERMINAL") || "kitty";
        Apps.run([term, "-e", "ssh", host]);
    }
    function toggleTailscale() {
        const up = info && info.tailscale && info.tailscale.active;
        Apps.run(["tailscale", up ? "down" : "up"]);
    }
    function rssiColor(dbm) {
        if (dbm >= -60) return Theme.green;
        if (dbm >= -72) return Theme.orange;
        return Theme.red;
    }
    function msColor(ms) {
        if (ms < 0) return Theme.textTertiary;
        if (ms < 45) return Theme.green;
        if (ms < 120) return Theme.orange;
        return Theme.red;
    }
    function barFrac(ms, maxMs) {
        if (ms <= 0) return 0.1;
        return Math.max(0.12, Math.min(1, ms / maxMs));
    }

    Process {
        id: probe
        command: [Paths.bin + "/kuwai-net-info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    nv.info = d;
                    nv.failed = false;
                    if (typeof d.wanMs === "number" && d.wanMs >= 0) {
                        const next = nv.wanHist.concat([d.wanMs]);
                        nv.wanHist = next.slice(-18);
                    }
                    if (typeof d.gatewayMs === "number" && d.gatewayMs >= 0) {
                        const nextG = nv.gwHist.concat([d.gatewayMs]);
                        nv.gwHist = nextG.slice(-18);
                    }
                } catch (e) {
                    if (!nv.info) nv.failed = true;
                }
            }
        }
        onExited: code => { if (code !== 0 && !nv.info) nv.failed = true; }
    }
    Process {
        id: diagnosis
        command: ["setpriv", "--pdeathsig", "KILL", "--", "timeout", "15", Paths.bin + "/kuwai-net-info", "--check"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { nv.result = JSON.parse(text); } catch (e) {}
            }
        }
        onExited: code => {
            nv.checking = false;
            if (code !== 0 || !nv.result) nv.result = { title: "Check interrupted", detail: "Try again when the network is ready." };
        }
    }
    TickListener {
        every: "fiveSeconds"
        running: nv.visible
        triggeredOnStart: true
        onTriggered: if (!probe.running) probe.running = true
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.implicitHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
            id: col
            width: flick.width
            spacing: Theme.s3

            Ui.Notice {
                icon: "globe"
                tone: nv.result?.offer ? Theme.orange : Theme.blue
                title: nv.checking ? "Checking GitHub…" : nv.result?.title || "Trouble reaching GitHub?"
                detail: nv.checking ? "Waiting for a reply." : nv.result?.detail || "Check the router, DNS, web and SSH connections."
                detailLines: 4
                action: nv.checking ? "" : nv.result?.offer ? "Review SSH" : nv.result ? "Check again" : "Check"
                otherAction: nv.result?.offer ? "Retry" : ""
                function check() {
                    nv.result = null;
                    nv.checking = true;
                    diagnosis.running = true;
                }
                onActed: {
                    if (nv.result?.offer)
                        Apps.run([Paths.bin + "/kuwai-term", "--hold", "--title", "Review GitHub SSH", "--", Paths.bin + "/kuwai-doctor", "--github-ssh"]);
                    else check();
                }
                onOtherActed: check()
            }

            Ui.Card {
                spacing: Theme.s2
                Item {
                    width: parent.width
                    height: Theme.sp(24)
                    Row {
                        anchors { left: parent.left; right: signalLbl.visible ? signalLbl.left : (retryNetBtn.visible ? retryNetBtn.left : parent.right); rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                        spacing: Theme.s2
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.s2; height: Theme.s2; radius: width / 2
                            color: nv.info && nv.info.online ? Theme.green : nv.failed ? Theme.orange : Theme.red
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - Theme.s2 - parent.spacing)
                            elide: Text.ElideRight
                            text: nv.failed && !nv.info ? "Couldn't read network"
                                : !nv.info ? "Checking network…"
                                : nv.info.ssid ? nv.info.ssid + " · " + nv.info.iface
                                : nv.info.iface ? nv.info.iface
                                : "Offline"
                            size: Theme.tHeadline; weight: Theme.wSemibold
                        }
                    }
                    Ui.Button {
                        id: retryNetBtn
                        visible: nv.failed && !nv.info
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        height: Theme.sp(24); size: Theme.tFootnote
                        kind: "quiet"
                        text: "Check again"; label: "Check the connection again"
                        onClicked: { nv.failed = false; if (!probe.running) probe.running = true; }
                    }
                    Label {
                        id: signalLbl
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        visible: !!nv.info && (nv.info.rssi < 0 || nv.info.speedMbps > 0)
                        text: [nv.info && nv.info.rssi < 0 ? nv.info.rssi + " dBm" : "", nv.info && nv.info.speedMbps > 0 ? nv.info.speedMbps + " Mbps" : ""].filter(x => x).join(" · ")
                        size: Theme.tFootnote; weight: Theme.wMedium; tabular: true
                        color: nv.info && nv.info.rssi < 0 ? nv.rssiColor(nv.info.rssi) : Theme.textSecondary
                    }
                }
                Row {
                    width: parent.width
                    spacing: Theme.s2
                    visible: !!nv.info
                    Ui.Button {
                        visible: !!(nv.info && nv.info.ipv4)
                        height: Theme.sp(28); size: Theme.tFootnote
                        kind: "secondary"
                        text: nv.copied === "ipv4" ? "Copied IP" : "LAN " + (nv.info ? nv.info.ipv4 : "")
                        onClicked: nv.copyVal("ipv4", nv.info.ipv4)
                    }
                    Ui.Button {
                        visible: !!(nv.info && nv.info.tailscale && nv.info.tailscale.ip)
                        height: Theme.sp(28); size: Theme.tFootnote
                        kind: "secondary"
                        text: nv.copied === "ts" ? "Copied Tailscale" : "Tailscale " + (nv.info && nv.info.tailscale ? nv.info.tailscale.ip : "")
                        onClicked: nv.copyVal("ts", nv.info.tailscale.ip)
                    }
                    Ui.Button {
                        visible: !!(nv.info && nv.info.tailscale && nv.info.tailscale.installed)
                        height: Theme.sp(28); size: Theme.tFootnote
                        kind: nv.info && nv.info.tailscale && nv.info.tailscale.active ? "secondary" : "primary"
                        text: nv.info && nv.info.tailscale && nv.info.tailscale.active ? "Disconnect Tailscale" : "Connect Tailscale"
                        onClicked: nv.toggleTailscale()
                    }
                }
                Label {
                    visible: !!(nv.info && nv.info.dns && nv.info.dns.length)
                    width: parent.width; elide: Text.ElideRight
                    text: "DNS  " + (nv.info && nv.info.dns ? nv.info.dns.join(" · ") : "")
                    size: Theme.tFootnote; tabular: true; color: Theme.textTertiary
                }
            }

            Ui.Card {
                spacing: Theme.s2
                visible: !!nv.info
                Item {
                    width: parent.width
                    height: Theme.sp(20)
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Latency"
                        size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                    }
                    Row {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: Theme.s3
                        Label {
                            text: "Gateway " + (nv.info && nv.info.gatewayMs >= 0 ? nv.info.gatewayMs + " ms" : "—")
                            size: Theme.tFootnote; tabular: true
                            color: nv.msColor(nv.info ? nv.info.gatewayMs : -1)
                        }
                        Label {
                            text: "Internet " + (nv.info && nv.info.wanMs >= 0 ? nv.info.wanMs + " ms" : "—")
                            size: Theme.tFootnote; weight: Theme.wSemibold; tabular: true
                            color: nv.msColor(nv.info ? nv.info.wanMs : -1)
                        }
                    }
                }
                Row {
                    width: parent.width
                    height: Theme.sp(36)
                    spacing: Theme.s1
                    Repeater {
                        model: 18
                        Item {
                            required property int index
                            readonly property real val: {
                                const offset = 18 - nv.wanHist.length;
                                return index >= offset ? nv.wanHist[index - offset] : -1;
                            }
                            width: (parent.width - Theme.s1 * 17) / 18
                            height: parent.height
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: parent.val >= 0 ? Math.max(Theme.s1, parent.height * nv.barFrac(parent.val, 150)) : Theme.s1
                                radius: Theme.s1 / 2
                                color: parent.val >= 0 ? nv.msColor(parent.val) : Theme.wash(1)
                                Behavior on height { NumberAnimation { duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                            }
                        }
                    }
                }
            }

            Ui.Card {
                spacing: Theme.s2
                visible: !!(nv.info && nv.info.ssh && nv.info.ssh.length)
                Label {
                    text: "SSH targets"
                    size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                }
                Flow {
                    width: parent.width
                    spacing: Theme.s2
                    Repeater {
                        model: nv.info && nv.info.ssh ? nv.info.ssh : []
                        Ui.Button {
                            required property var modelData
                            height: Theme.sp(28); size: Theme.tFootnote
                            kind: "secondary"
                            text: modelData.host
                            onClicked: nv.openSsh(modelData.host)
                        }
                    }
                }
            }
        }
    }
    ScrollFade { flickable: flick }
    ScrollHint { flickable: flick; inside: true }
}
