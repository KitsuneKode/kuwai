import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/cleanupMarks.mjs" as Marks
import "../../services/tileMarks.mjs" as Tiles

Flickable {
    id: review
    required property var owner
    required property real available
    readonly property bool restoring: owner.recovering
    readonly property var rows: owner.reviewRows
    readonly property int ready: restoring ? 0 : rows.filter(r => r.safe).length
    height: Math.min(available, contentHeight)
    contentHeight: content.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    onRowsChanged: contentY = 0
    readonly property Item focused: Window.activeFocusItem
    onFocusedChanged: {
        for (let p = focused; p; p = p.parent) {
            if (p.parent !== content) continue;
            if (p.y < contentY) contentY = p.y;
            else if (p.y + p.height > contentY + height) contentY = p.y + p.height - height;
            break;
        }
    }
    Column {
        id: content
        width: review.width
        spacing: Theme.s2
        Label {
            width: parent.width
            wrapMode: Text.Wrap
            text: !owner.report ? "Checking storage…" : review.restoring
                ? (review.rows.length ? "Restore without replacing newer files. Close active projects first." : "No cleanup batches to restore")
                : !review.rows.length ? "Nothing to review" : review.ready ? "Available to move" : "Kept"
            size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textSecondary
        }
        Repeater {
            model: review.rows
            delegate: Column {
                id: row
                required property var modelData
                required property int index
                readonly property string title: modelData.label || "Cleanup"
                readonly property var mark: Marks.leftoverMark(modelData.id)
                readonly property real lane: review.restoring ? 0 : Theme.sp(Theme.s5) + Theme.s3
                readonly property bool below: width - lane - buttons.implicitWidth < Theme.sp(245)
                width: content.width
                spacing: Theme.s2
                Label {
                    visible: !review.restoring && review.ready > 0 && row.index === review.ready
                    topPadding: Theme.s2
                    text: "Kept"; size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textSecondary
                }
                Item {
                    width: row.width
                    height: row.below ? details.implicitHeight + Theme.s2 + buttons.implicitHeight
                                      : Math.max(details.implicitHeight, buttons.implicitHeight)
                    Loader {
                        active: !review.restoring
                        visible: active
                        y: details.y + Math.round((details.implicitHeight - height) / 2)
                        width: Theme.sp(Theme.s5); height: width
                        sourceComponent: row.mark.agent ? agentMark : tileMark
                        Component { id: agentMark; AgentMark { agent: row.mark.agent } }
                        Component { id: tileMark; Ui.MarkTile { size: Theme.sp(Theme.s5); icon: row.mark.icon; tone: Tiles.toneOf(row.mark.icon) } }
                    }
                    Column {
                        id: details
                        x: row.lane
                        y: row.below ? 0 : Math.round((parent.height - implicitHeight) / 2)
                        width: (row.below ? parent.width : parent.width - buttons.implicitWidth - Theme.s3) - row.lane
                        spacing: Theme.s1
                        Label {
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: row.title + (review.restoring ? "" : "  ·  " + owner.gb(row.modelData.bytes))
                            size: Theme.tBody; weight: Theme.wMedium
                        }
                        Label {
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: review.restoring ? Qt.formatDateTime(new Date(row.modelData.at * 1000), "d MMM · HH:mm")
                                : row.modelData.detail || ""
                            size: Theme.tFootnote; color: Theme.textSecondary
                        }
                    }
                    Row {
                        id: buttons
                        x: parent.width - implicitWidth
                        y: row.below ? details.implicitHeight + Theme.s2 : Math.round((parent.height - implicitHeight) / 2)
                        spacing: Theme.s1
                        Ui.Button {
                            visible: !review.restoring && !!row.modelData.eligible
                            enabled: !owner.acting
                            kind: "quiet"
                            text: row.modelData.kept ? "Unpin" : "Keep"
                            label: text + " " + row.title
                            onClicked: owner.act([row.modelData.kept ? "unkeep" : "keep", row.modelData.id], false, row.title)
                        }
                        Ui.Button {
                            enabled: !owner.acting
                            text: review.restoring ? "Restore" : row.modelData.safe ? "Move to Trash…" : "Show"
                            label: text + " " + row.title
                            onClicked: {
                                const r = row.modelData;
                                if (review.restoring) owner.act(["restore", r.id], true, row.title);
                                else if (r.safe) owner.reviewMove(r);
                                else if (r.paths?.length) Apps.open(r.paths[0]);
                            }
                        }
                    }
                }
            }
        }
    }
    ScrollHint { flickable: review; inside: true }
}
