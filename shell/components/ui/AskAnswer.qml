import QtQuick
import qs.config
import qs.components
import "../../services/approvals.mjs" as Ap

Column {
    id: aa
    property string what
    property string tool
    property string kind
    property var answer: null
    property real until: 0
    property real now: 0
    property bool canAllow: true
    property bool showChip: true
    property bool held: false
    property bool exact: false
    property string askId
    property real room: 0
    readonly property bool readable: canAllow && !(chip.visible && chip.cut)
    readonly property string seen: askId + "\n" + what
    property bool fresh: true
    onSeenChanged: if (what !== "") { hold.abort(); fresh = true; look.restart(); }
    Timer { id: look; interval: Theme.tipMs; running: true; onTriggered: aa.fresh = false }
    property int size: Theme.tSub
    signal allow()
    signal deny()
    signal open()

    property string kept: ""
    onWhatChanged: if (what !== "") kept = what
    Component.onCompleted: if (what !== "") kept = what
    readonly property var ask: Ap.parse({ what: what || kept, tool: tool, kind: kind, exact: exact })
    readonly property string phase: Ap.stateOf({ answer: answer, until: until, now: now })
    readonly property bool asking: phase === "asking"
    readonly property bool answering: phase === "asking" || phase === "busy"
    readonly property bool resolved: phase === "approved" || phase === "denied"
    readonly property bool risky: ask.risky || held
    readonly property color tone: ({ needs: Theme.orange, done: Theme.green, denied: Theme.redText, dim: Theme.textTertiary })[Ap.toneOf(phase)]
    readonly property string word: phase === "failed" ? String((answer && answer.why) || Ap.failure("")) : Ap.outcome(phase)
    property bool spent: false
    readonly property bool showing: !(resolved && spent)
    onResolvedChanged: { spent = false; if (resolved) linger.restart(); else linger.stop(); }
    Timer { id: linger; interval: Theme.copiedMs; onTriggered: aa.spent = true }

    function keyAllow() { if (asking && readable && !risky && !fresh) aa.allow(); }
    function holdBegin() { if (asking && readable && risky) hold.begin(); }
    function holdEnd() { hold.end(); }
    function keyDeny() { if (asking) aa.deny(); }

    width: parent ? parent.width : 0
    spacing: Theme.s2

    AskChip {
        id: chip
        readonly property int fits: aa.room > 0 ? Math.floor((aa.room - Theme.sp(30) - aa.spacing - Theme.s2 * 2) / linePx) : 8
        lines: aa.answering ? Math.max(1, Math.min(8, fits)) : 3
        visible: aa.showChip && aa.ask.target !== ""
        icon: aa.ask.icon
        text: aa.ask.target
        dim: !aa.answering && aa.phase !== "failed"
    }
    Item {
        width: aa.width
        height: outcome.shown ? Math.max(Theme.sp(30), said.height) : Theme.sp(30)
        Row {
            id: buttons
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: Theme.s2
            opacity: aa.answering ? 1 : 0
            visible: opacity > 0
            enabled: aa.asking
            Behavior on opacity { NumberAnimation { duration: Theme.colorMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Button {
                height: Theme.sp(30); size: aa.size
                objectName: "ask-deny"
                text: "Deny"
                enabled: aa.asking
                onClicked: aa.deny()
            }
            Button {
                visible: aa.readable && !aa.risky
                height: Theme.sp(30); size: aa.size
                objectName: "ask-allow"
                text: "Allow"
                kind: "primary"
                enabled: aa.asking
                onClicked: if (!aa.fresh) aa.allow()
            }
            HoldPill {
                id: hold
                objectName: "ask-hold"
                visible: aa.readable && aa.risky
                height: Theme.sp(30); size: aa.size
                enabled: aa.asking
                onConfirmed: aa.allow()
            }
            Button {
                visible: !aa.readable
                height: Theme.sp(30); size: aa.size
                text: "Open"
                enabled: aa.asking
                onClicked: aa.open()
            }
        }
        Item {
            id: outcome
            anchors.fill: parent
            readonly property bool shown: !aa.answering
            opacity: shown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.colorMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            TextMetrics { id: wordWidth; font: wordLabel.font; text: aa.word }
            Row {
                id: said
                anchors.verticalCenter: parent.verticalCenter
                x: aa.resolved ? parent.width - width : 0
                spacing: Theme.s1 + Theme.s1 / 2
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: Ap.outcomeIcon(aa.phase) || "check"
                    size: Theme.sp(Theme.glyphS)
                    color: aa.tone
                    scale: outcome.shown || Theme.reduceMotion ? 1 : 0.9
                    Behavior on scale { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                }
                Label {
                    id: wordLabel
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(Math.ceil(wordWidth.advanceWidth) + 1, aa.width - (more.visible ? more.width + Theme.s2 : 0) - Theme.sp(Theme.glyphS) - said.spacing)
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: aa.word
                    size: aa.size
                    weight: Theme.wMedium
                    color: aa.phase === "expired" ? Theme.textTertiary : Theme.textSecondary
                }
            }
            Button {
                id: more
                visible: aa.phase === "expired" || aa.phase === "failed"
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                height: Theme.sp(30); size: aa.size
                kind: "quiet"
                text: "Open"
                onClicked: aa.open()
            }
        }
    }
    Accessible.role: Accessible.Grouping
    Accessible.name: (aa.ask.target ? aa.ask.verb + " " + aa.ask.target : "") + (aa.word ? ", " + aa.word : "")
}
