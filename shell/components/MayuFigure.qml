import QtQuick
import qs.config
import "mayuShape.mjs" as Shapes
import "mayu.mjs" as M

Item {
    id: mayu
    property var figure: Shapes.POSES.rest
    property string tone: "ink"
    property real sway: 0
    property real burst: -1
    property real unit: M.UNIT * Theme.textScale
    readonly property bool bursting: burst >= 0
    readonly property color mood: tone === "listen" ? Theme.dictation.listening : tone === "think" ? Theme.dictation.writing
        : tone === "needs" ? Theme.caution : tone === "done" ? Theme.positive : Theme.ink(1)
    readonly property var parts: Shapes.facets(figure, sway)
    readonly property var sparks: bursting ? Shapes.burst(burst, figure.lift) : []
    implicitWidth: Shapes.SPAN * unit
    implicitHeight: Shapes.TALL * unit

    function pen(points) { return points.map(p => Qt.point(p[0] * unit, p[1] * unit)); }

    MayuFacets {
        x: mayu.width / 2
        art: mayu
        count: Shapes.PARTS
        parts: mayu.parts
    }
    Loader {
        x: mayu.width / 2
        active: mayu.bursting
        sourceComponent: MayuFacets {
            art: mayu
            count: Shapes.SPARKS
            parts: mayu.sparks
        }
    }
}
