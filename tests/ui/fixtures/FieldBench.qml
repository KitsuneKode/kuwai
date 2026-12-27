import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui

Item {
    id: bench
    property string mode: "selected"
    implicitWidth: Theme.panelS
    implicitHeight: Theme.sp(86)
    Label {
        anchors { left: sample.left; bottom: sample.top; bottomMargin: Theme.s1 }
        text: "Your current password"
        size: Theme.tSub
    }
    Ui.Field {
        id: sample
        anchors { left: parent.left; right: parent.right; margins: Theme.s4; bottom: parent.bottom }
        secret: true
        allowReveal: true
        agentHidden: true
        placeholder: "Current password"
        text: "Sample only"
        function part(node) {
            if (node.caps !== undefined && node.editor !== undefined) return node;
            for (const child of node.children) {
                const found = part(child);
                if (found) return found;
            }
            return null;
        }
    }
    Component.onCompleted: Qt.callLater(() => {
        sample.take();
        const tools = sample.part(sample);
        if (!tools) throw new Error("Missing password controls");
        if (mode === "caps") tools.caps = true;
        if (mode === "shown") tools.revealed = true;
        if (mode === "selected") tools.editor.selectAll();
    })
}
