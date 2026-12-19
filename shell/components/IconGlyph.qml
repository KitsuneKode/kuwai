import QtQuick
import qs.config

Text {
    textFormat: Text.PlainText
    renderType: font.pixelSize * Theme.pixelRatio(this) >= Theme.glyphL || rotation !== 0 ? Text.CurveRendering : Text.NativeRendering
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    font.hintingPreference: Font.PreferNoHinting
    Accessible.ignored: true
}
