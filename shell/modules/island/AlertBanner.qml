// A warning grown out of the island (services/Alerts): a mark in the
// alert's colour (amber warn, red crit; info is calm frosted glass with an
// accent mark), what's wrong, the detail, and a way in. Tap the text to expand.
import QtQuick
import qs.config
import qs.components
import qs.services

Item {
    id: banner
    required property var alert
    required property var bar
    property bool expanded: false
    width: Theme.cardW
    implicitHeight: expanded ? Math.min(Theme.sp(140), Theme.sp(76) + Math.max(Theme.sp(40), detailScroll.contentHeight + 8))
                             : Math.max(Theme.sp(72), copyCol.implicitHeight + Theme.s5)
    readonly property bool roomy: Theme.textScale >= 1.5
    readonly property bool calm: !!alert && alert.level === "info"
    readonly property color tone: !alert ? Theme.orange : alert.level === "crit" ? Theme.red : calm ? Theme.accent : Theme.orange

    HoverHandler { onHoveredChanged: Alerts.held = hovered || Island.cardKeys }
    readonly property bool canExpand: !!banner.alert && !!banner.alert.detail && (detailLine.truncated || banner.expanded)
    function goIn(how) {
        Alerts.dismiss();
        Island.open(banner.alert && banner.alert.panel ? banner.alert.panel : "system", banner.bar.screenName, how, "island");
    }
    function focusFirst() { if (Island.cardKeys && visible) go.forceActiveFocus(Qt.TabFocusReason); }
    Connections { target: Island; function onCardKeysChanged() { if (Island.cardKeys) Qt.callLater(banner.focusFirst); } }
    Component.onCompleted: if (Island.cardKeys) Qt.callLater(banner.focusFirst)
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Escape) Island.cardKeys = false;
        else if (e.key === Qt.Key_Left && go.activeFocus && copy.activeFocusOnTab) copy.forceActiveFocus(Qt.TabFocusReason);
        else if (e.key === Qt.Key_Right && copy.activeFocus) go.forceActiveFocus(Qt.TabFocusReason);
        else return;
        e.accepted = true;
    }

    Rectangle {
        id: mark
        x: 18
        anchors.top: expanded ? parent.top : undefined
        anchors.topMargin: 14
        anchors.verticalCenter: expanded ? undefined : parent.verticalCenter
        width: Theme.sp(38); height: width; radius: Theme.r2
        color: banner.calm ? Theme.wash(3) : Theme.tint(banner.tone, 0.2)
        border.width: 1
        border.color: banner.calm ? Theme.edge(2) : Qt.alpha(banner.tone, 0.35)
        Icon { anchors.centerIn: parent; nerd: banner.alert ? banner.alert.glyph : ""; size: Theme.sp(Theme.glyphM); color: banner.calm ? Theme.accentText : Qt.lighter(banner.tone, 1.15) }
    }
    Item {
        id: copy
        anchors {
            left: mark.right; leftMargin: 12
            right: go.left; rightMargin: 12
            top: expanded ? mark.top : undefined
            verticalCenter: expanded ? undefined : parent.verticalCenter
        }
        // Always the column's height: an Item with no height centres its top
        // edge, so the text hung below the mark.
        height: copyCol.implicitHeight
        TapHandler {
            onTapped: {
                if (!banner.alert || !banner.alert.detail || (!detailLine.truncated && !banner.expanded)) return;
                banner.expanded = !banner.expanded;
            }
        }
        activeFocusOnTab: Island.cardKeys && banner.canExpand
        Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { banner.expanded = !banner.expanded; e.accepted = true; } }
        FocusRing { cornerRadius: Theme.r1 }
        Accessible.role: Accessible.Button
        Accessible.name: banner.alert ? banner.alert.title : ""
        Accessible.description: banner.alert ? banner.alert.detail || "" : ""
        Accessible.expandable: banner.canExpand
        Accessible.expanded: banner.expanded
        Accessible.onPressAction: if (banner.canExpand) banner.expanded = !banner.expanded
        Column {
            id: copyCol
            width: parent.width
            spacing: expanded ? 4 : 2
            Label { width: parent.width; elide: Text.ElideRight; wrapMode: banner.roomy ? Text.Wrap : Text.NoWrap; maximumLineCount: banner.roomy ? 2 : 1
                    text: banner.alert ? banner.alert.title : ""; size: Theme.tCallout; weight: Theme.wSemibold }
            Label {
                id: detailLine
                visible: !banner.expanded && text !== ""
                width: parent.width; elide: Text.ElideRight
                wrapMode: banner.roomy ? Text.Wrap : Text.NoWrap; maximumLineCount: banner.roomy ? 2 : 1
                text: banner.alert ? banner.alert.detail || "" : ""
                size: Theme.tSub; color: Theme.textSecondary
            }
            Item {
                visible: banner.expanded && !!banner.alert && !!banner.alert.detail
                width: parent.width
                height: Math.min(Theme.sp(52), detailScroll.contentHeight)
                clip: true
                Flickable {
                    id: detailScroll
                    anchors.fill: parent
                    contentHeight: detailLbl.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    Label {
                        id: detailLbl
                        width: detailScroll.width
                        wrapMode: Text.Wrap
                        text: banner.alert ? banner.alert.detail : ""
                        size: Theme.tSub; lineHeight: 1.35; color: Theme.textSecondary
                    }
                }
            }
            Label {
                // Only when there is more to read than the line shows.
                visible: !banner.expanded && detailLine.truncated
                text: "Tap for more"
                size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
            }
        }
    }
    Rectangle {
        id: go
        anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
        height: Theme.sp(28); radius: Theme.r2
        width: goLabel.implicitWidth + 22
        color: banner.calm ? (goArea.containsMouse ? Theme.wash(4) : Theme.wash(2)) : goArea.containsMouse ? Theme.tint(banner.tone, 0.35) : Theme.tint(banner.tone, 0.2)
        border.width: 1
        border.color: banner.calm ? Theme.edge(2) : Qt.alpha(banner.tone, 0.35)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        Label { id: goLabel; anchors.centerIn: parent; text: banner.alert && banner.alert.action ? banner.alert.action : "Details"; size: Theme.tSub; weight: Theme.wMedium; color: Theme.textPrimary }
        MouseArea {
            id: goArea
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: banner.goIn("pointer")
        }
        activeFocusOnTab: Island.cardKeys
        Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Island.cardKeys = false; banner.goIn("key"); e.accepted = true; } }
        FocusRing {}
        Accessible.role: Accessible.Button
        Accessible.name: banner.alert && banner.alert.action ? banner.alert.action : "Details"
        Accessible.onPressAction: banner.goIn("pointer")
    }
}
