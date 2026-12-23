import QtQuick
import "../services/keynav.mjs" as Nav

Item {
    id: keys
    property bool live: true
    property bool vertical: false
    property real step: 1
    property real bigStep: 10
    signal stepped(real by)
    signal ended(bool last)
    Keys.onPressed: e => {
        if (!keys.live || Nav.chorded(e.modifiers)) return;
        const by = e.modifiers & Qt.ShiftModifier ? keys.bigStep : keys.step;
        if (e.key === (keys.vertical ? Qt.Key_Up : Qt.Key_Right)) keys.stepped(by);
        else if (e.key === (keys.vertical ? Qt.Key_Down : Qt.Key_Left)) keys.stepped(-by);
        else if (e.key === Qt.Key_PageUp) keys.stepped(keys.bigStep);
        else if (e.key === Qt.Key_PageDown) keys.stepped(-keys.bigStep);
        else if (e.key === Qt.Key_Home || e.key === Qt.Key_End) keys.ended(e.key === Qt.Key_End);
        else return;
        e.accepted = true;
    }
}
