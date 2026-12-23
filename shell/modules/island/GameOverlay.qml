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
        Item {
            id: card
            width: parent.width
            height: parent.height
            property real shown: Theme.reduceMotion ? 1 : 0
            opacity: shown
            y: (shown - 1) * Theme.s2
            NumberAnimation on shown { running: !Theme.reduceMotion; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            GlassCard { anchors.fill: parent; radius: Theme.r4; level: "elevated" }
            GameBar { id: bar; anchors.fill: parent }
        }
    }
}
