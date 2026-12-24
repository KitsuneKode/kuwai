import QtQuick
import qs.config
import qs.components

Item {
    id: foot
    property string note: ""
    property string tone: ""
    property string actionId: ""
    property string message: ""
    property bool details: false
    property bool canSubmit: false
    property bool busy: false
    property string look: ""
    property real padding: 0
    signal cancelled()
    signal submitted()
    onActionIdChanged: details = false

    function programOf(id) {
        const parts = String(id || "").split(".").filter(p => /^[\w-]+$/.test(p));
        const shared = ["freedesktop", "gnome", "gtk", "kde", "debian", "opensuse"].indexOf(parts[1]) >= 0;
        return parts[shared ? 2 : 1] || "";
    }
    function explain(id, message) {
        if (id === "org.freedesktop.policykit.exec") {
            const m = /run [`'"\u2018\u201c]([\w.\/+@-]+)/.exec(String(message || ""));
            if (!m) return "Runs a command as the administrator. It can then change anything on this computer.";
            if (m[1] === "/usr/local/lib/kuwai/kuwai-update-root") return "Lets kuwai's updater change the software on this computer.";
            const name = /^\/(usr\/)?(local\/)?s?bin\/[\w.+@-]+$/.test(m[1]) ? m[1].split("/").pop() : m[1];
            return "Runs " + name + " as the administrator. It can then change anything on this computer.";
        }
        const known = {
            "org.kuwai.update.upgrade": "Lets kuwai's updater install, update and remove software.",
            "org.kuwai.update.pacnew": "Lets kuwai's updater replace system config files.",
            "org.kuwai.update.repo": "Lets kuwai's updater add a place to install software from.",
            "org.kuwai.update.cache": "Lets kuwai's updater delete old downloaded packages.",
            "org.kuwai.update.undo": "Lets kuwai's updater put back the packages from before the last update.",
            "org.freedesktop.packagekit.package-install": "Lets PackageKit install software for everyone on this computer.",
            "org.freedesktop.packagekit.system-update": "Lets PackageKit update the software on this computer.",
            "org.freedesktop.udisks2.filesystem-mount-system": "Lets the disk service, UDisks, open a drive built into this computer.",
            "org.freedesktop.udisks2.encrypted-unlock-system": "Lets the disk service, UDisks, unlock an encrypted drive.",
            "org.freedesktop.NetworkManager.settings.modify.system": "Lets NetworkManager change network settings for everyone on this computer.",
            "org.freedesktop.login1.reboot-multiple-sessions": "Lets systemd restart this computer while someone else is signed in.",
            "org.freedesktop.login1.power-off-multiple-sessions": "Lets systemd shut this computer down while someone else is signed in.",
            "org.freedesktop.systemd1.manage-units": "Lets systemd start, stop or restart a system service.",
            "org.freedesktop.systemd1.manage-unit-files": "Lets systemd turn a system service on or off for good.",
            "org.freedesktop.systemd1.reload-daemon": "Lets systemd read its services again.",
            "org.freedesktop.timedate1.set-time": "Lets systemd change the date and time.",
            "org.freedesktop.hostname1.set-hostname": "Lets systemd rename this computer."
        };
        if (known[id]) return known[id];
        const who = programOf(id);
        return who ? "Lets " + who + " do something only an administrator may." : "Something only an administrator may do.";
    }

    implicitWidth: Theme.sp(420) + 2 * padding
    implicitHeight: body.implicitHeight + 2 * padding

    Column {
        id: body
        x: foot.padding
        y: foot.padding
        width: foot.width - 2 * foot.padding

        Label {
            width: parent.width
            leftPadding: Theme.s4
            wrapMode: Text.Wrap
            size: Theme.tFootnote
            text: foot.note
            color: foot.tone === "error" ? Theme.red : foot.tone === "warn" ? Theme.orange : Theme.textTertiary
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }

        Label {
            visible: foot.actionId !== ""
            width: parent.width
            leftPadding: Theme.s4
            topPadding: Theme.s2
            wrapMode: Text.Wrap
            text: foot.explain(foot.actionId, foot.message)
            size: Theme.tFootnote; color: Theme.textSecondary
        }
        Item {
            visible: foot.actionId !== ""
            x: Theme.s4
            width: more.implicitWidth
            height: Math.max(Theme.sp(24), more.implicitHeight)
            activeFocusOnTab: visible
            Keys.onReturnPressed: foot.details = !foot.details
            Keys.onEnterPressed: foot.details = !foot.details
            Keys.onSpacePressed: foot.details = !foot.details
            Accessible.role: Accessible.Button
            Accessible.name: foot.details ? "Hide details" : "Details"
            Accessible.onPressAction: foot.details = !foot.details
            Label {
                id: more
                anchors.verticalCenter: parent.verticalCenter
                text: foot.details ? "Hide details" : "Details"
                size: Theme.tFootnote; weight: Theme.wMedium
                color: moreArea.containsMouse ? Theme.textPrimary : Theme.accent
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
            MouseArea {
                id: moreArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: foot.details = !foot.details
            }
            FocusRing { cornerRadius: Theme.r1 }
        }
        Label {
            visible: foot.details && foot.actionId !== ""
            width: parent.width
            leftPadding: Theme.s4
            wrapMode: Text.WrapAnywhere
            text: foot.actionId
            font.family: Theme.fontMono
            size: Theme.tCaption; color: Theme.textTertiary
        }

        Item { width: 1; height: Theme.s4 + Theme.s1 / 2 }

        Item {
            width: parent.width
            height: Theme.sp(36) + Theme.s1
            Row {
                id: buttons
                anchors.right: parent.right
                spacing: Theme.s2
                RaisedButton {
                    width: Theme.sp(96); height: Theme.sp(36)
                    kind: "secondary"; text: "Cancel"
                    onClicked: foot.cancelled()
                }
                RaisedButton {
                    width: Theme.sp(128); height: Theme.sp(36)
                    enabled: foot.canSubmit
                    text: foot.busy ? "Checking…" : "Authenticate"
                    hot: foot.look === "hover"
                    held: foot.look === "press"
                    ringed: foot.look === "focus"
                    onClicked: foot.submitted()
                }
            }
        }
    }
}
