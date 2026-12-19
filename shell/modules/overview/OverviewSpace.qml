import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.components
import "overview.mjs" as Lay

Item {
    id: tile
    required property int modelData
    property var view
    readonly property var space: view.spaceById(modelData) || ({ id: modelData, name: "", monitor: "", group: "mine", count: 0 })
    readonly property bool current: space.id === view.viewWs
    readonly property bool keyed: current && view.focusZone === "spaces"
    readonly property bool lead: view.leadsGroup(space)
    readonly property var smon: view.monitorNamed(space.monitor) || view.mon
    readonly property bool dim: view.filter !== "" && !view.matchCount[space.id]
    readonly property string label: view.tileText(space)

    width: view.tileW + (lead ? view.leadW : 0)
    height: view.tileH + view.tileLabelH
    Component.onCompleted: view.tiles[modelData] = tile
    Component.onDestruction: if (view && view.tiles[modelData] === tile) delete view.tiles[modelData]

    Rectangle {
        visible: tile.lead
        x: view.leadW / 2 - width / 2
        y: view.tileH * 0.15
        width: 1
        height: view.tileH * 0.7
        color: Theme.wash(3)
    }
    GlassCard {
        id: frame
        x: tile.lead ? view.leadW : 0
        width: view.tileW
        height: view.tileH
        radius: Theme.r1
        tint: tile.current ? Theme.glassTintElevated : Theme.glassTint
        clip: true
        opacity: tile.dim ? 0.4 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }

        Repeater {
            model: SettledModel { source: view.drawn ? view.thumbsOf(tile.space) : []; comparisonMode: ObjectComparison.Identity }
            delegate: ScreencopyView {
                required property string modelData
                readonly property var rec: view.byAddr[modelData] || null
                readonly property real k: frame.width / Math.max(1, tile.smon.w)
                visible: !!rec
                x: rec ? (rec.at[0] - tile.smon.x) * k : 0
                y: rec ? (rec.at[1] - tile.smon.y) * k : 0
                z: rec ? Lay.stackLevel(rec) : 0
                width: rec ? rec.size[0] * k : 0
                height: rec ? rec.size[1] * k : 0
                captureSource: view.here && rec && rec.t ? rec.t.wayland : null
                live: false
            }
        }
        Icon {
            visible: tile.space.id < 0 && !tile.space.count
            anchors.centerIn: parent
            name: Lay.specialInfo(tile.space.name).icon
            size: Theme.sp(Theme.glyphL)
            color: Theme.textSecondary
        }
        Rectangle {
            anchors.fill: parent
            radius: frame.radius
            color: "transparent"
            border.width: tile.keyed || drop.containsDrag ? 2 : 1
            border.color: drop.containsDrag || tile.keyed ? Theme.accent : tile.current ? Qt.alpha(Theme.accent, 0.6) : tileHover.hovered ? Theme.edge(4) : Theme.edge(1)
        }
    }
    Row {
        anchors.horizontalCenter: frame.horizontalCenter
        anchors.bottom: parent.bottom
        spacing: Theme.s1
        Icon {
            id: spaceIcon
            visible: tile.space.id < 0
            anchors.verticalCenter: parent.verticalCenter
            name: Lay.specialInfo(tile.space.name).icon
            size: Theme.sp(Theme.glyphS)
            color: tile.current ? Theme.textPrimary : Theme.textSecondary
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, view.tileW - (spaceIcon.visible ? spaceIcon.width + parent.spacing : 0)))
            elide: Text.ElideRight
            text: tile.label
            size: Theme.tFootnote
            weight: tile.current ? Theme.wMedium : Theme.wRegular
            color: tile.current ? Theme.textPrimary : tile.dim ? Theme.textTertiary : Theme.textSecondary
        }
    }
    HoverHandler { id: tileHover; cursorShape: Qt.PointingHandCursor }
    MouseArea { anchors.fill: frame; onClicked: view.goSpace(tile.space) }
    DropArea {
        id: drop
        anchors.fill: frame
        keys: ["kuwai-window"]
        onDropped: d => { if (d.source && d.source.rec) view.moveWindow(d.source.rec, tile.space); }
    }
    Accessible.role: Accessible.PageTab
    Accessible.name: view.spaceName(tile.space)
    Accessible.description: tile.space.count === 1 ? "1 window" : tile.space.count + " windows"
    Accessible.selected: tile.current
    Accessible.onPressAction: view.goSpace(tile.space)
}
