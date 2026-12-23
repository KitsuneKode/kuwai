import QtQuick
import qs.config
import qs.services

MouseArea {
    id: musicTap
    required property var rest
    anchors.centerIn: parent
    width: Math.max(Theme.hitMin, parent.width + 2 * Theme.s1)
    height: Math.max(Theme.hitMin, parent.height + 2 * Theme.s1)
    Accessible.role: Accessible.Button
    Accessible.name: "Now playing: " + (Media.active ? (Media.title(Media.active) || "Unknown") : "")
    Accessible.onPressAction: Island.open("media", rest.bar.screenName, "pointer", "island")
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    cursorShape: Qt.PointingHandCursor
    onContainsMouseChanged: { rest.musicHovers += containsMouse ? 1 : -1; if (containsMouse) peek.restart(); else peek.stop(); }
    Component.onDestruction: if (containsMouse) rest.musicHovers = Math.max(0, rest.musicHovers - 1)
    Timer { id: peek; interval: Settings.hoverDelay; onTriggered: if (Island.panel === "") Island.preview("media", rest.bar.screenName) }
    onClicked: mouse => {
        peek.stop();
        if (mouse.button === Qt.RightButton) Live.actOn("music", null);
        else if (mouse.button === Qt.MiddleButton) Media.dismiss();
        else if (mouse.modifiers & Qt.ControlModifier) { Island.close(); Media.goTo(); }
        else Island.open("media", rest.bar.screenName, "pointer", "island");
    }
}
