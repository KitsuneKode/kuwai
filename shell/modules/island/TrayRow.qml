// The system tray (StatusNotifierItem: Discord, Steam, nm-applet…): click to
// open the app (its menu when nothing comes of it), right click for its own
// menu, middle click for its secondary action, scroll passes through.
// Icons are monochrome-quiet until hovered.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs.config
import qs.components
import "../../services/trayClick.mjs" as TrayClick

Row {
    id: tray
    required property var window          // the island's window, to anchor menus
    property int iconSize: 16
    spacing: 10

    Repeater {
        // Applets the island already does better (Wi-Fi, Bluetooth, drives)
        // are hidden here; they keep running for what only they provide
        // (nm-applet's password prompts, blueman's pairing agent).
        model: SettledModel { source: SystemTray.items.values.filter(i => i && !/nm-applet|network|blueman|bluetooth|udiskie/i.test((i.id || "") + " " + (i.title || ""))); comparisonMode: ObjectComparison.Identity }
        Item {
            id: it
            required property var modelData
            width: tray.iconSize; height: tray.iconSize
            function toggleMenu() { if (it.modelData.hasMenu) menu.open = !menu.open; }
            property string activeWas: ""
            property int windowsWas: 0
            function windowNow() { return Hyprland.activeToplevel ? String(Hyprland.activeToplevel.address) : ""; }
            function leftClick() {
                if (TrayClick.leftClick(it.modelData) === "menu") { it.toggleMenu(); return; }
                it.activeWas = it.windowNow();
                it.windowsWas = Hyprland.toplevels.values.length;
                it.modelData.activate();
                if (it.modelData.hasMenu && !it.modelData.onlyMenu) answer.restart();
            }
            Timer {
                id: answer
                interval: Theme.trayAnswerMs
                onTriggered: {
                    const classes = Hyprland.toplevels.values.map(t => t.lastIpcObject ? String(t.lastIpcObject.class || "") : "");
                    const cat = it.modelData.category;
                    if (TrayClick.menuInstead(it.modelData, { app: cat === Category.ApplicationStatus || cat === Category.Communications,
                                                              moved: it.windowNow() !== it.activeWas || Hyprland.toplevels.values.length !== it.windowsWas,
                                                              windowed: TrayClick.ownsWindow(it.modelData, classes) }))
                        menu.open = true;
                }
            }
            IconImage {
                anchors.fill: parent
                source: it.modelData.icon
                asynchronous: true
                opacity: area.containsMouse ? 1 : 0.8
                Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
            }
            // Our own menu (the theme's glass and accent), not Qt's native one.
            TrayMenu {
                id: menu
                anchorItem: it
                handle: it.modelData.menu
                window: tray.window
                anchorHovered: area.containsMouse
            }
            MouseArea {
                id: area
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) it.toggleMenu();
                    else if (mouse.button === Qt.MiddleButton) it.modelData.secondaryActivate();
                    else it.leftClick();
                }
                onWheel: wheel => it.modelData.scroll(wheel.angleDelta.y / 120, false)
            }
            // The app's tray icon: its title (from the app), pressing does what a click does.
            Accessible.role: it.modelData.onlyMenu ? Accessible.ButtonMenu : Accessible.Button
            Accessible.name: it.modelData.tooltipTitle || it.modelData.title || it.modelData.id || "Tray item"
            Accessible.description: it.modelData.hasMenu && !it.modelData.onlyMenu ? "Has a menu (right-click)" : ""
            Accessible.onPressAction: it.leftClick()
        }
    }
}
