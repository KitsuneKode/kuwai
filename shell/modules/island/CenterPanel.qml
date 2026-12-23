import QtQuick
import qs.config
import qs.services
import "../notifications"

FocusScope {
    id: panel

    property string query: ""
    property bool inStrip: false
    readonly property string headerMeta: inStrip && Notifs.unread > 0 ? Notifs.unread + " unread" : ""
    readonly property alias notifications: content.notifications

    implicitWidth: Theme.panelS
    implicitHeight: Math.round(Math.min(Island.room(inStrip), Math.max(300, content.wantH)))

    CenterHost { id: host; open: true; inIsland: true; ui: content }

    CenterContent {
        id: content
        anchors.fill: parent
        center: host
        hosting: true
        inStrip: panel.inStrip
    }

    function focusFirstResult() {
        if (!content.searchTucked || !content.search.activeFocus) return false;
        return !!content.display && content.display.focusFirst();
    }

    Component.onCompleted: {
        if (Notifs.centerTab === "notifications") Qt.callLater(() => content.notifications?.applyHandoff());
        if (panel.query !== "") content.search.text = panel.query;
        if (Notifs.centerFocusReply) return;
        content.search.forceActiveFocus();
        if (content.searchTucked) Qt.callLater(panel.focusFirstResult);
    }
}
