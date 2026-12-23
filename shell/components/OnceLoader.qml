import QtQuick

Loader {
    property bool wanted: false
    property bool met: false
    active: wanted || met
    visible: wanted
    onLoaded: met = true
}
