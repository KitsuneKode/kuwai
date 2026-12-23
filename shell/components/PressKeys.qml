import QtQuick
import "../services/keynav.mjs" as Nav

Item {
    id: keys
    property Item scope: parent
    property bool arrows: false
    property var command: null
    property var release: null
    property KeyPath path: KeyPath { scope: keys.scope }
    Keys.onPressed: e => {
        if (keys.command && keys.command(e)) { e.accepted = true; return; }
        const press = Nav.activates(e.key) && !(e.modifiers & Qt.ShiftModifier);
        if ((press || (keys.arrows && (Nav.direction(e.key) || Nav.tabStep(e.key, e.modifiers)))) && keys.path.route(e)) e.accepted = true;
    }
    Keys.onReleased: e => { if (keys.release && keys.release(e)) e.accepted = true; }
}
