import QtQuick
import Quickshell
import Quickshell.Io
import "../../services/lockMarker.mjs" as Marker

Scope {
    id: root
    required property string path
    property var marker: Marker.initial()

    function request(locked) {
        marker = Marker.request(marker, locked);
        flush();
    }

    function flush() {
        const write = Marker.next(marker);
        if (!write) return;
        marker = Marker.started(marker, write);
        writer.command = write.locked
            ? ["sh", "-c", 'mkdir -p "$(dirname "$1")" && : > "$1"', "sh", root.path]
            : ["rm", "-f", "--", root.path];
        writer.running = true;
    }

    Process {
        id: writer
        onExited: code => { if (code !== 0) console.warn("lock marker could not be updated"); }
        onRunningChanged: {
            if (running) return;
            root.marker = Marker.finished(root.marker);
            Qt.callLater(root.flush);
        }
    }
}
