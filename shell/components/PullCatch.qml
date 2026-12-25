import QtQuick

Item {
    id: net
    required property Pull pull
    z: 100
    anchors.fill: parent
    visible: pull.loose || hand.active
    PullHandler { id: hand; pull: net.pull }
}
