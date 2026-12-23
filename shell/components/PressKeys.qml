import QtQuick
import "../services/keynav.mjs" as Nav

Item {
    id: keys
    required property KeyPath path
    signal used()
    Keys.onPressed: e => {
        if (!Nav.activates(e.key) || Nav.chorded(e.modifiers) || !keys.path.route(e)) return;
        keys.used();
        e.accepted = true;
    }
}
