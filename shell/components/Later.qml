import QtQuick

Loader {
    property bool wanted: false
    active: false
    onWantedChanged: if (wanted) active = true
}
