import QtQuick
import QtQuick.Window
import Quickshell.Io
import qs.config
import qs.services
import qs.modules.island

Item {
    id: bench
    implicitWidth: Theme.panelM
    implicitHeight: Theme.panelS
    property real began
    property int before
    property bool measured: false
    FileView {
        id: statusFile
        path: "/proc/self/status"
        blockLoading: true
        blockAllReads: true
    }
    function memory() {
        statusFile.reload();
        return Number(/VmRSS:\s+(\d+)/.exec(statusFile.text())[1]);
    }
    Component.onCompleted: {
        before = memory();
        began = Date.now();
        content.setSource("BucketsPanel.qml");
    }
    Loader { id: content; anchors.fill: parent }
    Connections {
        target: bench.Window.window
        function onFrameSwapped() {
            if (!bench.measured && content.item?.page?.total === 5000 && content.item.selected) {
                bench.measured = true;
                const ms = Date.now() - bench.began;
                console.log("BUCKET_OPEN", ms, "ms", bench.before, "to", bench.memory(), "KiB");
                PhoneTransfer.receivedText({ state: "done", sender: "Test", text: "https://a.example https://b.example" });
            }
        }
    }
    Connections {
        target: PhoneTransfer
        function onDetailChanged() {
            const batch = PhoneTransfer.detail.bucket;
            if (batch?.key === "inbox") PhoneTransfer.saveBucket({ op: "move", from: batch.key, ids: batch.ids, key: "templates" });
            else if (batch?.key === "templates") console.log("BUCKET_MOVED", batch.label);
        }
    }
}
