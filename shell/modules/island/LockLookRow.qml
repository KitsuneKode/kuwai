import QtQuick
import qs.config
import qs.components
import "../lock/lockFaces.mjs" as Faces

SettingsRow {
    id: line
    property string face: "quiet"
    property string part: ""
    property var disabled: []
    readonly property var look: Faces.lookOf(face, Settings.lockFaceLook)
    readonly property var picks: Faces.choices(part, look)
    readonly property bool switched: picks.length === 2 && picks[0].id === "on"
    function put(value) { Settings.set("lockFaceLook", Faces.tweak(Settings.lockFaceLook, face, part, value)); }
    visible: Faces.faceOf(face).rows.indexOf(part) >= 0
    altered: Faces.changes(Settings.lockFaceLook, face)[part] !== undefined
    onRestored: put(Faces.faceOf(face).look[part])
    Toggle {
        visible: line.switched
        label: line.label
        on: line.look[line.part] === "on"
        onToggled: line.put(on ? "off" : "on")
    }
    Segmented {
        visible: !line.switched
        label: line.label
        options: line.switched ? [] : line.picks.map(c => ({ id: c.id, label: c.label, disabled: line.disabled.indexOf(c.id) >= 0 }))
        current: line.look[line.part]
        onPicked: id => line.put(id)
    }
}
