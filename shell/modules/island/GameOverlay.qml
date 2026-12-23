import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.components
import qs.services

LazyLoader {
    active: GameSession.opened && !Saver.sessionAway
    PanelWindow {
        screen: Screens.screenNamed(GameSession.game.screen || Screens.focusedName)
        WlrLayershell.namespace: "kuwai-game"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors.top: true
        margins.top: Theme.s5
        color: "transparent"
        implicitWidth: Math.min(bar.implicitWidth, Theme.screenSize(screen, "width", Theme.panelS) - Theme.s4 * 2)
        implicitHeight: bar.implicitHeight
        GlassCard { anchors.fill: parent; radius: Theme.r4; level: "elevated" }
        GameBar { id: bar; anchors.fill: parent }
    }
}
