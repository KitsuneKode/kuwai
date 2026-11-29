import QtQuick
import qs.config
import qs.components
import qs.services
import qs.components.ui as Ui

FocusScope {
    id: wrap
    property string tab: "projects"
    readonly property bool showTabs: Sweep.alive
    readonly property real maxH: Math.min(Theme.panelMaxH, Theme.screenSize(Screen, "height", 1080) - Theme.s5) - Theme.s5 - Theme.s4 - Theme.sp(34)
    implicitWidth: Theme.panelS
    implicitHeight: Math.min(maxH, (showTabs ? tabBar.height + Theme.s3 : 0) + panel.implicitHeight)
    focus: true

    Segmented {
        id: tabBar
        visible: wrap.showTabs
        x: Theme.s4 + Theme.s1
        y: Theme.s3
        width: wrap.width - (Theme.s4 + Theme.s1) * 2
        options: [{ id: "projects", label: "Projects" }, { id: "space", label: "Space" }]
        current: wrap.tab
        onPicked: id => wrap.tab = id
    }

    Ui.DeclarativePanel {
        id: panel
        focus: true
        y: wrap.showTabs ? tabBar.y + tabBar.height : 0
        width: wrap.width
        model: wrap.tab === "space" ? Sweep.spacePanel : Sweep.panel
        maxHeight: wrap.maxH - y
        keyHints: Island.via === "key" && rows.length > 0 ? [["↑↓", "Project"], ["←→", "Part"], ["↵", "Review in Sweep"], ["esc", "Back"]] : []
        readonly property int dwellMs: 1500

        onIntent: (id, rowId, url) => {
            Sweep.markViewed();
            if (Sweep.act(id, rowId, url)) Island.close();
        }
        Keys.onReleased: e => { if (e.key !== Qt.Key_Escape) Sweep.markViewed(); }

        Component.onCompleted: {
            Sweep.opened(!Island.previewing);
            if (!Island.previewing) Sweep.markViewed();
        }
        Component.onDestruction: Sweep.closed()
        Connections {
            target: Island
            function onPreviewingChanged() { if (!Island.previewing && panel.visible) Sweep.opened(true); }
        }
        Timer { interval: panel.dwellMs; running: Island.previewing && panel.visible; onTriggered: Sweep.markViewed() }
    }
}
