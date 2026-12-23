import QtQuick
import qs.config
import qs.components

Item {
    id: menu
    required property Item host
    required property Item bounds
    property Item anchorItem: null
    property real scroll: 0

    readonly property bool floats: true
    readonly property bool open: host.slash !== null && anchorItem !== null && host.slashItems.length > 0
    readonly property real rowH: Theme.sp(32)
    readonly property real cardW: Math.min(Theme.sp(240), bounds.width - Theme.s2 * 2)
    readonly property real cardH: Math.min(rows.contentHeight + Theme.s1 * 2, Math.max(rowH * 3, bounds.height - Theme.s2 * 2))
    readonly property point spot: {
        scroll;
        if (!anchorItem) return Qt.point(0, 0);
        const r = anchorItem.cursorRectangle;
        const p = anchorItem.mapToItem(bounds, r.x, r.y);
        return Qt.point(p.x, p.y + r.height);
    }

    x: Math.max(Theme.s2, Math.min(spot.x - Theme.s2, bounds.width - cardW - Theme.s2))
    y: spot.y + Theme.s1 + cardH <= bounds.height ? spot.y + Theme.s1 : Math.max(0, spot.y - (anchorItem ? anchorItem.cursorRectangle.height : 0) - Theme.s1 - cardH)
    z: 20
    width: cardW
    height: cardH
    visible: open
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    Elevation { target: menu; radius: Theme.r2; strength: 0.5 }
    GlassCard {
        anchors.fill: parent
        level: "solid"
        radius: Theme.r2
        edgeColor: Theme.menuEdge
    }
    ListView {
        id: rows
        anchors { fill: parent; margins: Theme.s1 }
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        model: menu.host.slashItems
        currentIndex: menu.host.slashPick
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
        delegate: Item {
            id: entry
            required property var modelData
            required property int index
            readonly property bool lit: index === menu.host.slashPick
            width: ListView.view.width
            height: menu.rowH
            Rectangle {
                anchors.fill: parent
                radius: Theme.innerRadius(Theme.r2, Theme.s1)
                color: entry.lit ? Theme.tint(Theme.accent, Theme.tintChip) : "transparent"
            }
            Icon {
                id: glyph
                x: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
                name: entry.modelData.icon
                size: Theme.sp(Theme.glyphS)
                color: entry.lit ? Theme.accent : Theme.textSecondary
            }
            Label {
                anchors { left: glyph.right; leftMargin: Theme.s2; right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: entry.modelData.label
                size: Theme.tSub
                color: Theme.textPrimary
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: menu.host.slashPick = entry.index
                onClicked: menu.host.pickSlash(entry.modelData.kind)
            }
            Accessible.role: Accessible.MenuItem
            Accessible.name: entry.modelData.label
            Accessible.selected: entry.lit
            Accessible.onPressAction: menu.host.pickSlash(entry.modelData.kind)
        }
    }
    ScrollFade { flickable: rows }
    Accessible.role: Accessible.PopupMenu
    Accessible.name: "Turn into"
}
