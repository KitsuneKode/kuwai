import QtQuick
import qs.config
import qs.components

FluidHighlight {
    id: light
    property bool pressed: false
    radius: Theme.r1
    instant: true
    fill: pressed ? Theme.wash(3) : Theme.wash(2)
    edge: Theme.menuEdge
}
