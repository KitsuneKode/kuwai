import QtQuick
import qs.components.ui
import qs.services

Button {
    id: move
    required property string panel
    required property bool windowed
    kind: "quiet"
    icon: windowed ? "arrows-in" : "arrow-square-out"
    label: windowed ? "Back to the notch" : "Open in a window"
    readonly property var hint: ({ k: ["Ctrl", "Shift", "O"], t: label })
    onClicked: {
        const place = Island.places[panel];
        if (place) windowed ? place.dock() : place.detach();
    }
}
