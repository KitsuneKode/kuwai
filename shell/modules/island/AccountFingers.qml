import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/account.mjs" as A

SettingsGroup {
    id: g
    title: ""
    readonly property var f: Account.finger
    readonly property bool reader: f.reader === true
    readonly property var enrolled: f.enrolled || []
    readonly property string nextOne: A.nextFinger(enrolled)
    readonly property bool busy: Account.enrolling !== ""
    onBusyChanged: {
        const w = g.Window.window;
        let keyed = false;
        for (let p = w ? w.activeFocusItem : null; p; p = p.parent) if (p === g) keyed = true;
        if (!keyed) return;
        if (busy) Qt.callLater(() => stop.forceActiveFocus(Qt.TabFocusReason));
        else Qt.callLater(() => { if (addBtn.visible) addBtn.forceActiveFocus(Qt.TabFocusReason); });
    }

    SettingsRow {
        label: "Fingerprint"
        detail: !g.reader ? (g.f.service ? "No fingerprint reader found" : "Fingerprints aren't supported here")
              : !g.enrolled.length ? (g.f.name ? g.f.name + ": " : "") + "unlock and approve changes with a touch"
              : g.f.pam ? "Unlocks the lock screen and approves changes"
              : "An administrator has to turn it on"
        Button { id: addBtn; height: Theme.sp(30); size: Theme.tSub; text: g.enrolled.length ? "Add Another…" : "Add…"; label: g.enrolled.length ? "Add another fingerprint" : "Add a fingerprint"; visible: g.reader && !g.busy && g.nextOne !== ""; enabled: !Account.fingerBusy; onClicked: Account.enroll(g.nextOne) }
    }
    Repeater {
        model: g.reader ? g.enrolled : []
        SettingsRow {
            id: fr
            required property var modelData
            label: A.fingerName(modelData)
            Button { height: Theme.sp(30); size: Theme.tSub; kind: "quiet"; text: "Remove"; enabled: !g.busy && !Account.fingerBusy; onClicked: Account.deleteFinger(fr.modelData) }
        }
    }
    Item {
        visible: g.busy
        width: parent.width
        height: enrollCol.implicitHeight + Theme.s3 * 2
        Rectangle { x: Theme.s3 + 2; width: parent.width - x; height: 1; color: Theme.wash(1) }
        Column {
            id: enrollCol
            x: Theme.s3 + 2; y: Theme.s3
            width: parent.width - x * 2
            spacing: Theme.s2
            Item {
                width: parent.width
                height: Math.max(head.implicitHeight, stop.height)
                Column {
                    id: head
                    width: parent.width - stop.width - Theme.s3
                    spacing: 2
                    Label { width: parent.width; wrapMode: Text.Wrap; text: (g.f.scan === "swipe" ? "Swipe your " : "Touch the sensor with your ") + A.fingerName(Account.enrolling).toLowerCase(); size: Theme.tBody; weight: Theme.wMedium }
                    Label {
                        width: parent.width; wrapMode: Text.Wrap
                        text: Account.enrollWord || (Account.enrollStages > 0 ? Account.enrollStage + " of " + Account.enrollStages + " · lift and touch again each time" : "Lift and touch again each time")
                        size: Theme.tFootnote
                        color: Account.enrollWord ? Theme.orange : Theme.textTertiary
                    }
                }
                Button { id: stop; anchors.right: parent.right; height: Theme.sp(30); size: Theme.tSub; text: "Cancel"; onClicked: Account.cancelEnroll() }
            }
            LevelBar {
                width: parent.width
                value: Account.enrollStages > 0 ? Account.enrollStage / Account.enrollStages : 0
                fillColor: Theme.accent
            }
        }
        Accessible.role: Accessible.ProgressBar
        Accessible.name: "Adding a fingerprint"
        Accessible.description: Account.enrollStage + " of " + Account.enrollStages
    }
    Label {
        visible: Account.fingerNote !== ""
        x: Theme.s3 + 2
        width: parent.width - x * 2
        topPadding: Theme.s1
        bottomPadding: Theme.s3
        wrapMode: Text.Wrap
        text: Account.fingerNote
        size: Theme.tFootnote
        color: Account.fingerBad ? Theme.redText : Theme.green
    }
}
