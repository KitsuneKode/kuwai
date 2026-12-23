import QtQuick
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/computers.mjs" as Logic
import "../../services/dropShelf.mjs" as Shelf
import "../../services/sizes.mjs" as Sizes

Column {
    id: card
    property var paths: []
    property string name: ""
    property var detail: ({ state: "" })
    readonly property string stage: detail.state || ""
    readonly property var problem: Logic.trouble(detail.reason || "")
    readonly property string title: stage === "choose" ? "Send " + Shelf.title(paths)
        : stage === "loading" ? "Connecting to " + name : stage === "sending" ? "Sending to " + name
        : stage === "done" ? "Sent to " + name : stage === "failed" ? "Couldn’t send to " + name : ""
    signal closed()
    spacing: Theme.s2

    function show(files) {
        paths = files;
        const ones = Computers.shown;
        if (ones.length === 1) start(ones[0].name);
        else detail = { state: "choose" };
    }
    function start(to) {
        if (worker.running || !paths.length) return;
        name = to;
        detail = { state: "loading" };
        worker.running = true;
    }
    function take(line) {
        if (stage !== "loading" && stage !== "sending") return;
        detail = Logic.step(line);
    }
    function reset() { detail = { state: "" }; worker.running = false; }
    function focusFirst() {
        if (!visible) return;
        if (stage === "choose" || stage === "failed") { if (!nav.path.enter(true)) card.forceActiveFocus(); }
        else last.forceActiveFocus(Qt.TabFocusReason);
    }
    onStageChanged: if (stage) Qt.callLater(focusFirst)
    readonly property alias keys: nav
    PanelKeys { id: nav; scope: card }

    Process {
        id: worker
        command: ["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-computers", "send", "--json", card.name].concat(card.paths)
        stdout: SplitParser { onRead: line => card.take(line) }
        onExited: Qt.callLater(() => { if (!worker.running) card.take(""); })
    }
    HoverHandler { id: hover }
    Timer { interval: Theme.undoMs; running: card.stage === "done" && !hover.hovered; onTriggered: card.closed() }

    Row {
        width: parent.width
        spacing: Theme.s2
        Icon {
            id: mark
            anchors.verticalCenter: parent.verticalCenter
            name: card.stage === "done" ? "check-circle" : card.stage === "failed" ? "warning-circle" : "desktop-tower"
            color: card.stage === "done" ? Theme.green : card.stage === "failed" ? Theme.orange : Theme.textSecondary
            size: Theme.sp(Theme.glyphL)
        }
        Label {
            width: parent.width - mark.width - Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            maximumLineCount: 3
            elide: Text.ElideRight
            size: Theme.tHeadline; weight: Theme.wSemibold
            text: card.title
        }
    }
    Label {
        width: parent.width
        visible: text !== ""
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        size: Theme.tSub; color: Theme.textSecondary
        tabular: card.stage === "sending"
        text: card.stage === "choose" ? "It goes to the Downloads folder there."
            : card.stage === "loading" ? Shelf.title(card.paths)
            : card.stage === "sending" ? Sizes.bytes(card.detail.count) + " of " + Sizes.bytes(card.detail.total)
            : card.stage === "done" ? Shelf.title(card.paths) + " is in Downloads/kuwai there."
            : card.stage === "failed" ? card.problem.text : ""
    }
    Ui.LevelBar {
        visible: card.stage === "sending"
        width: parent.width
        value: visible && card.detail.total ? card.detail.count / card.detail.total : 0
        fillColor: Theme.accent
        glide: false
        Accessible.name: card.title
    }
    Flow {
        width: parent.width
        spacing: Theme.s2
        Repeater {
            model: card.stage === "choose" ? Computers.shown : []
            Ui.Button { required property var modelData; text: modelData.name; onClicked: card.start(modelData.name) }
        }
        Ui.Button { visible: card.stage === "failed" && card.problem.open; text: "Open " + card.name; kind: "primary"; onClicked: { Computers.open(card.name); card.closed(); } }
        Ui.Button { visible: card.stage === "failed"; text: "Send again"; onClicked: card.start(card.name) }
        Ui.Button {
            id: last
            kind: card.stage === "done" ? "secondary" : "quiet"
            text: card.stage === "done" || card.stage === "failed" ? "Close" : "Cancel"
            onClicked: card.closed()
        }
    }
}
