import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/account.mjs" as A

SettingsGroup {
    id: g
    title: "Password"
    readonly property var check: A.form({ current: current.text, next: next.text, confirm: confirm.text, user: Account.user, name: Account.info.realName || "" })
    readonly property var s: check.strength
    readonly property var out: Account.pwOutcome
    readonly property color tone: s.score <= 0 ? Theme.red : s.score === 1 ? Theme.orange : s.score === 2 ? Theme.yellow : Theme.green
    property bool wrongShown: false

    function wipe() { current.clear(); next.clear(); confirm.clear(); wrongShown = false; }
    function send() {
        if (!check.canSend || Account.pwBusy) return;
        const c = current.text, n = next.text;
        if (Account.changePassword(c, n)) current.clear();
    }
    function holdsKeys() {
        const w = g.Window.window, it = w ? w.activeFocusItem : null;
        for (let p = it; p; p = p.parent) if (p === formCol) return true;
        return false;
    }
    function close() { wipe(); Account.pwOpen = false; Account.dismissPassword(); }

    Component.onCompleted: {
        const f = Account.pinned ? Account.stagedForm : null;
        if (f) { current.text = f.current || ""; next.text = f.next || ""; confirm.text = f.confirm || ""; }
        wrongShown = !!out && out.state === "wrong";
    }
    Component.onDestruction: wipe()
    Connections {
        target: Account
        function onPasswordAnswered(state) {
            g.wrongShown = state === "wrong";
            if (state === "wrong") { current.take(); current.Accessible.announce("Wrong current password", Accessible.Assertive); return; }
            next.clear(); confirm.clear();
            if (state === "weak") next.take();
        }
        function onPwOpenChanged() {
            if (Account.pwOpen) { current.take(); return; }
            const keyed = g.holdsKeys();
            g.wipe();
            if (keyed) Qt.callLater(() => changeBtn.forceActiveFocus(Qt.TabFocusReason));
        }
    }

    SettingsRow {
        label: "Login password"
        detail: "For logging in, unlocking and approving changes"
        Button { id: changeBtn; height: Theme.sp(30); size: Theme.tSub; text: "Change password…"; label: "Change password"; visible: !Account.pwOpen; onClicked: { Account.dismissPassword(); Account.pwOpen = true; } }
    }
    Item {
        visible: !Account.pwOpen && !!g.out && g.out.state === "done"
        width: parent.width
        height: done.implicitHeight + Theme.s3 * 2
        Notice {
            id: done
            x: Theme.s3; y: Theme.s3
            width: parent.width - Theme.s3 * 2
            icon: "check-circle"
            tone: Theme.green
            title: g.out ? g.out.title : ""
            detail: g.out ? [g.out.detail, g.out.keyring.text].filter(t => t).join(" ") : ""
            detailLines: 8
        }
    }
    Column {
        id: formCol
        visible: Account.pwOpen
        width: parent.width
        spacing: Theme.s2
        topPadding: 0
        bottomPadding: Theme.s3
        readonly property real inner: width - Theme.s3 * 2 - 4

        Field {
            id: current
            takesEscape: true
            onEscaped: g.close()
            x: Theme.s3 + 2; width: formCol.inner
            secret: true
            allowReveal: !Notifs.sharing && !Saver.sessionAway
            placeholder: "Current password"
            bad: g.wrongShown
            errorText: bad ? "That’s not your current password" : ""
            readOnly: Account.pwBusy
            onEdited: if (text !== "") g.wrongShown = false
            onAccepted: next.take()
        }
        Label {
            visible: g.wrongShown
            x: Theme.s3 + 2; width: formCol.inner
            wrapMode: Text.Wrap
            text: "Wrong current password"
            size: Theme.tFootnote; weight: Theme.wMedium
            color: Theme.redText
        }
        Field {
            id: next
            takesEscape: true
            onEscaped: g.close()
            x: Theme.s3 + 2; width: formCol.inner
            secret: true
            allowReveal: !Notifs.sharing && !Saver.sessionAway
            placeholder: "New password"
            bad: next.text !== "" && !g.s.ok
            errorText: bad ? g.s.hint : ""
            readOnly: Account.pwBusy
            onAccepted: confirm.take()
        }
        Row {
            visible: next.text !== ""
            x: Theme.s3 + 2
            spacing: Theme.s2
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s1
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        width: Theme.sp(28); height: Theme.s1
                        radius: height / 2
                        color: index < Math.max(1, g.s.score) ? g.tone : Theme.track
                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    }
                }
            }
            Label { anchors.verticalCenter: parent.verticalCenter; text: g.s.label; size: Theme.tFootnote; weight: Theme.wMedium; color: g.tone }
        }
        Label {
            visible: next.text !== "" && g.s.hint !== ""
            x: Theme.s3 + 2; width: formCol.inner
            wrapMode: Text.Wrap
            text: g.s.hint
            size: Theme.tFootnote
            color: Theme.textTertiary
        }
        Field {
            id: confirm
            takesEscape: true
            onEscaped: g.close()
            x: Theme.s3 + 2; width: formCol.inner
            secret: true
            allowReveal: !Notifs.sharing && !Saver.sessionAway
            placeholder: "Confirm new password"
            bad: g.check.mismatch
            errorText: bad ? g.check.confirmHint : ""
            readOnly: Account.pwBusy
            onAccepted: g.send()
        }
        Label {
            visible: g.check.mismatch
            x: Theme.s3 + 2; width: formCol.inner
            text: g.check.confirmHint
            size: Theme.tFootnote; weight: Theme.wMedium
            color: Theme.redText
        }
        Notice {
            visible: !!g.out && (g.out.state === "weak" || g.out.state === "error")
            x: Theme.s3 + 2; width: formCol.inner
            icon: "warning"
            tone: g.out && g.out.state === "weak" ? Theme.orange : Theme.red
            title: g.out ? g.out.title : ""
            detail: g.out ? g.out.detail : ""
        }
        Label {
            x: Theme.s3 + 2; width: formCol.inner
            wrapMode: Text.Wrap
            visible: !!Account.info.keyring && Account.info.keyring.present === true
            text: Account.info.keyring && Account.info.keyring.followsPam ? "Your login keyring follows the new password." : "Your login keyring is changed to the new password too."
            size: Theme.tFootnote
            color: Theme.textTertiary
        }
        Row {
            x: formCol.width - width - Theme.s3 - 2
            spacing: Theme.s2
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Cancel"; enabled: !Account.pwBusy; onClicked: g.close() }
            Button { height: Theme.sp(30); size: Theme.tSub; kind: "primary"; text: Account.pwBusy ? "Changing…" : "Change password"; enabled: g.check.canSend && !Account.pwBusy; onClicked: g.send() }
        }
    }
}
