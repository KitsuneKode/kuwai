import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/dropShelf.mjs" as Shelf
import "../../services/links.mjs" as Links
import "../../services/sizes.mjs" as Sizes

Column {
    id: card
    property var job: PhoneTransfer.job
    property var detail: PhoneTransfer.detail
    readonly property string stage: detail.state || ""
    readonly property bool busy: stage === "sending" || stage === "receiving"
    readonly property bool entry: stage === "pair" || stage === "pin"
    readonly property bool ask: stage === "allow" || stage === "ask"
    readonly property bool selected: !!job.text || !!job.paths?.length
    readonly property bool saved: stage === "done" && !!detail.path
    readonly property bool received: stage === "done" && !!detail.text
    readonly property bool link: received && /^https?:\/\//i.test(detail.text) && Links.safeLink(detail.text)
    readonly property bool ready: stage === "choose" || stage === "empty"
    readonly property bool options: stage === "options"
    readonly property bool terminal: ["done", "refused", "failed", "battery", "requested", "forgot", "changed"].includes(stage)
    property var managing: null
    readonly property bool tools: options && !managing && !!detail.kde
    readonly property string summary: job.text ? "Text" : Shelf.title(job.paths || [])
    readonly property string title: ({
        trusted: "Connecting…", selected: "Screenshot selected", empty: "Send to phone", choose: "Send to phone", trust: "Trust this network?", listening: "Ready for LocalSend",
        picker: "Choose a phone", finding: "Finding your phone…", pair: "Pair my phone", verify: "Check your phone’s fingerprint", scan: "Scan with the phone camera",
        ask: "Accept this transfer?", allow: "Share with this person?", waiting: "Waiting for your phone",
        pin: "Enter the PIN from LocalSend", sending: "Sending", receiving: "Receiving",
        refused: "Transfer declined", failed: "Transfer stopped", done: received ? link ? "Link received" : "Text received" : saved ? "Saved to Downloads" : "Sent",
        plugins: "Paired phone features", changed: "Phone settings updated", options: managing?.name || "Phone controls", requested: "Request sent", battery: "Phone battery",
        forgot: "Phone forgotten", loading: "Getting ready…"
    })[stage] || ""
    readonly property string problem: ({
        setup: "Install the phone sharing packages listed in Help.",
        port: "Close LocalSend on this computer, then start receiving again.",
        checksum: "The file didn’t match. Ask the sender to send it again.",
        network: "Join a private Wi-Fi or Ethernet network and try again.",
        shot: "Take a screenshot first.", name: "Choose a plain file name without hidden characters.",
        file: "Choose up to 200 readable files. Folders and shortcuts can’t be sent.",
        size: "Choose nonempty files or a shorter note.",
        text: "Choose plain text without hidden characters or a password marker.",
        space: "Free up space in Downloads and try again.",
        full: "Forget a phone before adding another.",
        duplicate: "That phone or name is already paired.",
        address: "Check the address in LocalSend on this network.",
        folder: "Check the permissions and free space in Downloads.",
        pin: "The phone didn’t accept the PIN.", expired: "The invitation expired. Start again for a new code.",
        busy: "The phone isn’t ready. Open LocalSend and try again.",
        device: "Connect just one paired device in KDE Connect.",
        incomplete: "The transfer was interrupted. Try again from the start.",
        identity: "No matching phone found. Open LocalSend and check the network."
    })[detail.reason] || "Couldn’t connect. Check the phone, network and free space."
    function description() {
        if (stage === "failed") return problem;
        if (stage === "empty") return "Drop a file or text on the notch, or pick a screenshot.";
        if (stage === "choose") return summary;
        if (stage === "plugins") return detail.device + " · Changes persist in KDE Connect. Clipboard sync can share passwords.";
        if (stage === "changed" && job.mode === "add") return detail.name + " paired";
        if (stage === "changed") return detail.name + (detail.enabled ? " enabled" : " disabled");
        if (stage === "picker") return job.mode === "paste" ? "Clipboard text" : summary;
        if (stage === "options" && managing) return managing.auto ? "Files are accepted automatically." : "Ask before accepting files.";
        if (stage === "options") return tools ? "Choose a one-time action or manage paired phone features." : "For battery, ring, notifications, media and clipboard, install KDE Connect on both devices.";
        if (stage === "trust") {
            const purpose = ({ add: "Pair another phone", paste: "Send clipboard text", plugins: "Review paired phone features", clipboard: "Send the current clipboard", ring: "Ring my phone", battery: "Check phone battery", receive: "Receive for ten minutes", browser: "Receive in a browser" })[job.mode];
            const position = detail.connections > 1 ? "Network " + detail.position + " of " + detail.connections + " · " : "";
            return position + detail.network + "\n" + (purpose || (summary + " · " + Sizes.bytes(detail.total))) + "\nOnly continue on a network you trust.";
        }
        if (stage === "listening") return "Choose kuwai in LocalSend · " + detail.minutes + " min left\n" + detail.ip + (detail.firewall ? " · Check your firewall. Allow TCP and UDP port 53317 on this network." : " · If missing, allow TCP and UDP port 53317 on this network.");
        if (stage === "finding") return "Keep LocalSend open while the certificate is checked.";
        if (stage === "pair") return "Open LocalSend on your phone. Enter its local IPv4 address.";
        if (stage === "verify") return detail.ip + " · Only pair if the SHA-256 fingerprint matches.";
        if (stage === "scan") return "Use the same Wi-Fi. Check the phone browser’s SHA-256 fingerprint. Cancel if you can’t verify it.";
        if (ask) return detail.sender + (detail.paired === false ? " · Unpaired" : "") + " · " + detail.ip + "\n"
            + (detail.countFiles === 1 && !detail.message ? "1 file · " : "") + detail.name + " · " + Sizes.bytes(detail.total);
        if (stage === "waiting") return detail.name + " · " + Sizes.bytes(detail.total);
        if (busy) return Sizes.bytes(detail.count) + " of " + Sizes.bytes(detail.total) + " · " + Sizes.bytes(detail.speed) + "/s";
        if (stage === "battery") return detail.level + "%";
        if (received) return detail.text;
        if (saved) return detail.name;
        if (stage === "done" && job.mode === "nearby") return "Tap Save file on the phone.";
        if (stage === "refused") return "No file was transferred.";
        return "";
    }
    signal closed()
    signal kept(var paths)
    spacing: Theme.s2

    readonly property bool submitted: PhoneTransfer.submitted
    function show(paths, text) { PhoneTransfer.show(paths, text); }
    function start(mode, target) { if (visible) PhoneTransfer.start(mode, target); }
    function answer(action) {
        if (!visible) return;
        PhoneTransfer.answer(action, field.text);
        field.clear();
    }
    Connections {
        target: PhoneTransfer
        function onKept(paths) { if (card.visible) card.kept(paths); }
    }
    Component.onCompleted: Qt.callLater(focusFirst)
    function focusFirst() {
        if (!visible) return;
        if (stage === "trust" || stage === "verify" || stage === "plugins" || saved) cancel.forceActiveFocus(Qt.TabFocusReason);
        else if (!nav.path.enter(true)) card.forceActiveFocus();
    }
    onStageChanged: if (stage) Qt.callLater(focusFirst)
    readonly property alias keys: nav
    PanelKeys { id: nav; scope: card }
    Timer {
        interval: Theme.undoMs
        running: card.terminal && card.stage !== "failed" && !card.saved && !card.received && !hover.hovered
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
                maximumLineCount: card.received ? 5 : 8
                elide: Text.ElideRight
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
        visible: card.entry || card.stage === "verify"
        agentHidden: true
        secret: card.stage === "pin"
        maximumLength: secret ? 12 : card.stage === "verify" ? 18 : 15
        placeholder: card.stage === "verify" ? "Phone name" : secret ? "PIN" : "Phone IP address"
        onAccepted: if (card.entry && text.length) card.answer("enter")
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
        Ui.Button { visible: card.ready; text: "Send clipboard text"; agentHidden: true; onClicked: card.start("paste") }
        Ui.Button { visible: card.received; text: "Copy"; kind: "primary"; agentHidden: true; onClicked: { Clipboard.copyText(card.detail.text); PhoneTransfer.cancel(); card.closed(); } }
        Ui.Button { visible: card.link; text: "Open"; agentHidden: true; onClicked: { if (card.link) Apps.open(card.detail.text); PhoneTransfer.cancel(); card.closed(); } }
        Ui.Button { visible: card.ready; text: "Newest screenshot"; onClicked: card.start("shot") }
        Ui.Button { visible: card.ready; text: "Receive by QR"; onClicked: PhoneTransfer.open([], "", "browser") }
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
        Repeater {
            model: (card.options && !card.managing) || card.stage === "picker" ? card.detail.phones || [] : []
            Ui.Button {
                required property var modelData
                text: modelData.name
                agentHidden: true
                enabled: !card.submitted
                onClicked: {
                    if (card.options) card.managing = modelData;
                    else card.answer(modelData.name);
                }
            }
        }
        Ui.Button { visible: card.options && !card.managing && (card.detail.phones || []).length < 4; text: "Pair a phone"; onClicked: card.start("add") }
        Ui.Button { visible: card.options && !card.managing && !!card.detail.ready; text: "Turn off always ready"; agentHidden: true; onClicked: card.start("disable") }
        Ui.Button { visible: card.options && !!card.managing; text: card.managing?.auto ? "Ask every time" : "Accept automatically"; agentHidden: true; onClicked: card.start("auto", card.managing.name) }
        Ui.Button { visible: card.options && !!card.managing; text: "Forget phone"; agentHidden: true; onClicked: card.start("forget", card.managing.name) }
        Ui.Button { visible: card.options && !!card.managing; text: "Back"; onClicked: card.managing = null }
        Ui.Button { visible: card.entry; text: "Continue"; enabled: !!field.text && !card.submitted; onClicked: card.answer("enter") }
        Ui.Button {
            visible: card.stage === "trust" && card.detail.connections > 1
            text: "Next network"
            enabled: !card.submitted
            agentHidden: true
            onClicked: card.answer("next")
        }
        Ui.Button {
            visible: card.stage === "trust" && !!card.detail.wifi
            text: "Always ready on this Wi-Fi"
            enabled: !card.submitted
            agentHidden: true
            onClicked: card.answer("always")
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
            visible: card.saved || (card.stage === "done" && !!card.job.paths?.length && card.job.mode !== "receive"); text: "Show in folder"
            onClicked: { Apps.run([Paths.bin + "/kuwai-reveal", card.detail.path || card.job.paths[0]]); card.closed(); }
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
            onClicked: { PhoneTransfer.cancel(); card.closed(); }
        }
    }
}
