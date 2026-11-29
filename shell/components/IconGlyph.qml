import QtQuick

Text {
    textFormat: Text.PlainText
    renderType: Text.NativeRendering
    anchors.centerIn: parent
    font.hintingPreference: Font.PreferNoHinting
    Accessible.ignored: true
}
