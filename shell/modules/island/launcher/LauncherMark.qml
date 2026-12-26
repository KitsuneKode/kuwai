import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components.ui
import qs.services
import "../../../services/tileMarks.mjs" as Marks
import "../../../services/shortcutMeta.mjs" as SM

Item {
    id: lead
    property var entry: null
    readonly property var what: entry || ({})
    readonly property bool live: !!entry
    property int size: Theme.rowMark
    readonly property bool bind: what.kind === "bind"
    readonly property var meta: bind ? SM.iconOf(what) : null
    readonly property var mark: pictured || !live ? null : Marks.markOf(what, meta)
    readonly property string app: {
        if (what.icon) return NotifAdapters.iconSource(what.icon);
        const names = meta ? meta.apps : what.kind === "action" && what.name === "T3 Code" ? ["t3code"] : [];
        for (const name of names) { const found = NotifAdapters.entryIcon(name); if (found) return found; }
        return "";
    }
    property string failed: ""
    function drop(art) { failed = art; }
    readonly property bool pictured: app !== "" && failed !== app
    readonly property string art: mark?.brand ? mark.brand === "shazam" ? AgentArt.tiles + "shazam.svg" : mark.brand.startsWith("kuwai-") ? "file://" + Paths.root + "/system/icons/hicolor/scalable/apps/" + mark.brand + ".svg" : AgentArt.tile(mark.brand) : ""

    width: size
    height: size

    Loader {
        anchors.fill: parent
        active: lead.live
        sourceComponent: lead.pictured ? picture : lead.art && lead.failed !== lead.art ? brand : lead.mark?.plain ? plate : tile
    }
    Component {
        id: picture
        IconImage {
            source: Theme.mark(lead.app)
            asynchronous: true
            mipmap: true
            onStatusChanged: if (status === Image.Error) lead.failed = lead.app
        }
    }
    Component {
        id: brand
        Image {
            source: lead.art
            sourceSize: Qt.size(Math.round(lead.size * Theme.pixelRatio(this)), Math.round(lead.size * Theme.pixelRatio(this)))
            onStatusChanged: if (status === Image.Error) Qt.callLater(lead.drop, lead.art)
        }
    }
    Component {
        id: tile
        MarkTile {
            size: lead.size
            icon: lead.mark?.icon || ""
            letter: lead.mark?.letter || ""
            tone: lead.mark?.tone || "graphite"
        }
    }
    Component {
        id: plate
        Rectangle {
            radius: Theme.r1
            color: Theme.pill
            border.width: 1
            border.color: Theme.edge(1)
            Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: lead.what.glyph || ""
                font.family: lead.what.kind === "emoji" ? "Noto Color Emoji" : lead.what.kind === "symbol" ? Theme.fontText : Theme.fontGlyph
                font.pixelSize: Math.round((lead.what.kind === "emoji" ? Theme.glyphL : lead.what.kind === "symbol" ? Theme.tTitle3 : Theme.glyphM) * lead.size / Theme.rowMark)
                color: Theme.textPrimary
            }
        }
    }
}
