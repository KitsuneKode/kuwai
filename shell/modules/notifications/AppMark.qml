import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services

ClippingRectangle {
    id: mark
    property var entry: ({})
    width: Theme.sp(18); height: width; radius: Math.round(width * 0.28)
    color: Theme.platter
    Image {
        id: appIcon
        anchors.fill: parent
        source: Theme.mark(NotifAdapters.resolveIcon(mark.entry))
        sourceSize: Qt.size(36, 36)
        asynchronous: true
        smooth: true
        mipmap: true
    }
    Label {
        visible: appIcon.status !== Image.Ready
        anchors.centerIn: parent
        text: (Array.from(String(mark.entry && mark.entry.app || "").trim())[0] || "?").toUpperCase()
        size: Theme.tFootnote; weight: Theme.wSemibold
        color: Theme.textSecondary
    }
}
