import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/slow.mjs" as S

FocusScope {
    id: sv
    property real maxHeight: 400
    signal wantsApp(string key)
    signal wantsCaches()
    readonly property var report: Slow.report
    readonly property var fix: report && report.fix && (report.fix.id !== "balanced" || PowerMode.available) ? report.fix : null
    readonly property var moments: report ? report.moments : []
    readonly property var mark: S.mark(report ? report.kind : "")

    implicitWidth: parent ? parent.width : Theme.panelM
    implicitHeight: Math.min(maxHeight, body.implicitHeight)
    height: implicitHeight
    focus: true
    Accessible.role: Accessible.Grouping
    Accessible.name: "Why is my computer slow?"

    Component.onCompleted: Slow.look()
    Component.onDestruction: Slow.leave()

    function when(at) {
        const d = new Date(at);
        return Dates.dayOffset(d) === -1 ? Dates.relativeDay(d) + ", " + Dates.time(d) : Dates.stamp(d);
    }
    function act() {
        const how = again.activeFocus || go.activeFocus ? "key" : "pointer";
        switch (fix.id) {
        case "balanced":
            PowerMode.set("balanced");
            again.forceActiveFocus();
            Slow.look();
            break;
        case "cleanup": sv.wantsCaches(); break;
        case "updates": Island.open("updates", Island.screen, how, "island"); break;
        case "agents": Island.open("agents", Island.screen, how, "island"); break;
        case "graphics":
            Island.settingsPage = "power";
            Island.open("settings", Island.screen, how, "island");
            break;
        default: sv.wantsApp(fix.key);
        }
    }
    Connections {
        target: Slow
        function onReportChanged() { if (Slow.report) Announce.say(Slow.report.say, { key: "slow" }); }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: body.implicitHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
            id: body
            width: flick.width
            spacing: Theme.s3

            Ui.Card {
                spacing: Theme.s3
                Item {
                    width: parent.width
                    height: Math.max(tile.height, words.height)
                    Ui.MarkTile {
                        id: tile
                        anchors.verticalCenter: parent.verticalCenter
                        size: Theme.sp(Theme.rowMark)
                        icon: Slow.failed ? "gauge" : sv.mark.icon
                        tone: sv.mark.tone
                    }
                    Column {
                        id: words
                        anchors { left: tile.right; leftMargin: Theme.s3; right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Label {
                            width: parent.width
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: sv.report ? sv.report.say : Slow.failed ? "Couldn’t measure this computer just now." : "Looking for the cause…"
                            size: Theme.tCallout
                            weight: Theme.wMedium
                        }
                        Label {
                            visible: !sv.report
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: Slow.failed ? "Activity still shows what each app uses." : "This takes about five seconds."
                            size: Theme.tFootnote
                            color: Theme.textSecondary
                        }
                    }
                }
                Flow {
                    width: parent.width
                    spacing: Theme.s2
                    Ui.Button {
                        id: go
                        visible: sv.fix !== null || Slow.failed
                        kind: "primary"
                        text: Slow.failed ? "Open Activity" : sv.fix ? sv.fix.label : ""
                        onClicked: if (sv.fix) sv.act(); else sv.wantsApp("")
                    }
                    Ui.Button {
                        id: again
                        focus: true
                        enabled: !Slow.looking
                        text: "Measure once more"
                        onClicked: Slow.look()
                    }
                }
            }

            Column {
                visible: sv.moments.length > 0
                width: parent.width
                spacing: Theme.s1
                Ui.SectionLabel { text: "Slow moments before" }
                Repeater {
                    model: sv.moments
                    Item {
                        required property var modelData
                        width: parent.width
                        height: Math.max(Theme.sp(30), what.implicitHeight + Theme.s2)
                        Accessible.role: Accessible.StaticText
                        Accessible.name: at.text + ": " + what.text
                        Label {
                            id: at
                            x: Theme.rowInset
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.sp(110)
                            elide: Text.ElideRight
                            text: sv.when(parent.modelData.at)
                            size: Theme.tSub
                            color: Theme.textTertiary
                        }
                        Label {
                            id: what
                            anchors { left: at.right; leftMargin: Theme.s2; right: parent.right; rightMargin: Theme.rowInset; verticalCenter: parent.verticalCenter }
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: parent.modelData.say
                            size: Theme.tSub
                        }
                    }
                }
            }
        }
    }
    ScrollFade { flickable: flick }
    ScrollHint { flickable: flick; inside: true }
}
