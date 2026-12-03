import QtQuick
import qs.config
import qs.components
import qs.services
import qs.components.ui as Ui

FocusScope {
    id: wrap
    property bool embedded: false
    property string tab: "projects"
    onTabChanged: tabSpring.replay(0.4)
    Spring { id: tabSpring; tier: Theme.springModerate; target: 1; epsilon: 0.005; Component.onCompleted: settle() }
    readonly property bool showTabs: Sweep.alive && !embedded
    property real room: -1
    readonly property real ownH: Math.min(Theme.panelMaxH, Theme.screenSize(Screen, "height", 1080) - Theme.s5) - Theme.s5 - Theme.s4 - Theme.sp(34)
    readonly property real maxH: room >= 0 ? Math.min(room, ownH) : ownH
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
        opacity: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, tabSpring.value))
        transform: Translate { y: Theme.reduceMotion ? 0 : (1 - Math.max(0, Math.min(1, tabSpring.value))) * Theme.s2 }
        model: wrap.tab === "space" && !wrap.embedded ? Sweep.spacePanel : Sweep.panel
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
