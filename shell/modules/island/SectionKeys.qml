import QtQuick
import qs.services

Item {
    id: keys
    required property var win
    readonly property bool live: win.panelHere && win.sectioned
    component Seat: Shortcut {
        property int at: 0
        sequence: "Alt+" + (at + 1)
        enabled: keys.live && at < keys.win.sections.length
        onActivated: { Island.noteKey(); Island.via = "key"; Island.switchTo(keys.win.sections[at].id); }
    }
    Seat {}
    Seat { at: 1 }
    Seat { at: 2 }
    Shortcut { sequence: "Alt+Left"; enabled: keys.live; onActivated: { Island.noteKey(); Island.stepSection(keys.win.shownPanel, -1); } }
    Shortcut { sequence: "Alt+Right"; enabled: keys.live; onActivated: { Island.noteKey(); Island.stepSection(keys.win.shownPanel, 1); } }
}
