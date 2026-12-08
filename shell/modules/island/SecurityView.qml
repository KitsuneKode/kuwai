import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/security.mjs" as Sec

FocusScope {
    id: sv
    property real maxHeight: 400
    property var info: PanelCache.get("security")
    property string busy: ""
    property string failure: ""
    property bool keysShown: false
    readonly property var shots: info && Array.isArray(info.secretShotItems) ? info.secretShotItems : []
    readonly property var keys: info && Array.isArray(info.sshKeyItems) ? info.sshKeyItems : []
    readonly property var plain: Sec.shellRows(info ? info.shellSecrets : [])
    readonly property var stack: Sec.stackSummary(info ? info.stackHealth : [])
    readonly property int keyCount: info ? Math.max(Number(info.sshKeys) || 0, keys.length) : 0
    implicitWidth: parent ? parent.width : Theme.panelM
    implicitHeight: Math.min(maxHeight, col.implicitHeight)
    height: implicitHeight
    activeFocusOnTab: false

    function badgeTone(ok) { return ok ? Theme.green : Theme.orange; }
    function refresh() { if (!probe.running) probe.running = true; }
    function act(kind, argv, failText) {
        if (actor.running || busy !== "") return;
        failure = "";
        busy = kind;
        actor.failText = failText;
        actor.command = argv;
        actor.running = true;
    }
    function dismiss(item) { act("dismiss:" + item.path, [Paths.bin + "/kuwai-shots-index", "dismiss", String(item.path)], "Couldn’t mark it as safe"); }
    function trash(item) { act("trash:" + item.path, [Paths.bin + "/kuwai-shots-index", "trash", String(item.path)], "Couldn’t move it to the trash"); }
    function recheck() { act("recheck", [Paths.bin + "/kuwai-shots-index", "rescan-secrets"], "Couldn’t check the screenshots again"); }
    function lockAgent() { act("lock", ["ssh-add", "-D"], "Couldn’t lock the key agent"); }
    function moveKey(name) { act("move:" + name, [Paths.bin + "/kuwai-secrets", "move", String(name)], "Couldn’t reach the keyring"); }
    function reveal(item) { Apps.run([Paths.bin + "/kuwai-reveal", String(item.path)]); }
    function open(item) { Apps.open(String(item.path)); }

    readonly property KeyPath path: KeyPath { scope: col }
    function rowOf(it) {
        for (let p = it; p && p !== col; p = p.parent) if (p.actionRow === true) return p;
        return null;
    }
    function rowStep(from, step) {
        const all = path.stops();
        const at = path.holder(from, all);
        if (!at) return false;
        const row = rowOf(at);
        const peers = row ? all.filter(s => rowOf(s) === row) : [at];
        const i = peers.indexOf(at);
        const to = step === "first" ? 0 : step === "last" ? peers.length - 1 : Math.max(0, Math.min(peers.length - 1, i + step));
        return to !== i ? path.focusOn(peers[to], step === "last" || step > 0) : true;
    }
    Keys.onPressed: e => {
        Island.noteKey();
        const held = sv.Window.window ? sv.Window.window.activeFocusItem : null;
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
        if (e.key === Qt.Key_Down || e.key === Qt.Key_Up) e.accepted = path.step(held, e.key === Qt.Key_Down);
        else if (e.key === Qt.Key_Right || e.key === Qt.Key_Left) e.accepted = sv.rowStep(held, e.key === Qt.Key_Right ? 1 : -1);
        else if (e.key === Qt.Key_Home || e.key === Qt.Key_End) e.accepted = sv.rowStep(held, e.key === Qt.Key_Home ? "first" : "last");
    }

    Process {
        id: probe
        command: [Paths.bin + "/kuwai-sec-info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const next = JSON.parse(text);
                    if (next && typeof next === "object") { sv.info = next; PanelCache.put("security", next); }
                } catch (e) {}
            }
        }
    }
    Process {
        id: actor
        property string failText: ""
        onExited: (code, status) => {
            if (code !== 0) sv.failure = failText;
            sv.busy = "";
            sv.refresh();
        }
    }
    Timer {
        interval: Theme.panelPollMs
        repeat: true
        running: sv.visible
        triggeredOnStart: true
        onTriggered: sv.refresh()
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

            Ui.Card {
                spacing: Theme.s2
                Label {
                    text: "System posture"
                    size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                }
                Grid {
                    width: parent.width
                    columns: 2
                    columnSpacing: Theme.s3
                    rowSpacing: Theme.s2
                    readonly property real cellW: (width - columnSpacing) / 2
                    Repeater {
                        model: sv.info ? [
                            { label: "Firewall", value: sv.info.firewallActive ? String(sv.info.firewall).toUpperCase() : "Off", ok: sv.info.firewallActive },
                            { label: "Polkit auth", value: sv.info.polkitActive ? "Active" : "Inactive", ok: sv.info.polkitActive },
                            { label: "Containers", value: sv.info.podmanRootless ? "Rootless Podman" : sv.info.dockerActive ? "Rootful Docker" : "None", ok: sv.info.podmanRootless },
                            { label: "Kernel", value: sv.info.kernel && sv.info.kernel.needsReboot ? "Reboot pending" : "Up to date", ok: !(sv.info.kernel && sv.info.kernel.needsReboot) }
                        ] : []
                        Rectangle {
                            required property var modelData
                            width: parent.cellW
                            height: Theme.sp(42)
                            radius: Theme.r2
                            color: Theme.wash(1)
                            border.width: 1
                            border.color: Theme.edge(0)
                            Accessible.role: Accessible.StaticText
                            Accessible.name: modelData.label + ": " + modelData.value
                            Row {
                                anchors { fill: parent; leftMargin: Theme.s3; rightMargin: Theme.s3 }
                                spacing: Theme.s2
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.s2; height: Theme.s2; radius: width / 2
                                    color: sv.badgeTone(modelData.ok)
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - Theme.s2 - parent.spacing
                                    Label { width: parent.width; elide: Text.ElideRight; text: modelData.label; size: Theme.tCaption; color: Theme.textTertiary }
                                    Label { width: parent.width; elide: Text.ElideRight; text: modelData.value; size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textPrimary }
                                }
                            }
                        }
                    }
                }
            }

            Ui.Notice {
                visible: sv.failure !== ""
                width: parent.width
                icon: "warning"
                title: sv.failure
                detail: "Nothing changed. Try again in a moment."
                tone: Theme.orange
            }

            Ui.Card {
                id: shotsCard
                visible: sv.shots.length > 0
                spacing: Theme.s2
                Item {
                    width: parent.width
                    height: Math.max(shotsTitle.implicitHeight, recheck.height)
                    Label {
                        id: shotsTitle
                        anchors { left: parent.left; right: recheck.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                        elide: Text.ElideRight
                        text: sv.shots.length === 1 ? "A screenshot may show a secret" : sv.shots.length + " screenshots may show a secret"
                        size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.orange
                    }
                    Ui.Button {
                        id: recheck
                        property bool actionRow: true
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        height: Theme.sp(28); size: Theme.tSub
                        kind: "quiet"
                        icon: "arrows-clockwise"
                        text: "Re-check"
                        label: "Check every screenshot again"
                        busy: sv.busy === "recheck"
                        enabled: sv.busy === ""
                        onClicked: sv.recheck()
                    }
                }
                Repeater {
                    model: sv.shots
                    Column {
                        id: shot
                        required property var modelData
                        required property int index
                        readonly property bool working: sv.busy.endsWith(":" + modelData.path)
                        width: parent.width
                        spacing: Theme.s1
                        Accessible.role: Accessible.Grouping
                        Accessible.name: modelData.name + ", " + modelData.reason
                        Rectangle {
                            visible: shot.index > 0
                            width: parent.width; height: 1
                            color: Theme.edge(0)
                        }
                        Item {
                            width: parent.width
                            height: Math.max(shotName.implicitHeight, reasonChip.height) + Theme.s1
                            Icon {
                                id: shotIcon
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                name: "image"
                                size: Theme.sp(Theme.glyphS)
                                color: Theme.textSecondary
                            }
                            Label {
                                id: shotName
                                anchors { left: shotIcon.right; leftMargin: Theme.s2; right: reasonChip.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                elide: Text.ElideMiddle
                                text: shot.modelData.name
                                size: Theme.tSub; weight: Theme.wMedium; color: Theme.textPrimary
                            }
                            Ui.Chip {
                                id: reasonChip
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                maxWidth: parent.width * 0.45
                                icon: "key"
                                text: shot.modelData.reason
                                tone: Theme.orange
                            }
                        }
                        Flow {
                            property bool actionRow: true
                            width: parent.width
                            spacing: Theme.s1
                            Ui.Button {
                                height: Theme.sp(28); size: Theme.tSub
                                kind: "quiet"; icon: "arrow-square-out"
                                text: "Open"
                                label: "Open " + shot.modelData.name
                                enabled: !shot.working
                                onClicked: sv.open(shot.modelData)
                            }
                            Ui.Button {
                                height: Theme.sp(28); size: Theme.tSub
                                kind: "quiet"; icon: "folder-open"
                                text: "Folder"
                                label: "Show " + shot.modelData.name + " in its folder"
                                enabled: !shot.working
                                onClicked: sv.reveal(shot.modelData)
                            }
                            Ui.Button {
                                height: Theme.sp(28); size: Theme.tSub
                                kind: "quiet"; icon: "check"
                                text: "Not a secret"
                                label: "Mark " + shot.modelData.name + " as not a secret"
                                enabled: sv.busy === ""
                                busy: sv.busy === "dismiss:" + shot.modelData.path
                                onClicked: sv.dismiss(shot.modelData)
                            }
                            Ui.HoldPill {
                                implicitHeight: Theme.sp(28); size: Theme.tSub
                                text: sv.busy === "trash:" + shot.modelData.path ? "Trashing…" : "Hold to trash"
                                settledText: "Trashed"
                                Accessible.name: "Hold to move " + shot.modelData.name + " to the trash"
                                enabled: sv.busy === ""
                                onConfirmed: sv.trash(shot.modelData)
                            }
                        }
                    }
                }
            }

            Ui.Card {
                visible: sv.plain.length > 0
                spacing: Theme.s2
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: sv.plain.length === 1 ? "A key sits in plain text in a shell file" : sv.plain.length + " keys sit in plain text in shell files"
                    size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.orange
                }
                Repeater {
                    model: sv.plain
                    Item {
                        id: plainRow
                        required property var modelData
                        property bool actionRow: true
                        width: parent.width
                        height: Math.max(plainText.implicitHeight, plainSide.height) + Theme.s1
                        Accessible.role: Accessible.Grouping
                        Accessible.name: modelData.name + ", " + modelData.where
                        Column {
                            id: plainText
                            anchors { left: parent.left; right: plainSide.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                            spacing: 2
                            Label {
                                width: parent.width; elide: Text.ElideRight
                                text: plainRow.modelData.name
                                size: Theme.tSub; weight: Theme.wMedium; font.family: Theme.fontMono || Theme.fontText; color: Theme.textPrimary
                            }
                            Label {
                                width: parent.width; elide: Text.ElideMiddle
                                text: plainRow.modelData.where + (plainRow.modelData.hint ? " · " + plainRow.modelData.hint : "")
                                size: Theme.tFootnote; color: Theme.textTertiary
                            }
                        }
                        Item {
                            id: plainSide
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: moveBtn.visible ? moveBtn.width : 0
                            height: moveBtn.visible ? moveBtn.height : 0
                            Ui.Button {
                                id: moveBtn
                                visible: plainRow.modelData.movable
                                height: Theme.sp(28); size: Theme.tSub
                                kind: "secondary"
                                text: sv.busy === "move:" + plainRow.modelData.name ? "Moving…" : "Move to keyring"
                                label: "Move " + plainRow.modelData.name + " to the keyring"
                                enabled: sv.busy === ""
                                onClicked: sv.moveKey(plainRow.modelData.name)
                            }
                        }
                    }
                }
            }

            Ui.Card {
                visible: !!sv.info
                spacing: Theme.s2
                Item {
                    property bool actionRow: true
                    width: parent.width
                    height: Math.max(keysTitle.implicitHeight, keyActions.height)
                    Label {
                        id: keysTitle
                        anchors { left: parent.left; right: keyActions.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                        elide: Text.ElideRight
                        text: sv.keyCount === 0 ? "SSH agent holds no keys" : sv.keyCount === 1 ? "SSH agent holds 1 key" : "SSH agent holds " + sv.keyCount + " keys"
                        size: Theme.tFootnote; weight: Theme.wMedium
                        color: sv.keyCount === 0 ? Theme.green : Theme.textTertiary
                    }
                    Row {
                        id: keyActions
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: Theme.s1
                        Ui.Button {
                            visible: sv.keys.length > 0
                            height: Theme.sp(28); size: Theme.tSub
                            kind: "quiet"
                            icon: sv.keysShown ? "caret-up" : "caret-down"
                            text: sv.keysShown ? "Hide" : "Show"
                            label: sv.keysShown ? "Hide the loaded keys" : "Show the loaded keys"
                            Accessible.description: sv.keysShown ? "expanded" : "collapsed"
                            onClicked: sv.keysShown = !sv.keysShown
                        }
                        Ui.Button {
                            visible: sv.keyCount > 0
                            height: Theme.sp(28); size: Theme.tSub
                            kind: "secondary"
                            icon: "lock-simple"
                            text: sv.busy === "lock" ? "Locking…" : "Lock agent"
                            label: "Remove every key from the SSH agent"
                            enabled: sv.busy === ""
                            onClicked: sv.lockAgent()
                        }
                    }
                }
                Column {
                    visible: sv.keysShown && sv.keys.length > 0
                    width: parent.width
                    spacing: Theme.s1
                    Repeater {
                        model: sv.keysShown ? sv.keys : []
                        Item {
                            id: keyRow
                            required property var modelData
                            width: parent.width
                            height: Math.max(keyComment.implicitHeight, keyMeta.implicitHeight)
                            Accessible.role: Accessible.StaticText
                            Accessible.name: (modelData.comment || "Key") + ", " + modelData.type
                            Label {
                                id: keyComment
                                anchors { left: parent.left; right: keyMeta.left; rightMargin: Theme.s3 }
                                elide: Text.ElideRight
                                text: keyRow.modelData.comment || "Unnamed key"
                                size: Theme.tSub; color: Theme.textSecondary
                            }
                            Label {
                                id: keyMeta
                                anchors.right: parent.right
                                text: [keyRow.modelData.type, Sec.shortPrint(keyRow.modelData.fingerprint)].filter(x => x).join(" · ")
                                size: Theme.tFootnote; tabular: true; color: Theme.textTertiary
                            }
                        }
                    }
                }
            }

            Ui.Card {
                visible: sv.stack.total > 0
                spacing: Theme.s2
                Row {
                    width: parent.width
                    spacing: Theme.s2
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.s2; height: Theme.s2; radius: width / 2
                        color: sv.stack.level === "bad" ? Theme.red : sv.stack.level === "warn" ? Theme.orange : Theme.green
                    }
                    Label {
                        width: parent.width - Theme.s2 - parent.spacing
                        elide: Text.ElideRight
                        text: sv.stack.title
                        size: Theme.tFootnote; weight: Theme.wMedium
                        color: sv.stack.level === "ok" ? Theme.green : Theme.textTertiary
                    }
                }
                Repeater {
                    model: sv.stack.issues
                    Row {
                        id: issue
                        required property var modelData
                        width: parent.width
                        spacing: Theme.s2
                        Accessible.role: Accessible.StaticText
                        Accessible.name: (modelData.level === "bad" ? "Needs attention: " : "Warning: ") + modelData.message
                        Icon {
                            name: issue.modelData.level === "bad" ? "shield-warning" : "warning"
                            size: Theme.sp(Theme.glyphS)
                            color: issue.modelData.level === "bad" ? Theme.red : Theme.orange
                        }
                        Label {
                            width: parent.width - Theme.sp(Theme.glyphS) - parent.spacing
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            text: issue.modelData.message
                            size: Theme.tSub; color: Theme.textSecondary
                        }
                    }
                }
            }

            Ui.Card {
                spacing: Theme.s2
                visible: !!sv.info
                Label {
                    text: sv.info && sv.info.exposedPorts && sv.info.exposedPorts.length
                        ? "Network listeners (" + sv.info.exposedPorts.length + ")"
                        : "Network listeners"
                    size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                }
                Label {
                    visible: !(sv.info && sv.info.exposedPorts && sv.info.exposedPorts.length)
                    text: "No ports exposed beyond localhost"
                    size: Theme.tSub; color: Theme.green
                }
                Flow {
                    visible: !!(sv.info && sv.info.exposedPorts && sv.info.exposedPorts.length)
                    width: parent.width
                    spacing: Theme.s2
                    Repeater {
                        model: sv.info && sv.info.exposedPorts ? sv.info.exposedPorts : []
                        Rectangle {
                            required property var modelData
                            height: Theme.sp(24); radius: Theme.r1
                            width: Math.min(portLbl.implicitWidth + Theme.s3, parent.width)
                            color: Qt.alpha(Theme.orange, Theme.tintNotice)
                            Label {
                                id: portLbl
                                anchors { fill: parent; leftMargin: Theme.s1; rightMargin: Theme.s1 }
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                text: modelData.proc + " :" + modelData.port
                                size: Theme.tFootnote; weight: Theme.wMedium; tabular: true; color: Theme.orange
                            }
                        }
                    }
                }
            }

            Ui.Card {
                spacing: Theme.s1
                visible: !!(sv.info && sv.info.tips && sv.info.tips.length)
                Label {
                    text: "Attention"
                    size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.orange
                }
                Repeater {
                    model: sv.info && sv.info.tips ? sv.info.tips : []
                    Label {
                        required property string modelData
                        width: parent.width; wrapMode: Text.WordWrap
                        text: "• " + modelData
                        size: Theme.tSub; color: Theme.textSecondary
                    }
                }
            }
        }
    }
    ScrollFade { flickable: flick }
    ScrollHint { flickable: flick; inside: true }
}
