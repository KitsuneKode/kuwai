import QtQuick
import qs.config
import qs.components
import "lockFaces.mjs" as Faces

Item {
    id: clock
    property var look: Faces.lookOf("quiet", [])
    property date now: new Date()
    property color ink: "white"
    property real px: 150
    readonly property bool stacked: look.face === "poster"
    readonly property bool geist: look.style === "geist" || (look.style === "rounded" ? !Fonts.hasSfRounded : look.style === "auto" && Fonts.clockIsGeist)
    readonly property int weight: Faces.weightOf(look, geist)
    readonly property string family: look.style === "mono" ? Fonts.geistMonoFamily(weight) : geist ? Fonts.geistFamily(weight) : look.style === "rounded" ? "SF Pro Rounded" : Fonts.clockFace
    readonly property real tightness: look.style === "mono" ? -0.06 : geist ? -0.05 : -0.015
    readonly property real perPx: probe.advanceWidth / probe.font.pixelSize + 4 * tightness
    readonly property var parts: {
        const split = Dates.clock(now).match(/^([0-9]+)[^0-9]+([0-9]{2})/);
        return split ? { hour: split[1], minute: split[2] } : { hour: String(now.getHours()), minute: String(now.getMinutes()).padStart(2, "0") };
    }
    readonly property real cap: Math.ceil(glyphs.tightBoundingRect.height)
    readonly property real rowGap: Math.round(px * 0.1)

    implicitWidth: stacked ? Math.max(hours.width, minutes.width) : hours.width + colon.width + minutes.width
    implicitHeight: stacked ? cap * 2 + rowGap : cap
    width: implicitWidth
    height: implicitHeight

    TextMetrics { id: probe; text: "00:00"; font.family: clock.family; font.weight: clock.weight; font.pixelSize: Theme.tLockClock }
    TextMetrics { id: glyphs; text: "0123456789"; font: hours.font }

    LockDigits {
        id: hours
        clock: clock
        x: clock.stacked ? (clock.width - width) / 2 : 0
        y: -baselineOffset - glyphs.tightBoundingRect.y
        text: clock.parts.hour
    }
    LockDigits {
        id: colon
        clock: clock
        visible: !clock.stacked
        x: hours.width
        y: hours.y - clock.px * 0.05
        text: ":"
    }
    LockDigits {
        id: minutes
        clock: clock
        x: clock.stacked ? (clock.width - width) / 2 : colon.x + colon.width
        y: hours.y + (clock.stacked ? clock.cap + clock.rowGap : 0)
        text: clock.parts.minute
    }
    Accessible.role: Accessible.StaticText
    Accessible.name: Dates.clock(now)
}
