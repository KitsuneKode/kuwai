import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/account.mjs" as A
import "../../services/sizes.mjs" as Sizes
import "../../services/links.mjs" as Links

Column {
    id: page
    spacing: Theme.s4 + 2

    readonly property var info: Account.info
    readonly property var groups: A.groupNotes(info.groups || [], Account.user)
    readonly property var disk: A.diskUse(info.disk)
    readonly property var auto: A.autologinLine(info.autologin)
    readonly property string manual: "https://github.com/KitsuneKode/kuwai/blob/main/docs/manual/security.md#logging-in"
    property bool nameDirty: false

    Component.onCompleted: { Account.open(); nameField.text = Account.info.realName || ""; }
    Component.onDestruction: Account.close()
    Connections {
        target: Account
        function onInfoChanged() { if (!page.nameDirty && !nameField.typing) nameField.text = Account.info.realName || ""; }
        function onSavingNameChanged() { if (!Account.savingName && !Account.nameBad) page.nameDirty = false; }
    }
    function saveName() { Account.setName(nameField.text); }

    Notice {
        visible: Account.loaded && (Account.failed || Account.info.accounts === false)
        icon: "warning"
        tone: Theme.orange
        title: Account.failed ? "Your account details couldn't be read" : "Your name and picture stay with kuwai"
        detail: Account.failed ? "Try again in a moment." : "The system's accounts service isn't running, so other apps won't see them."
        action: Account.failed ? "Try Again" : ""
        detailLines: 6
        onActed: Account.load()
    }

    Column {
        width: parent.width
        spacing: Theme.s2
        topPadding: Theme.s1
        Avatar {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Theme.sp(76); height: width
            path: Account.face
            stamp: Account.faceStamp
            name: Account.info.realName || ""
            user: Account.user
            textSize: Theme.tTitle1
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, parent.width)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: Account.name
            size: Theme.tTitle2
            weight: Theme.wSemibold
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, parent.width)
            elide: Text.ElideMiddle
            text: [Account.user, Account.info.admin ? "Administrator" : "Standard account"].filter(t => t).join(" · ")
            size: Theme.tSub
            color: Theme.textSecondary
        }
    }

    AccountPicture { visible: Account.loaded }

    SettingsGroup {
        title: "Name"
        SettingsRow {
            label: "Full name"
            detail: Account.nameNote || "Shown on the login and lock screens, and to apps that ask"
            Field {
                id: nameField
                implicitWidth: Theme.sp(220)
                placeholder: Account.user
                name: "Full name"
                maximumLength: A.NAME_MAX
                bad: Account.nameBad
                readOnly: Account.savingName
                onEdited: page.nameDirty = typing
                onAccepted: page.saveName()
            }
            Button {
                height: Theme.sp(30); size: Theme.tSub; kind: "primary"
                visible: nameField.text.trim() !== String(Account.info.realName || "")
                enabled: !Account.savingName
                text: Account.savingName ? "Saving…" : "Save"
                onClicked: page.saveName()
            }
        }
    }

    AccountPassword {}

    AccountFingers {}

    SettingsGroup {
        title: "Logging in"
        SettingsRow {
            label: "Automatic login"
            detail: page.auto.text
            Chip { text: page.auto.on ? "On" : "Off"; tone: page.auto.on ? Theme.orange : Theme.green }
            Button { height: Theme.sp(30); size: Theme.tSub; kind: "quiet"; text: "Learn More"; onClicked: if (Links.safeLink(page.manual)) Apps.open(page.manual) }
        }
        SettingsRow {
            label: "Lock after idle"
            detail: "When the screen locks on power and on battery"
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Power & Idle"; onClicked: Island.settingsPage = "power" }
        }
        SettingsRow {
            label: "Messages on the lock screen"
            detail: "What notifications show while it's locked"
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Notifications"; onClicked: Island.settingsPage = "notifs" }
        }
    }

    SettingsGroup {
        title: "This account"
        SettingsRow {
            label: "User name"
            Label { text: Account.user; size: Theme.tBody; color: Theme.textSecondary; font.family: Theme.fontMono }
        }
        SettingsRow {
            label: "Home folder"
            detail: page.disk.total > 0 ? Sizes.bytes(page.disk.free) + " free of " + Sizes.bytes(page.disk.total) + " on its disk" : ""
            Label { text: A.tilde(Account.info.home || "", Account.info.home || ""); size: Theme.tBody; color: Theme.textSecondary; font.family: Theme.fontMono }
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Open"; visible: !!Account.info.home; onClicked: Apps.open(Account.info.home) }
        }
        Item {
            visible: page.disk.total > 0
            width: parent.width
            height: Theme.s3 * 2
            LevelBar {
                x: Theme.s3 + 2; y: 0
                width: parent.width - x * 2
                value: page.disk.value
                fillColor: page.disk.value > 0.9 ? Theme.red : page.disk.value > 0.75 ? Theme.orange : Theme.fill
                glide: false
                Accessible.name: "Disk used: " + Math.round(page.disk.value * 100) + "%"
            }
        }
    }

    SettingsGroup {
        title: "Permissions"
        visible: (Account.info.groups || []).length > 0
        SettingsRow {
            label: "Groups"
            detail: page.groups.risky.length ? "Each one gives every app you run what it allows, not only the apps you trust. An administrator can take you out of one you don't use." : "None of yours lets an app reach past your own files"
        }
        Repeater {
            model: page.groups.risky
            SettingsRow {
                id: gr
                required property var modelData
                label: modelData.name
                detail: modelData.note
                Chip {
                    text: gr.modelData.level === "root" ? "Like root" : gr.modelData.level === "admin" ? "Administrator" : "Can watch"
                    tone: gr.modelData.level === "root" ? Theme.red : Theme.orange
                }
            }
        }
        SettingsRow {
            visible: page.groups.other.length > 0
            label: page.groups.risky.length ? "Also in" : "In"
            detail: page.groups.other.join(", ")
        }
    }
}
