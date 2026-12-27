import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/dropShelf.mjs" as Shelf
import "../../services/sizes.mjs" as Sizes

Column {
    id: card
    property var job: ({})
    property var detail: ({})
    readonly property string stage: detail.state || ""
    readonly property bool busy: stage === "sending" || stage === "receiving"
    readonly property bool entry: stage === "pair" || stage === "pin"
    readonly property bool ask: stage === "allow" || stage === "ask"
    readonly property bool selected: !!job.text || !!job.paths?.length
    readonly property bool saved: stage === "done" && !!detail.path
    readonly property bool ready: stage === "choose" || stage === "empty"
    readonly property bool options: stage === "options"
    readonly property bool terminal: ["done", "refused", "failed", "battery", "requested", "forgot", "changed"].includes(stage)
    readonly property bool tools: options && !!detail.kde
    readonly property string summary: job.text ? "Text" : Shelf.title(job.paths || [])
    readonly property string title: ({
        empty: "Send to phone", choose: "Send to phone", trust: "Trust this network for one transfer?",
        pair: "Pair my phone", verify: "Check your phone’s fingerprint", scan: "Scan with the phone camera",
        ask: "Accept a file?", allow: "Share with this person?", waiting: "Waiting for your phone",
        pin: "Enter the PIN from LocalSend", sending: "Sending", receiving: "Receiving",
        refused: "Transfer declined", failed: "Transfer stopped", done: saved ? "Saved to Downloads" : "Transfer complete",
        plugins: "Paired phone features", changed: "Phone settings updated", options: "Phone controls", requested: "Request sent", battery: "Phone battery",
        forgot: "Phone forgotten", loading: "Getting ready…"
    })[stage] || ""
    readonly property string problem: ({
        setup: "Phone sharing needs two packages: python-aiohttp and qrencode.",
        network: "Join a private Wi-Fi or Ethernet network and try again.",
        shot: "Take a screenshot first.", name: "Choose a plain file name without hidden characters.",
        file: "Choose up to 20 readable files. Folders and shortcuts can’t be sent.",
        size: "Choose nonempty files up to 250 MB total or a shorter note.",
        address: "Use the phone’s address on this network. Forget the phone if its address changed.",
        folder: "Check the permissions and free space in Downloads.",
        pin: "The phone didn’t accept the PIN.", expired: "The invitation expired. Start again for a new code.",
        busy: "The phone isn’t ready. Open LocalSend and try again.",
        device: "Connect just one paired device in KDE Connect.",
        incomplete: "The transfer was interrupted. Try again from the start.",
        identity: "The phone’s certificate changed. Check the device before pairing again."
    })[detail.reason] || "Couldn’t connect. Check the phone, network and free space."
    function description() {
        if (stage === "failed") return problem;
        if (stage === "empty") return "Drop a file or text on the notch, or pick a screenshot.";
        if (stage === "choose") return summary;
        if (stage === "plugins") return detail.device + " · Changes persist in KDE Connect. Clipboard sync can share passwords.";
        if (stage === "changed") return detail.name + (detail.enabled ? " enabled" : " disabled");
        if (stage === "options") return tools ? "Choose a one-time action or manage paired phone features." : "For battery, ring, notifications, media and clipboard, install KDE Connect on both devices.";
        if (stage === "trust") {
            const purpose = ({ plugins: "Review paired phone features", clipboard: "Send the current clipboard", ring: "Ring my phone", battery: "Check phone battery", receive: "Receive one file" })[job.mode];
            const position = detail.connections > 1 ? "Network " + detail.position + " of " + detail.connections + " · " : "";
            return position + detail.network + "\n" + (purpose || (summary + " · " + Sizes.bytes(detail.total))) + "\nOnly continue on a network you trust.";
        }
        if (stage === "pair") return "Open LocalSend on your phone. Enter its local IPv4 address.";
        if (stage === "verify") return detail.ip + " · Only pair if the SHA-256 fingerprint matches.";
        if (stage === "scan") return "Use the same Wi-Fi. Check the phone browser’s SHA-256 fingerprint. Cancel if you can’t verify it.";
        if (ask) return detail.sender + " · " + detail.ip + "\n" + detail.name + " · " + Sizes.bytes(detail.total);
        if (stage === "waiting") return detail.name + " · " + Sizes.bytes(detail.total);
        if (busy) return Sizes.bytes(detail.count) + " of " + Sizes.bytes(detail.total) + " · " + Sizes.bytes(detail.speed) + "/s";
        if (stage === "battery") return detail.level + "%";
        if (saved) return detail.name;
        if (stage === "done" && job.mode === "nearby") return "Tap Save file on the phone.";
        if (stage === "refused") return "No file was transferred.";
        return "";
    }
    signal closed()
    signal kept(var paths)
    spacing: Theme.s2

    function show(paths, text) {
        job = { paths: paths, text: text };
        detail = { state: selected ? "choose" : "empty" };
    }
    function start(mode) {
        if (worker.running || !visible) return;
        submitted = false;
        job = { mode: mode, paths: job.paths || [], text: job.text || "" };
        detail = { state: "loading" };
        worker.running = true;
    }
    function answer(action) {
        if (!worker.running || !visible || submitted) return;
        submitted = true;
        worker.write(JSON.stringify({ action: action, ip: field.text.trim(), pin: field.text }) + "\n");
        field.clear();
    }
    function reset() {
        detail = {};
        job = {};
        field.clear();
        worker.running = false;
    }
    property bool submitted: false
    function update(event) {
        if (!visible || !Shelf.phoneStep(stage, event.state)) return;
        submitted = false;
        if (event.state === "kept") { kept(event.paths); return; }
        if (event.state === "choose") { show(event.paths, ""); return; }
        detail = event;
    }
    function focusFirst() {
        if (!visible) return;
        if (stage === "trust" || stage === "verify" || stage === "plugins" || saved) cancel.forceActiveFocus(Qt.TabFocusReason);
        else if (!nav.path.enter(true)) card.forceActiveFocus();
    }
    onStageChanged: if (stage) Qt.callLater(focusFirst)
    readonly property alias keys: nav
    PanelKeys { id: nav; scope: card }
    Process {
        id: worker
        command: ["setpriv", "--pdeathsig", "KILL", "--", "python3", Island.shelfHelper, "phone"]
        stdinEnabled: true
        onStarted: write(JSON.stringify(card.job) + "\n")
        stdout: SplitParser {
            onRead: line => {
                try { card.update(JSON.parse(line)); }
                catch (e) { card.update({ state: "failed" }); }
            }
        }
        onExited: Qt.callLater(() => {
            if (!worker.running && card.visible && !card.terminal && !card.options && !card.ready)
                card.update({ state: "failed" });
        })
    }
    Timer {
        interval: Theme.undoMs
        running: card.terminal && card.stage !== "failed" && !card.saved && !hover.hovered
        onTriggered: card.closed()
    }
    HoverHandler { id: hover }
    Row {
        width: parent.width
        spacing: Theme.s2
        Icon {
            id: mark
            anchors.verticalCenter: parent.verticalCenter
            name: card.stage === "done" ? "check-circle" : card.stage === "failed" ? "warning-circle" : "device-mobile"
            color: card.stage === "done" ? Theme.green : card.stage === "failed" ? Theme.orange : Theme.textSecondary
            size: Theme.sp(Theme.glyphL)
        }
        Label {
            width: parent.width - mark.width - Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.Wrap
            size: Theme.tHeadline
            weight: Theme.wSemibold
            text: card.title
        }
    }
    Row {
        width: parent.width
        spacing: Theme.s3
        visible: body.text !== "" || card.stage === "scan" || card.stage === "verify"
        Image {
            id: code
            visible: card.stage === "scan"
            source: visible ? card.detail.qr || "" : ""
            width: Theme.sp(144)
            height: width
            cache: false
            smooth: false
            fillMode: Image.PreserveAspectFit
        }
        Column {
            id: copy
            width: parent.width - (code.visible ? code.width + Theme.s3 : 0)
            spacing: Theme.s2
            Label {
                id: body
                width: parent.width
                visible: text !== ""
                text: card.description()
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                color: Theme.textSecondary
                size: Theme.tSub
                tabular: card.busy
            }
            Label {
                id: fingerprint
                width: parent.width
                visible: card.stage === "scan" || card.stage === "verify"
                text: visible ? (card.detail.fingerprint || "").match(/.{1,8}/g)?.join(" ") || "" : ""
                wrapMode: Text.Wrap
                size: Theme.tFootnote
                font.family: Theme.fontMono
            }
        }
    }
    Ui.Field {
        id: field
        width: parent.width
        visible: card.entry
        secret: card.stage === "pin"
        maximumLength: secret ? 12 : 15
        placeholder: secret ? "PIN" : "Phone IP address"
        onAccepted: if (text.length) card.answer("enter")
    }
    Ui.LevelBar {
        visible: card.busy
        width: parent.width
        value: card.busy ? card.detail.count / card.detail.total : 0
        fillColor: Theme.accent
        glide: false
        Accessible.name: card.title
    }
    Flow {
        width: parent.width
        spacing: Theme.s2
        Ui.Button { visible: card.ready && card.selected; text: "My phone"; kind: "primary"; onClicked: card.start("phone") }
        Ui.Button { visible: card.ready && card.selected; text: "Someone nearby"; onClicked: card.start("nearby") }
        Ui.Button { visible: card.ready; text: "Newest screenshot"; onClicked: card.start("shot") }
        Ui.Button { visible: card.ready; text: "Receive"; onClicked: card.start("receive") }
        Ui.Button { visible: card.ready || card.stage === "failed"; text: "Phone controls"; onClicked: card.start("options") }
        Ui.Button { visible: card.tools; text: "Paired features"; onClicked: card.start("plugins") }
        Repeater {
            model: card.stage === "plugins" ? card.detail.items : []
            Ui.Button {
                required property var modelData
                text: (modelData.enabled ? "Disable " : "Enable ") + modelData.title.toLowerCase()
                enabled: !card.submitted
                agentHidden: true
                onClicked: card.answer(modelData.key)
            }
        }
        Ui.Button { visible: card.tools; text: "Battery"; onClicked: card.start("battery") }
        Ui.Button { visible: card.tools; text: "Ring my phone"; onClicked: card.start("ring") }
        Ui.Button { visible: card.tools; text: "Send clipboard"; onClicked: card.start("clipboard") }
        Ui.Button {
            visible: card.tools && !!card.detail.settings
            text: "Manage plugins"
            onClicked: { card.closed(); Apps.run(["kdeconnect-settings"]); }
        }
        Ui.Button { visible: card.options && !!card.detail.paired; text: "Forget phone"; onClicked: card.start("forget") }
        Ui.Button { visible: card.entry; text: "Continue"; enabled: !!field.text && !card.submitted; onClicked: card.answer("enter") }
        Ui.Button {
            visible: card.stage === "trust" && card.detail.connections > 1
            text: "Next network"
            enabled: !card.submitted
            agentHidden: true
            onClicked: card.answer("next")
        }
        Ui.Button { visible: card.ask; text: "Refuse"; enabled: !card.submitted; agentHidden: true; onClicked: card.answer("refuse") }
        Ui.Button {
            visible: card.ask || card.stage === "trust" || card.stage === "verify"
            text: card.stage === "trust" ? "Trust once" : card.stage === "verify" ? "Pair" : card.stage === "allow" ? "Share" : "Accept"
            kind: "primary"
            enabled: !card.submitted
            agentHidden: true
            onClicked: card.answer(card.stage === "trust" ? "trust" : card.stage === "verify" ? "pair" : "accept")
        }
        Ui.Button {
            visible: card.saved && /\.(txt|png|jpe?g|webp|pdf)$/i.test(card.detail.name || "")
            text: "Open"
            onClicked: { Apps.open(card.detail.path); card.closed(); }
        }
        Ui.Button {
            visible: card.saved; text: "Show in folder"
            onClicked: { Apps.open(Shelf.parentDir(card.detail.path)); card.closed(); }
        }
        Ui.Button {
            visible: card.stage === "failed" || card.stage === "refused"
            text: "Start over"
            onClicked: card.start(card.job.mode)
        }
        Ui.Button {
            visible: card.stage === "failed" && card.detail.reason === "network"
            text: "Wi-Fi settings"
            onClicked: { card.closed(); Notifs.openControls("wifi"); }
        }
        Ui.Button {
            visible: card.stage === "failed" && card.selected && ["phone", "nearby"].includes(card.job.mode)
            text: "Other ways to send"
            onClicked: card.show(card.job.paths, card.job.text)
        }
        Ui.Button {
            id: cancel
            visible: !card.ask
            kind: "quiet"; text: card.terminal || card.ready || card.options ? "Done" : "Cancel"
            onClicked: card.closed()
        }
    }
}
