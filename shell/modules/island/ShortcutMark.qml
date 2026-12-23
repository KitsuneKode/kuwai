import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/shortcutMeta.mjs" as SM

Rectangle {
    id: mk
    property var entry: null
    readonly property var meta: SM.iconOf(entry || {})
    readonly property string art: {
        if (!entry) return "";
        const b = meta.brand ? Kittymux.brand(meta.brand) : "";
        if (b) return b;
        for (const a of meta.apps) { const s = NotifAdapters.entryIcon(a); if (s) return s; }
        for (const a of meta.apps) { const s = NotifAdapters.iconForApp(a); if (s) return s; }
        return "";
    }
    readonly property bool showsArt: artImg.status === Image.Ready
    width: Theme.sp(24); height: width
    radius: Theme.r1
    color: showsArt ? "transparent" : Theme.wash(1)
    border.width: showsArt ? 0 : 1
    border.color: Theme.edge(0)
    Image {
        id: artImg
        anchors.fill: parent
        visible: mk.showsArt
        source: Theme.mark(mk.art)
        sourceSize: Qt.size(mk.width * 2, mk.height * 2)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true; mipmap: true
    }
    Icon {
        visible: !mk.showsArt
        anchors.centerIn: parent
        name: mk.meta.glyph
        size: Theme.sp(14)
        color: Theme.textSecondary
    }
}
