import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components.ui
import qs.services
import "../../services/tileMarks.mjs" as Marks

Item {
    id: mark
    property var entry: ({})
    readonly property var sources: NotifAdapters.iconChain(entry)
    readonly property string sourceKey: sources.join("\n")
    readonly property var tile: Marks.senderMark(entry && entry.app)
    property int at: 0
    onSourceKeyChanged: at = 0
    width: Theme.sp(20); height: width

    ClippingRectangle {
        anchors.fill: parent
        visible: mark.at < mark.sources.length
        radius: Math.round(width * 0.28)
        color: "transparent"
        Image {
            anchors.fill: parent
            source: Theme.mark(mark.sources[mark.at])
            sourceSize: Qt.size(Math.ceil(mark.width * 2), Math.ceil(mark.width * 2))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            mipmap: true
            onStatusChanged: if (status === Image.Error) Qt.callLater(() => mark.at++)
        }
    }
    MarkTile {
        anchors.fill: parent
        visible: mark.at >= mark.sources.length
        size: Math.round(mark.width)
        icon: mark.tile.icon
        letter: mark.tile.letter
        tone: mark.tile.tone
    }
}
