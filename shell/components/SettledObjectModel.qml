import QtQuick
import Quickshell

ScriptModel {
    id: model
    property var candidates: []
    comparisonMode: ObjectComparison.Identity

    function settle() { values = candidates.filter(item => item != null); }
    onCandidatesChanged: Qt.callLater(settle)
}
