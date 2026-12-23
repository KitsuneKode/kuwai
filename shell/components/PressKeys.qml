import QtQuick
import "../services/keynav.mjs" as Nav

Item {
    id: keys
    property Item scope: parent
    property bool arrows: false
    property KeyPath path: KeyPath { scope: keys.scope }
    Keys.onPressed: e => {
        const press = Nav.activates(e.key) && !(e.modifiers & Qt.ShiftModifier);
        if ((press || (keys.arrows && (Nav.direction(e.key) || Nav.tabStep(e.key, e.modifiers)))) && keys.path.route(e)) e.accepted = true;
    }
}
