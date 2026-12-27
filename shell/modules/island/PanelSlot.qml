import QtQuick
import qs.services

FocusScope {
    id: slot
    required property var place
    required property bool current
    property bool inStrip: false
    readonly property Item view: place?.slot === slot ? place.item : null
    readonly property bool holdOpen: view?.holdOpen === true
    readonly property var keyMap: view?.keyMap || null
    implicitWidth: view?.implicitWidth || 0
    implicitHeight: view?.implicitHeight || 0
    focus: true
    function claim() { if (current && place) place.slot = slot; }
    function reopened() { claim(); if (view?.reopened) view.reopened(); }
    onCurrentChanged: claim()
    onPlaceChanged: claim()
    Component.onCompleted: claim()
    Component.onDestruction: if (place?.slot === slot) place.slot = null
}
