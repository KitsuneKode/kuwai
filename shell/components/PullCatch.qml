import QtQuick

Item {
    id: net
    required property MeltPull pull
    z: 100
    anchors.fill: parent
    visible: pull.loose || hand.active
    PullHandler { id: hand; pull: net.pull }
}
