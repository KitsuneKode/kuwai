pragma Singleton

import QtQuick
import Quickshell

Singleton {
    id: root
    property var store: ({})
    function get(key) { return store[key] === undefined ? null : store[key]; }
    function put(key, value) {
        const next = Object.assign({}, store);
        next[key] = value;
        store = next;
    }
}
