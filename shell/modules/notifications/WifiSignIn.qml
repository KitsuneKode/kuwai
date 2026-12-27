import QtQuick
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.components.ui as Ui

Column {
    id: form
    required property string network
    required property string adapter
    property var stage: null
    property string mode: stage?.mode || (hiddenNetwork ? "personal" : "enterprise")
    property string method: stage?.method || (mode === "enterprise" ? "peap" : "wpa-psk")
    property string problem: stage?.problem || ""
    readonly property bool hiddenNetwork: network === ""
    readonly property bool enterprise: mode === "enterprise"
    readonly property bool busy: worker.running || !!stage?.busy
    readonly property string ssid: hiddenNetwork ? nameField.text : network
    readonly property bool verified: server.text.trim().length <= 253 && /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/i.test(server.text.trim())
    readonly property bool ready: !!ssid && !busy && (enterprise ? verified && !!identity.text.trim() && !!password.text
        : mode === "open" || password.text.length >= 8)
    signal dismissed()
    signal edit()
    spacing: Theme.s2

    function submit() {
        if (!ready || stage || !visible) return;
        problem = "";
        worker.stdinEnabled = true;
        worker.running = true;
    }
    function choose(kind) {
        mode = kind;
        method = enterprise ? "peap" : kind === "open" ? "open" : "wpa-psk";
        password.clear();
        problem = "";
    }
    Component.onCompleted: if (!stage) (hiddenNetwork ? nameField : identity).take()
    Process {
        id: worker
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-wifi-share", "join"]
        onStarted: {
            if (form.visible) write(JSON.stringify({
                ssid: form.ssid, interface: form.adapter, hidden: form.hiddenNetwork, method: form.method,
                domain: server.text.trim(), identity: identity.text.trim(), password: password.text
            }) + "\n");
            stdinEnabled = false;
            password.text = "";
        }
        stdout: StdioCollector {
            onStreamFinished: {
                let result;
                try { result = JSON.parse(text); } catch (_) {}
                if (result?.ok === true) { form.dismissed(); return; }
                form.problem = result?.code === "changed" ? "The network changed. Check the name and try again."
                    : result?.code === "invalid" ? "Check the network name and sign-in details."
                    : "Couldn’t join. Check your details or use Advanced for other certificates and sign-in methods.";
            }
        }
    }
    Label {
        width: parent.width
        visible: !form.hiddenNetwork
        text: form.network
        size: Theme.tHeadline
        weight: Theme.wSemibold
        wrapMode: Text.Wrap
    }
    Ui.Field {
        id: nameField
        width: parent.width
        visible: form.hiddenNetwork
        enabled: !form.busy
        placeholder: "Hidden network name"
        maximumLength: 32
        agentHidden: true
        onAccepted: if (form.enterprise) identity.take(); else if (form.mode !== "open") password.take()
    }
    Segmented {
        width: parent.width
        visible: form.hiddenNetwork
        enabled: !form.busy
        label: "Network security"
        options: [{id: "personal", label: "Home"}, {id: "enterprise", label: "Work"}, {id: "open", label: "Open"}]
        current: form.mode
        onPicked: id => form.choose(id)
    }
    Segmented {
        width: parent.width
        visible: form.mode !== "open"
        enabled: !form.busy
        label: "Sign-in method"
        options: form.enterprise ? [{id: "peap", label: "PEAP"}, {id: "ttls", label: "TTLS"}]
            : [{id: "wpa-psk", label: "WPA2"}, {id: "sae", label: "WPA3"}]
        current: form.method
        onPicked: id => form.method = id
    }
    Ui.Field {
        id: identity
        width: parent.width
        visible: form.enterprise
        enabled: !form.busy
        placeholder: "Username"
        agentHidden: true
        onAccepted: server.take()
    }
    Ui.Field {
        id: server
        width: parent.width
        visible: form.enterprise
        enabled: !form.busy
        placeholder: "Sign-in server"
        text: form.stage?.domain || ""
        agentHidden: true
        onAccepted: if (form.verified) password.take()
    }
    Label {
        width: parent.width
        visible: form.enterprise || form.mode === "open"
        wrapMode: Text.Wrap
        size: Theme.tSub
        color: form.enterprise && form.verified ? Theme.textSecondary : Theme.orange
        text: form.mode === "open" ? "This network has no password or encryption."
            : !form.verified ? "Ask IT for the server name. Without it, we can’t verify the network."
            : "System certificate check on. " + (form.method === "peap" ? "PEAP with MSCHAPv2." : "TTLS with PAP.")
    }
    Ui.Field {
        id: password
        width: parent.width
        visible: form.mode !== "open"
        enabled: !form.busy && (!form.enterprise || form.verified)
        placeholder: "Password"
        secret: true
        agentHidden: true
        onAccepted: form.submit()
    }
    Label {
        width: parent.width
        visible: text !== ""
        text: form.problem || "Sign in again after disconnecting."
        size: Theme.tFootnote
        color: form.problem ? Theme.redText : Theme.textSecondary
        wrapMode: Text.Wrap
    }
    Flow {
        width: parent.width
        spacing: Theme.s2
        Ui.Button { text: form.busy ? "Joining…" : "Join"; kind: "primary"; agentHidden: true; enabled: form.ready; onClicked: form.submit() }
        Ui.Button { text: "Cancel"; enabled: !form.busy; onClicked: form.dismissed() }
        Ui.Button { text: "Advanced"; kind: "quiet"; enabled: !form.busy; onClicked: form.edit() }
    }
}
