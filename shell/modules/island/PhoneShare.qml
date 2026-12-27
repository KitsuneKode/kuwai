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
    readonly property var batch: detail.bucket || null
    readonly property var pictures: saved ? (detail.paths || [detail.path]).filter(p => /\.(png|jpe?g|webp|heic|heif)$/i.test(p)) : []
    readonly property bool link: received && /^https?:\/\//i.test(detail.text) && Links.safeLink(detail.text)
    readonly property bool ready: stage === "choose" || stage === "empty"
    readonly property bool options: stage === "options"
    readonly property bool terminal: ["done", "refused", "failed", "battery", "requested", "forgot", "changed"].includes(stage)
    property var managing: null
    property bool expanded: false
    readonly property var candidate: stage === "done" ? detail.candidate : null
    readonly property var devices: detail.phones || []
    readonly property bool picking: (stage === "choose" && selected) || stage === "picker"
    readonly property bool many: devices.length > 2
    readonly property bool blocked: !!detail.firewall
    readonly property bool authorizing: detail.permission === "asking" || (stage === "loading" && job.mode === "revoke")
    readonly property string outcome: ({
        cancelled: "Password request canceled.", failed: "Couldn’t confirm the firewall change.",
        removed: "The firewall blocks the phone again.", allowed: "Your phone can get through now."
    })[detail.permission] || ""
    readonly property bool moreControls: options && !managing && (tools || detail.ready || devices.length || !!detail.rules?.length)
    readonly property bool showDetails: ask || !!candidate
    readonly property string pin: candidate?.pin || detail.fingerprint || ""
    readonly property string knownAs: detail.sender && detail.item ? detail.sender + " · " + detail.item : ""
    readonly property bool backToList: selected && ["phone", "nearby"].includes(job.mode)
    readonly property string recovery: ({
        network: "Wi-Fi settings", folder: "Show Downloads", space: "Show Downloads",
        full: "Phone controls", duplicate: "Phone controls", device: "Phone controls",
        text: "Choose what to send", shot: "Choose what to send", setup: "Sharing guide"
    })[detail.reason] || (backToList ? "Other ways to send" : "Start over")
    readonly property bool tools: options && !managing && !!detail.kde
    readonly property string summary: job.text ? "Text" : Shelf.title(job.paths || [])
    readonly property string title: authorizing ? "Waiting for your password" : blocked ? "Your firewall blocks the phone"
        : batch ? batch.label : detail.remembered ? "Remembered " + detail.remembered : ({
        trusted: "Connecting…", selected: "Screenshot selected", empty: "Send to phone", choose: summary || "Send to phone", trust: "Trust this network?", listening: "Ready for LocalSend",
        picker: "Choose a phone", finding: "Finding your phone…", pair: "Pair my phone", verify: "Check your phone’s fingerprint", scan: "Scan with the phone camera",
        ask: "Accept this transfer?", allow: "Share with this person?", waiting: "Waiting for your phone",
        pin: "Enter the PIN from LocalSend", sending: "Sending", receiving: "Receiving",
        refused: "Transfer declined", failed: "Transfer stopped", done: received ? link ? "Link received" : "Text received" : saved ? "Saved to Downloads" : "Sent",
        plugins: "Paired phone features", changed: "Phone settings updated", options: managing?.name || "Phone controls", requested: "Request sent", battery: "Phone battery",
        forgot: "Phone forgotten", loading: "Getting ready…"
    })[stage] || ""
    readonly property string problem: ({
        setup: "Install the phone sharing packages listed in Help.",
        port: "Close LocalSend on this computer, then try again.",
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
        pin: "The phone didn’t accept the PIN.", expired: job.mode === "receive" ? "Nothing arrived in time. Open LocalSend on the phone, then start again." : "The invitation expired. Start again for a new code.",
        busy: "The phone isn’t ready. Open LocalSend and try again.",
        device: ["phone", "shot", "paste", "auto", "forget", "rotate"].includes(job.mode) ? "That phone isn’t remembered any more. Choose another or pair it again."
            : "Connect just one paired device in KDE Connect.",
        incomplete: "The transfer was interrupted. Try again from the start.",
        identity: "Your phone didn’t answer. Open LocalSend on it and check that it uses this Wi-Fi. If the app was reinstalled, receive from the phone again to remember it."
    })[detail.reason] || "Couldn’t connect. Check the phone, network and free space."
    function description() {
        if (authorizing) return "Approve or cancel in the password window.";
        if (blocked) {
            const change = detail.subnet ? "Let devices on this Wi-Fi reach LocalSend on this computer? "
                + (detail.temporary ? "This lasts until the firewall restarts." : "This stays on until you remove it.")
                + "\nPort 53317 from " + detail.subnet + ", also on other networks with these addresses."
                : "Use a Wi-Fi you trust. Its devices need TCP and UDP port 53317 on this computer.";
            return (outcome ? outcome + "\n" : "") + change;
        }
        if (options && outcome && !managing) return outcome;
        if (options && detail.rules?.length && !managing) return "Your firewall lets phones through on this Wi-Fi. Choose More to stop that.";
        if (stage === "failed") return problem;
        if (stage === "empty") return "Drop files or text on the notch to send them.";
        if (stage === "choose") return "";
        if (stage === "plugins") return detail.device + " · Changes persist in KDE Connect. Clipboard sync can share passwords.";
        if (stage === "changed" && job.mode === "rotate") return "Add this computer to your favorites again.";
        if (stage === "changed" && job.mode === "add") return detail.name + " paired";
        if (stage === "changed") return detail.name + (detail.enabled ? " enabled" : " disabled");
        if (stage === "picker") return job.mode === "paste" ? "Clipboard text" : summary;
        if (stage === "options" && managing) return managing.auto ? "Files are accepted automatically." : "Ask before accepting files.";
        if (stage === "options") return devices.length ? "Choose a phone to change when kuwai asks for approval." : "Remember a phone after accepting a transfer, or pair by address.";
        if (stage === "trust") {
            const purpose = ({ add: "Pair another phone", paste: "Send clipboard text", plugins: "Review paired phone features", clipboard: "Send the current clipboard", ring: "Ring my phone", battery: "Check phone battery", receive: "Receive for ten minutes", browser: "Receive in a browser" })[job.mode];
            const position = detail.connections > 1 ? "Network " + detail.position + " of " + detail.connections + " · " : "";
            return position + detail.network + "\n" + (purpose || (summary + " · " + Sizes.bytes(detail.total))) + "\nOnly continue on a network you trust.";
        }
        if (stage === "listening" && outcome && !detail.unfit) return outcome + " Open LocalSend on the phone and choose kuwai.\n" + detail.ip + " · " + detail.minutes + " min left";
        if (stage === "listening") return "On the phone, open the LocalSend app and choose kuwai · " + detail.minutes + " min left\n" + detail.ip + (detail.unfit ? " · That couldn’t be received. Send single files, not folders or empty files, up to 200 at once." : " · Not listed? Use the same Wi-Fi, not a guest one, and allow TCP and UDP port 53317 on this computer.");
        if (stage === "finding") return (outcome ? outcome + " " : "") + "Keep LocalSend open while the certificate is checked.";
        if (stage === "pair") return "Open LocalSend on your phone. Enter its local IPv4 address.";
        if (stage === "verify") return detail.ip + " · Only pair if the SHA-256 fingerprint matches.";
        if (stage === "scan") return "Use the same Wi-Fi. Check the phone browser’s SHA-256 fingerprint. Cancel if you can’t verify it.";
        if (ask) return detail.sender + (detail.paired === false ? " · Not a phone you know" : "") + "\n"
            + Sizes.bytes(detail.total) + " · " + (detail.countFiles === 1 && !detail.message ? "1 file · " : "") + Shelf.brief(detail.name);
        if (stage === "waiting") return detail.name + " · " + Sizes.bytes(detail.total);
        if (busy) return (knownAs ? knownAs + "\n" : "") + Sizes.bytes(detail.count) + " of " + Sizes.bytes(detail.total) + " · " + Sizes.bytes(detail.speed) + "/s";
        if (stage === "battery") return detail.level + "%";
        if (received) return detail.text.slice(0, 2000);
        if (saved) return knownAs || detail.name;
        if (stage === "done" && job.mode === "nearby") return "Tap Save file on the phone.";
        if (stage === "refused") return "No file was transferred.";
        return "";
    }
    signal closed()
    signal kept(var paths)
    spacing: Theme.s2

    readonly property bool submitted: PhoneTransfer.submitted
    function recover() {
        if (recovery === "Wi-Fi settings") { closed(); Notifs.openControls("wifi"); }
        else if (recovery === "Show Downloads") { closed(); Apps.open(Quickshell.env("HOME") + "/Downloads"); }
        else if (recovery === "Sharing guide") { closed(); Apps.open(Paths.root + "/docs/manual/sharing.md"); }
        else if (recovery === "Phone controls") start("options");
        else if (recovery === "Other ways to send") PhoneTransfer.open(job.paths, job.text, "");
        else if (recovery === "Choose what to send") PhoneTransfer.show([], "");
        else start(job.mode);
    }
    function choose(name) {
        if (options) managing = devices.find(p => p.name === name);
        else if (stage === "picker") answer(name);
        else start("phone", name);
    }
    function openBuckets() { choices.popup(); }
    function openMore() { more.popup(); }
    function remember() {
        if (!candidate || detail.saving || !aliasField.text.trim()) return;
        start("remember", { name: aliasField.text.trim(), ip: candidate.ip, pin: candidate.pin });
    }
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
        if (picking && devices.length === 1) firstPhone.forceActiveFocus(Qt.TabFocusReason);
        else if (blocked || stage === "trust" || stage === "verify" || stage === "plugins" || saved || received) cancel.forceActiveFocus(Qt.TabFocusReason);
        else if (!nav.path.enter(true)) card.forceActiveFocus();
    }
    onStageChanged: {
        expanded = false;
        if (!options) managing = null;
        if (stage) Qt.callLater(focusFirst);
    }
    onCandidateChanged: if (candidate) aliasField.text = candidate.name
    onDevicesChanged: if (picking) Qt.callLater(focusFirst)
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
            name: card.batch?.error || card.blocked ? "warning-circle" : card.stage === "done" ? "check-circle" : card.stage === "failed" ? "warning-circle" : "device-mobile"
            color: card.batch?.error || card.blocked ? Theme.orange : card.stage === "done" ? Theme.green : card.stage === "failed" ? Theme.orange : Theme.textSecondary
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
        visible: body.text !== "" || card.stage === "scan" || card.stage === "verify" || card.expanded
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
                visible: card.expanded && card.showDetails
                width: parent.width
                text: (card.candidate?.ip || card.detail.ip || "") + (card.pin ? " · SHA-256" : "")
                wrapMode: Text.Wrap
                color: Theme.textSecondary
                size: Theme.tFootnote
            }
            Label {
                id: fingerprint
                width: parent.width
                visible: card.stage === "scan" || card.stage === "verify" || (card.expanded && !!card.pin)
                text: visible ? (card.pin.match(/.{1,8}/g)?.join(" ") || "") : ""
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
        allowReveal: !Notifs.sharing && !Saver.sessionAway
        maximumLength: secret ? 12 : card.stage === "verify" ? 18 : 15
        placeholder: card.stage === "verify" ? "Phone name" : secret ? "PIN" : "Phone IP address"
        onAccepted: if (card.entry && text.length) card.answer("enter")
    }
    Label {
        visible: card.stage === "done" && !!card.detail.contested
        text: "Another device tried to send at the same time. Check that this is what you sent, then send again to remember the phone."
        size: Theme.tSub
        color: Theme.orange
        wrapMode: Text.Wrap
        width: parent.width
    }
    Label {
        visible: !!card.detail.copyStatus
        text: card.detail.copyStatus || ""
        size: Theme.tSub
        color: Theme.textSecondary
        wrapMode: Text.Wrap
        width: parent.width
    }
    Label {
        visible: !!card.detail.rememberError
        text: card.detail.rememberError === "duplicate" ? "Choose another name for this phone." : "Couldn’t remember this phone. Check the name and try again."
        size: Theme.tSub
        color: Theme.orange
        wrapMode: Text.Wrap
        width: parent.width
    }
    Ui.Field {
        id: aliasField
        visible: !!card.candidate
        width: parent.width
        agentHidden: true
        maximumLength: 18
        placeholder: "Phone name"
        onAccepted: card.remember()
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
        Ui.Button {
            id: bucketChoice
            visible: !!card.batch?.ids
            text: "Change bucket"
            agentHidden: true
            onClicked: card.openBuckets()
            Ui.ContextMenu {
                id: choices
                target: bucketChoice
                bounds: menuSlot
                items: Object.keys(card.batch?.names || {}).map((key, index) => ({
                    shortcut: index < 9 ? String(index + 1) : "",
                    text: card.batch.names[key], triggered: () => PhoneTransfer.saveBucket({
                        op: "move", from: card.batch.key, ids: card.batch.ids, key
                    })
                }))
            }
        }
        Ui.Button {
            visible: card.saved && !card.received && !card.batch?.imported && /\.txt$/i.test(card.detail.name || "")
            text: "Import buckets"
            agentHidden: true
            onClicked: PhoneTransfer.saveBucket({ op: "import", path: card.detail.path, source: card.detail.sender || "Phone" })
        }
        Ui.Button {
            visible: (card.received || card.pictures.length > 0) && !card.batch?.ids
            enabled: !card.detail.saving
            text: "Save to bucket"
            agentHidden: true
            onClicked: PhoneTransfer.saveBucket({ op: "save", text: card.detail.text || "", paths: card.pictures, source: card.detail.sender || "Phone" })
        }
        Ui.Button {
            visible: card.received && !!card.batch?.moreText
            enabled: !card.detail.saving
            text: "Save full text"
            agentHidden: true
            onClicked: PhoneTransfer.saveBucket({ op: "save", key: card.batch.key, fullText: true, text: card.detail.text, source: card.detail.sender || "Phone" })
        }
        Ui.Button {
            visible: !!card.detail.copies?.length && !!card.batch?.ids
            enabled: !card.detail.saving
            text: "Remove .txt copies from Downloads"
            agentHidden: true
            onClicked: PhoneTransfer.removeCopies()
        }
        Ui.Button {
            id: firstPhone
            visible: (card.picking || (card.options && !card.managing)) && !!card.devices.length
            text: card.devices[0]?.name || ""
            kind: card.picking && card.devices.length === 1 ? "primary" : "secondary"
            enabled: !card.submitted
            agentHidden: true
            onClicked: card.choose(text)
        }
        Ui.Button {
            visible: card.picking && card.devices.length === 2
            text: card.devices[1]?.name || ""
            enabled: !card.submitted
            agentHidden: true
            onClicked: card.choose(text)
        }
        Ui.Button { visible: card.picking && !card.devices.length; text: "Pair a phone"; kind: "primary"; onClicked: card.start("phone") }
        Ui.Button { visible: card.stage === "choose" && card.selected; text: "Someone nearby"; onClicked: card.start("nearby") }
        Ui.Button { visible: card.stage === "empty"; text: "Newest screenshot"; kind: "primary"; onClicked: card.start("shot") }
        Ui.Button { visible: card.stage === "empty"; text: "Receive"; onClicked: card.start("receive") }
        Ui.Button { visible: card.options && !card.managing && card.devices.length < 4; text: "Pair a phone"; onClicked: card.start("add") }
        Ui.Button {
            id: extra
            visible: (card.picking && card.many) || card.moreControls || card.stage === "plugins"
            text: card.picking ? "Other phones" : card.stage === "plugins" ? "Choose a feature" : "More"
            kind: card.stage === "plugins" ? "secondary" : "quiet"
            agentHidden: true
            onClicked: card.openMore()
            Ui.ContextMenu {
                id: more
                target: extra
                bounds: menuSlot
                minWidth: menuSlot.width - Theme.s4
                items: {
                    if (card.stage === "plugins") return (card.detail.items || []).map(p => ({
                        text: (p.enabled ? "Disable " : "Enable ") + p.title.toLowerCase(), triggered: () => card.answer(p.key)
                    }));
                    const list = card.devices.slice(1).map(p => ({ text: p.name, triggered: () => card.choose(p.name) }));
                    if (card.options) {
                        for (const rule of card.detail.rules || [])
                            list.push({ text: "Block again · " + rule.subnet,
                                triggered: () => card.start("revoke", rule) });
                        if (card.devices.length) list.push({ text: "New identity", triggered: () => card.start("rotate") });
                        if (card.detail.ready) list.push({ text: "Turn off always ready", triggered: () => card.start("disable") });
                        if (card.tools) {
                            for (const [mode, label] of [["plugins", "Paired features"], ["battery", "Battery"], ["ring", "Ring my phone"], ["clipboard", "Send clipboard"]])
                                list.push({ text: label, triggered: () => card.start(mode) });
                            if (card.detail.settings) list.push({ text: "Manage plugins", triggered: () => { card.closed(); Apps.run(["kdeconnect-settings"]); } });
                        }
                    }
                    return list;
                }
            }
        }
        Ui.Button { visible: card.options && !!card.managing; text: card.managing?.auto ? "Ask every time" : "Accept automatically"; agentHidden: true; onClicked: card.start("auto", card.managing.name) }
        Ui.Button { visible: card.options && !!card.managing; text: "Forget phone"; agentHidden: true; onClicked: card.start("forget", card.managing.name) }
        Ui.Button { visible: card.options && !!card.managing; text: "Back"; onClicked: card.managing = null }
        Ui.Button { visible: card.received; text: "Copy"; kind: "primary"; agentHidden: true; onClicked: { Clipboard.copyText(card.detail.text); PhoneTransfer.cancel(); card.closed(); } }
        Ui.Button { visible: card.link && (!card.candidate || card.expanded); text: "Open"; agentHidden: true; onClicked: { if (card.link) Apps.open(card.detail.text); PhoneTransfer.cancel(); card.closed(); } }
        Ui.Button {
            visible: !!card.candidate && !card.expanded
            text: "Remember this phone"
            kind: card.received ? "secondary" : "primary"
            enabled: !!aliasField.text.trim() && !card.detail.saving
            agentHidden: true
            onClicked: card.remember()
        }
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
        Ui.Button {
            visible: card.blocked && !!card.detail.subnet && !card.authorizing && !PhoneTransfer.hidden
            enabled: !card.submitted
            agentHidden: true
            text: "Allow on this network"
            kind: "primary"
            onClicked: card.answer("firewall")
        }
        Ui.Button {
            visible: card.stage === "blocked" && !card.authorizing
            enabled: !card.submitted
            agentHidden: true
            text: "Find again"
            onClicked: card.answer("find")
        }
        Ui.Button { visible: card.ask; text: "Refuse"; enabled: !card.submitted; agentHidden: true; onClicked: card.answer("refuse") }
        Ui.Button {
            visible: card.ask || card.stage === "trust" || card.stage === "verify"
            text: card.stage === "trust" ? "Trust once" : card.stage === "verify" ? "Pair" : card.stage === "allow" ? "Share" : "Accept"
            kind: "primary"
            enabled: !card.submitted && !(card.ask && PhoneTransfer.guarded)
            agentHidden: true
            onClicked: card.answer(card.stage === "trust" ? "trust" : card.stage === "verify" ? "pair" : "accept")
        }
        Ui.Button {
            visible: card.saved && !card.received && (!card.candidate || card.expanded) && /\.(txt|png|jpe?g|webp|pdf)$/i.test(card.detail.name || "")
            text: "Open"
            onClicked: { Apps.open(card.detail.path); card.closed(); }
        }
        Ui.Button {
            visible: card.saved || (card.stage === "done" && !!card.job.paths?.length && !card.received && card.job.mode !== "receive")
            text: "Show in folder"
            onClicked: { Apps.run([Paths.bin + "/kuwai-reveal", card.detail.path || card.job.paths[0]]); card.closed(); }
        }
        Ui.Button { visible: card.showDetails; text: card.expanded ? "Hide details" : "Details"; kind: "quiet"; onClicked: card.expanded = !card.expanded }
        Ui.Button {
            visible: card.stage === "failed" || card.stage === "refused"
            text: card.recovery
            kind: "primary"
            onClicked: card.recover()
        }
        Ui.Button {
            id: cancel
            visible: !card.ask
            kind: "quiet"; text: card.terminal || card.ready || card.options ? "Done" : "Cancel"
            onClicked: { PhoneTransfer.cancel(); card.closed(); }
        }
    }
    Item {
        id: menuSlot
        width: parent.width
        height: choices.open ? Math.min(Theme.panelMaxH / 2, Theme.sp(Theme.rowMark) * choices.entries.length + Theme.s5) : more.open ? Math.min(Theme.panelMaxH - Theme.sp(Theme.rowMin * 2) - Theme.s5,
            Theme.sp(Theme.rowMark) * more.entries.length + Theme.s5) : 0
    }
}
