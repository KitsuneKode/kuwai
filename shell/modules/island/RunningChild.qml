import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/running.mjs" as R

Item {
    id: kid
    property var info: ({})
    property string rowKey: ""
    property bool locked: false
    property bool asked: false
    property Item panel: null
    readonly property string process: info.pid + ":" + info.start
    readonly property var job: Running.jobs[rowKey + "|" + process] || null
    readonly property bool stuck: !!job && job.phase === "stuck" && !job.forced
    readonly property bool offered: !locked && !info.protected && !R.jobBusy(job) && !(job && job.phase === "gone")
    function act() {
        const forced = stuck;
        panel.goHome();
        if (forced) Running.force(rowKey, process);
        else Running.ask(rowKey, process);
    }
    height: Theme.sp(28)
    Accessible.role: Accessible.ListItem
    Accessible.name: info.comm + ", number " + info.pid + ", " + R.cpuText(info.cpu, Running.cpus) + " processor, " + R.memText(info.mem) + (job ? ", " + R.jobText(job) : "")

    HoverHandler { id: over }
    Label {
        id: words
        anchors { left: parent.left; right: act.visible && act.opacity > 0 ? act.left : nums.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
        text: kid.info.comm + " · " + kid.info.pid + (kid.job ? " · " + R.jobText(kid.job) : kid.info.protected ? " · needed by your session" : "")
        elide: Text.ElideRight
        size: Theme.tFootnote; tabular: true
        color: R.jobWarns(kid.job) ? Theme.orange : Theme.textSecondary
        Tip { text: words.text; shown: over.hovered && words.truncated; below: true }
    }
    Loader {
        id: act
        readonly property bool runningStep: true
        visible: kid.offered
        opacity: over.hovered || activeFocus || kid.stuck ? 1 : 0
        active: kid.offered
        anchors { right: nums.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
        focus: true
        sourceComponent: kid.stuck || !kid.asked ? holdFace : pressFace
    }
    Component {
        id: pressFace
        Ui.Button {
            focus: true
            height: Theme.sp(24); implicitHeight: height; size: Theme.tFootnote; kind: "quiet"
            text: "Stop"
            label: "Stop only " + kid.info.comm + ", number " + kid.info.pid
            onClicked: kid.act()
        }
    }
    Component {
        id: holdFace
        Ui.HoldPill {
            focus: true
            implicitHeight: Theme.sp(24); size: Theme.tFootnote
            text: kid.stuck ? "Hold to force" : "Hold to stop"
            Accessible.name: kid.stuck ? "Hold to force " + kid.info.comm + " to stop" : "Hold to stop only " + kid.info.comm + ", number " + kid.info.pid
            onConfirmed: kid.act()
        }
    }
    Row {
        id: nums
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: Theme.s2
        Label {
            width: kid.panel ? kid.panel.cpuW : 0; horizontalAlignment: Text.AlignRight
            text: R.cpuText(kid.info.cpu, Running.cpus)
            size: Theme.tFootnote; tabular: true; color: Theme.textSecondary
        }
        Label {
            width: kid.panel ? kid.panel.memW : 0; horizontalAlignment: Text.AlignRight
            text: R.memText(kid.info.mem)
            size: Theme.tFootnote; tabular: true; color: Theme.textTertiary
        }
        Item { width: kid.panel ? kid.panel.caretW : 0; height: 1 }
    }
}
