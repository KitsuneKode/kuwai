import QtQuick
import qs.config
import qs.components

Rectangle {
    id: pill
    property string text
    implicitWidth: words.implicitWidth + Theme.s2 * 2
    implicitHeight: Theme.sp(18)
    width: implicitWidth
    height: implicitHeight
    radius: height / 2
    color: Theme.wash(2)
    border.width: 1
    border.color: Theme.edge(1)
    Accessible.ignored: true
    Label {
        id: words
        anchors.centerIn: parent
        text: pill.text
        size: Theme.tCaption
        weight: Theme.wSemibold
        compact: true
        extraTracking: 0.4
        color: Theme.textSecondary
    }
}
