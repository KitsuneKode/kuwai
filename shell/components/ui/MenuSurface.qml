import QtQuick
import qs.config
import qs.components

Item {
    id: surface
    property real radius: Theme.r2
    property real strength: 0.5
    property bool within: false
    Elevation { target: surface; radius: surface.radius; strength: surface.strength }
    GlassCard {
        anchors.fill: parent
        level: "menu"
        tint: Qt.alpha(spec.tint, surface.within ? 1 : spec.tint.a)
        radius: surface.radius
        edgeColor: Theme.menuEdge
    }
}
