import QtQuick
import Quickshell

ScriptModel {
    id: model
    property var source: []
    property bool settled: true
    values: []
    onSourceChanged: { settled = false; Qt.callLater(model.settle); }
    Component.onCompleted: settle()
    function settle() {
        const s = source;
        values = s && typeof s.length === "number" ? Array.prototype.filter.call(s, x => x !== null && x !== undefined) : [];
        settled = true;
    }
}
