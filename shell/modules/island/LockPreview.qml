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
    readonly property string screenName: Island.screen || Screens.focusedName
    readonly property var full: Screens.screenNamed(screenName) || ({ width: 1920, height: 1080 })
    readonly property real shape: full.height / full.width
    readonly property real shrink: width / full.width
    readonly property real crisp: Math.min(1, shrink * 4)
    readonly property string wall: Hyde.lockWallpaperFile || Hyde.wallpaperFor(screenName)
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
        layer.enabled: frame.visible
        layer.smooth: true
        layer.mipmap: true
        layer.textureSize: Qt.size(Math.round(width * frame.crisp), Math.round(height * frame.crisp))
        sample: true
        detail: Math.min(1, frame.shrink * 1.5)
        chosen: frame.face
        tweaks: frame.tweaks
        wall: frame.wall
        source: Walls.fileUrl(frame.wall)
        shown: frame.visible
    }
}
