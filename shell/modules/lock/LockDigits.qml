import QtQuick
import qs.config
import qs.components

Label {
    required property Item clock
    transformed: true
    color: clock.ink
    weight: clock.weight
    font.family: clock.family
    font.pixelSize: Math.max(1, clock.px)
    font.letterSpacing: clock.tightness * clock.px
}
