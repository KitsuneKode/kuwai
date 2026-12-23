import QtQuick
import qs.config
import qs.components

Item {
    id: digits
    required property Item clock
    property string text
    readonly property font face: label.font
    readonly property real capH: clock.cap
    readonly property rect inkBox: Qt.rect(ink.tightBoundingRect.x, label.y + label.baselineOffset + ink.tightBoundingRect.y, ink.tightBoundingRect.width, ink.tightBoundingRect.height)
    width: label.implicitWidth - label.font.letterSpacing
    height: clock.cap
    TextMetrics { id: ink; text: label.text; font: label.font }
    Label {
        id: label
        text: digits.text
        y: -baselineOffset - digits.clock.glyphTop
        transformed: true
        color: digits.clock.ink
        weight: digits.clock.weight
        font.family: digits.clock.family
        font.pixelSize: Math.max(1, digits.clock.px)
        font.letterSpacing: digits.clock.tightness * digits.clock.px
    }
}
