// A keyboard key as a PC keyboard prints it: a small rounded cap with the
// key's name (Super, Ctrl, Alt, Shift, Esc, Tab), or its symbol where the
// keyboard prints one (↵ ⌫ ↑ ↓ ← →), centred, never narrower than it is tall.
//
//   KeyCap { text: "↵" }    KeyCap { text: "super" }   (shown as Super; "⌘" and "Cmd" too)
import QtQuick
import qs.config
import "../services/keychord.mjs" as KC

Rectangle {
    id: cap
    property string text
    property int size: Theme.tCaption
    readonly property string glyph: KC.capLabel(text)
    readonly property bool word: glyph.length > 1

    height: size + 9
    width: Math.max(height, label.implicitWidth + (word ? 10 : 6))
    radius: Theme.innerRadius(Theme.r1, 3)
    color: Theme.wash(2)
    border.width: 1
    border.color: Theme.edge(1)

    // A hairline of light along the bottom edge: the cap reads as raised.
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
        height: 1
        radius: 0.5
        color: Theme.shadow(0.25)
    }

    Label {
        id: label
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -0.5
        text: cap.glyph
        size: cap.size
        weight: cap.word ? Theme.wMedium : Theme.wSemibold
        color: Theme.textSecondary
    }
}
