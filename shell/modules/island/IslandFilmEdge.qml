import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import "../../services/fullscreenState.mjs" as FilmState

Scope {
    id: edge
    required property var win
    readonly property bool away: Saver.showing || Saver.locked || Saver.screensOff
    readonly property bool armed: !GameSession.here(win.screenName) && FilmState.edgeArmed({ showBar: win.showBar, film: win.screenFullscreen, overFilm: win.overFilm, peeking: win.filmPeek, away: away })
    property bool pointerOn: false
    readonly property bool holding: pointerOn || win.hovered || win.panelHere || win.notchMenuOpen || win.grown || win.menus > 0
        || win.cardHere || win.peeked || win.dropShelf.visible || win.split.pinnedHoverKind !== ""
    readonly property string leaving: FilmState.edgeLeave({ peeking: win.filmPeek, holding: holding })

    function settle() {
        if (leaving === "wait") leave.restart();
        else leave.stop();
    }
    onLeavingChanged: settle()
    onArmedChanged: if (!armed) { pointerOn = false; dwell.stop(); }
    onAwayChanged: if (away) win.filmPeek = false
    Connections {
        target: edge.win
        function onScreenFullscreenChanged() { if (!edge.win.screenFullscreen) { dwell.stop(); edge.win.filmPeek = false; } }
    }
    Timer { id: dwell; interval: 320; onTriggered: if (edge.armed && edge.pointerOn && !edge.win.filmPeek) edge.win.filmPeek = true }
    Timer { id: leave; interval: 450; onTriggered: if (edge.leaving === "wait") edge.win.filmPeek = false }

    LazyLoader {
        active: edge.armed
        PanelWindow {
            screen: edge.win.modelData
            anchors.top: true
            implicitWidth: FilmState.edgeWidth(edge.win.restW)
            implicitHeight: 2
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.namespace: "kuwai.filmedge"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region { item: strip }
            Item {
                id: strip
                anchors.fill: parent
                HoverHandler {
                    onHoveredChanged: {
                        edge.pointerOn = hovered;
                        if (hovered && !edge.win.filmPeek) dwell.restart();
                        else if (!hovered) dwell.stop();
                    }
                }
            }
        }
    }
}
