import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import qs.modules.lock
import "../../services/screenWalls.mjs" as Walls

ClippingRectangle {
    id: frame
    property string face: "quiet"
    property var tweaks: Settings.lockFaceLook
    readonly property var full: Screens.screenNamed(Island.screen) || ({ width: 1920, height: 1080 })
    readonly property real shape: full.height / full.width
    readonly property real shrink: width / full.width
    readonly property string wall: Hyde.lockWallpaperFile || Hyde.wallpaperFor(Island.screen)
    height: Math.round(width * Math.min(0.62, shape))
    radius: Theme.r2
    color: "black"
    enabled: false
    LockFace {
        width: frame.full.width
        height: frame.full.height
        x: (frame.width - width * frame.shrink) / 2
        scale: frame.shrink
        transformOrigin: Item.TopLeft
        sample: true
        detail: Math.min(1, frame.shrink * 1.5)
        chosen: frame.face
        tweaks: frame.tweaks
        wall: frame.wall
        source: Walls.fileUrl(frame.wall)
        shown: frame.visible
    }
}
