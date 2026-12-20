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

Flow {
    id: tray
    required property var window          // the island's window, to anchor menus
    property var activeMenu: null
    property int iconSize: 16
    property int targetSize: iconSize
    readonly property int count: icons.count
    property var items: SystemTray.items.values.filter(i => i && !/nm-applet|network|blueman|bluetooth|udiskie/i.test((i.id || "") + " " + (i.title || "")))
    spacing: 10

    Repeater {
        // Applets the island already does better (Wi-Fi, Bluetooth, drives)
        // are hidden here; they keep running for what only they provide
        // (nm-applet's password prompts, blueman's pairing agent).
        id: icons
        model: SettledModel { source: tray.items; comparisonMode: ObjectComparison.Identity }
        Pressable {
            id: it
            required property var modelData
            width: tray.targetSize; height: tray.targetSize
            property bool menuFromKeys: false
            function toggleMenu() { answer.stop(); if (it.modelData.hasMenu) menu.togglePinned(false); }
            function menuByKeys() {
                answer.stop();
                if (!it.modelData.hasMenu) return false;
                if (menu.open) { menu.close(); return true; }
                it.menuFromKeys = true;
                menu.openByKeys();
                return true;
            }
            handlePointer: false
            cornerRadius: Theme.r1
            Accessible.name: it.label
            label: modelData.tooltipTitle || modelData.title || modelData.id || "Tray item"
            onActivated: {
                if (TrayClick.leftClick(modelData) === "menu") menuByKeys();
                else leftClick();
            }
            onKeyPressed: e => {
                const shiftF10 = e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier);
                if (e.key === Qt.Key_Menu || shiftF10 || e.key === Qt.Key_Down)
                    e.accepted = e.isAutoRepeat || it.menuByKeys();
            }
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
                        if (it.activeFocus) it.menuByKeys(); else menu.open = true;
                }
            }
            Rectangle {
                anchors.fill: parent
                anchors.margins: -Theme.s1
                radius: Theme.r1
                color: Theme.wash(2)
                opacity: area.pressed || menu.open ? 1 : area.containsMouse ? 0.7 : 0
                border.width: Theme.pixelRatio(this) > 0 ? 1 / Theme.pixelRatio(this) : 1
                border.color: Theme.menuEdge
                Behavior on opacity { NumberAnimation { duration: Theme.reduceMotion ? 0 : Theme.hoverMs } }
            }
            IconImage {
                anchors.centerIn: parent
                width: tray.iconSize; height: tray.iconSize
                source: it.modelData.icon
                asynchronous: true
                opacity: area.containsMouse || menu.open ? 1 : 0.8
                Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
            }
            // Our own menu (the theme's glass and accent), not Qt's native one.
            TrayMenu {
                id: menu
                sticky: true
                onOpenChanged: {
                    if (open) {
                        answer.stop();
                        if (tray.activeMenu && tray.activeMenu !== menu) tray.activeMenu.close();
                        tray.activeMenu = menu;
                    } else if (tray.activeMenu === menu) tray.activeMenu = null;
                }
                anchorItem: it
                handle: it.modelData.menu
                window: tray.window
                anchorHovered: area.containsMouse
                onClosed: if (it.menuFromKeys) { it.menuFromKeys = false; it.forceActiveFocus(Qt.TabFocusReason); }
            }
            MouseArea {
                id: area
                Accessible.ignored: true
                anchors.fill: parent
                anchors.margins: tray.targetSize > tray.iconSize ? 0 : -4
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
            Accessible.description: it.modelData.hasMenu && !it.modelData.onlyMenu ? "Has a menu: right-click, or press the Menu key" : ""
        }
    }
}
