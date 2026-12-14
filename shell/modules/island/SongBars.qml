import QtQuick
import qs.config
import qs.services

Row {
    id: bars
    Component.onCompleted: Activities.shazamMeters++
    Component.onDestruction: Activities.shazamMeters--
    height: Theme.sp(20)
    spacing: Theme.s1 / 2
    Accessible.ignored: true
    Repeater {
        model: 9
        Rectangle {
            id: sample
            required property int index
            width: Theme.s1; height: bars.height
            radius: width / 2
            color: Theme.accentText
            transform: Scale {
                origin.y: bars.height / 2
                yScale: Math.max(0.14, Activities.shazamLevels[sample.index] || 0)
            }
        }
    }
}
