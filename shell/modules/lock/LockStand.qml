import QtQuick
import qs.config
import qs.components
import "lockFaces.mjs" as Faces

Item {
    id: stand
    property var look: Faces.drawn(Settings.lockFace, Settings.lockFaceLook, { music: false })
    property real areaW: 1920
    property real areaH: 1080
    property real floor: areaH
    property color ink: "white"
    property bool running: true
    property date now: new Date()
    readonly property bool aside: Faces.aside(look, areaH > areaW)
    readonly property int fullPx: Faces.clockPx(look, areaW, areaH, Theme.textScale, clock.perPx)
    readonly property int px: Faces.fitPx(look, { width: areaW, height: areaH }, fullPx, floor, look.date === "on" ? Theme.lockDateRoom : 0)
    readonly property real gap: Math.round(px * 0.09) + Theme.s2
    readonly property var spot: Faces.placeOf(look, { width: areaW, height: areaH }, { width: width, height: height }, Theme.s5)
    readonly property alias digits: clock

    width: Math.max(clock.width, dateLine.visible ? dateLine.width : 0)
    height: (dateLine.visible ? dateLine.height + gap : 0) + clock.height

    function tick() { now = new Date(); minute.interval = 60000 - (Date.now() % 60000) + 50; minute.restart(); }
    onRunningChanged: if (running) tick()
    Timer { id: minute; running: stand.running; interval: 60000 - (Date.now() % 60000) + 50; onTriggered: stand.tick() }

    Label {
        id: dateLine
        visible: stand.look.date === "on"
        x: stand.aside ? 0 : (stand.width - width) / 2
        text: Dates.longDate(stand.now)
        size: Math.round(Theme.tLockDate * Faces.dateScaleOf(stand.px)); weight: Theme.wSemibold
        color: stand.ink
    }
    LockClock {
        id: clock
        x: stand.aside ? 0 : (stand.width - width) / 2
        y: stand.height - height
        look: stand.look
        now: stand.now
        px: stand.px
        ink: stand.ink
    }
}
