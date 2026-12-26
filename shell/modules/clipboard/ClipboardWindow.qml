import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/keyProbe.mjs" as KeyProbe

PanelWindow {
    id: win
    required property var panel
    required property ShellScreen modelData
    screen: modelData
    readonly property bool hosts: panel.hostScreen === modelData
    readonly property Item keyProbe: keyProbeItem
    Item {
        id: keyProbeItem
        function report() { const it = Window.activeFocusItem; return Object.assign(KeyProbe.describe(Window.active, it, !!it), { focus: KeyProbe.focusFacts(it, it ? it.Accessible.name : "") }); }
    }
    readonly property bool up: hosts && panel.shownAtAll
    property string boundScreen: ""
    onUpChanged: {
        const n = (modelData ? modelData.name : "") || boundScreen;
        if (n) { boundScreen = n; Island.setShelf(n, up); }
    }
    Component.onCompleted: {
        boundScreen = modelData ? modelData.name : "";
        if (boundScreen) Island.setShelf(boundScreen, up);
    }
    Component.onDestruction: if (boundScreen) Island.setShelf(boundScreen, false)

    readonly property real scrW: Theme.screenSize(modelData, "width", 1920)
    readonly property real scrH: Theme.screenSize(modelData, "height", 1080)
    readonly property real shelfW: panel.setup ? 540 : Math.min(Theme.sp(1000), scrW - 80)
    readonly property real shelfH: panel.setup ? 262 : panel.headH + panel.cardH + panel.footH + Theme.sp(56)
    readonly property real readW: Math.min(1280, scrW - 80)
    readonly property real readH: Math.min(1020, scrH - 150)
    readonly property real rd: panel.readSpring.value
    readonly property real side: 64
    readonly property bool chip: panel.toasting || panel.saved
    readonly property real pillW: !chip ? (inIsland ? islandW : 180)
        : panel.saved && !panel.toasting ? savedRow.implicitWidth + 30
        : Math.max(170, Math.min(470, toastRow.implicitWidth + 36))
    readonly property bool inIsland: Settings.bar === "island"
    readonly property bool notch: inIsland && Settings.islandStyle !== "floating"
    readonly property real islandW: (Island.restShapes[modelData.name] ? Island.restShapes[modelData.name].w : 0) || Island.restWidths[modelData.name] || 220
    readonly property real pillH: inIsland ? 34 : 40

    anchors.top: true
    implicitWidth: up ? Math.max(shelfW, readW) + side * 2 : 1
    implicitHeight: up ? Math.max(shelfH, readH) + 96 : 1
    exclusionMode: inIsland ? ExclusionMode.Ignore : ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "kuwai-island"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: pull.keys && !Island.authShowing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region {
        item: win.up && (panel.expanded || panel.toasting || panel.saved || win.pull.leaving) ? frame : null
        Region { item: win.up && panel.expanded && win.pull.held ? dragMask : null }
    }

    readonly property MeltPull pull: MeltPull {
        parent: frame
        melt: win.panel.meltSpring
        open: win.hosts && win.panel.expanded
        rest: win.pillH
        full: win.shelfH
        whole: win.baseH
        wants: win.up && win.panel.expanded
        property bool setup: false
        onClosed: { setup = win.panel.setup; Clipboard.open = false; Clipboard.recordSetup = false; }
        onReopened: {
            win.panel.catching = true;
            if (setup) Clipboard.recordSetup = true; else Clipboard.open = true;
            win.panel.catching = false;
        }
    }

    HyprlandFocusGrab {
        windows: [win]
        active: win.up && panel.expanded && panel.surfaceOut.grabActive && pull.claims && !Island.authShowing
        onCleared: panel.dispatchSurface({ type: "grabCleared" })
    }
    HoverHandler { id: winHover; onHoveredChanged: if (win.hosts) panel.pointerIn = hovered }
    Item {
        id: dragMask
        visible: win.up && panel.expanded && win.pull.held
        x: frame.x; y: frame.y
        width: frame.width
        height: Math.max(frame.height, win.baseH)
    }

    function lerp(a, b, k) { return a + (b - a) * k; }
    readonly property real m: panel.meltSpring.value
    readonly property real pv: panel.pillSpring.value
    readonly property real mh: Math.pow(Math.max(0, Math.min(1, m)), 0.78)
    readonly property real baseH: Math.max(1, win.lerp(win.lerp(win.pillH, win.shelfH, win.mh), win.readH, win.rd))
    readonly property real ear: win.notch ? 9 + 5 * Math.max(0, Math.min(1, (frame.height - win.pillH) / 24)) : 0
    readonly property real shapeRadius: win.lerp(win.notch ? 14 : win.pillH / 2, 30, Math.min(1, win.m))

    Elevation { target: frame; radius: Math.min(frame.height / 2, win.shapeRadius); strength: Math.min(1, win.pv) * (0.55 + 0.45 * Math.min(1, win.m)) }
    NotchShape {
        visible: win.notch && frame.visible
        x: frame.x - win.ear
        y: frame.y
        ear: win.ear
        w: frame.width
        h: frame.height
        radius: win.shapeRadius
        fill: Theme.notchFill
        expand: Math.min(1, win.m)
        capH: win.pillH
        drawStroke: !clipRim.visible || clipRim.strength < 0.25
        strokeLevel: clipRim.visible ? 1 - clipRim.strength / 0.25 : 1
        opacity: frame.opacity
    }
    LiquidRim {
        id: clipRim
        visible: win.up && frame.visible
        x: frame.x - (win.notch ? win.ear : 0)
        y: frame.y
        width: frame.width + (win.notch ? win.ear * 2 : 0)
        height: frame.height
        ear: win.notch ? win.ear : 0
        radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
        full: win.notch ? 0 : 1
        strength: Math.min(1, win.m)
        light: winHover.hovered && !Theme.reduceMotion
            ? Qt.point(winHover.point.position.x - x, winHover.point.position.y - y)
            : Qt.point(width * 0.22, height + 90)
        opacity: frame.opacity
    }
    Rectangle {
        id: frame
        visible: win.up
        readonly property real baseW: win.lerp(win.inIsland ? win.islandW : 44, win.pillW, Math.min(1, win.pv))
        width: Math.max(1, win.lerp(win.lerp(baseW, win.shelfW, win.m), win.readW, win.rd))
        height: Math.max(1, win.pull.tall)
        x: Math.round((win.width - width) / 2)
        y: win.inIsland ? (win.notch ? 0 : 6) : 6
        radius: win.shapeRadius
        color: "transparent"
        opacity: Math.min(1, win.pv * 2.5)
        clip: true
        GlassCard {
            visible: !win.notch
            anchors.fill: parent
            radius: frame.radius
            tint: win.inIsland ? Theme.floatFill : Theme.glassTintElevated
        }

        Row {
            id: toastRow
            anchors.centerIn: parent
            spacing: 10
            opacity: panel.toasting ? Math.max(0, 1 - win.m * 4) : 0
            visible: opacity > 0.01
            readonly property var e: panel.toastEntry
            ClippingRectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 24; height: 24; radius: Theme.r1
                color: toastRow.e && toastRow.e.kind === "color" ? panel.colorOf(toastRow.e.preview) : Theme.wash(2)
                Image {
                    anchors.fill: parent
                    visible: toastRow.e && toastRow.e.kind === "image"
                    source: visible ? Clipboard.thumb(toastRow.e) : ""
                    sourceSize: Qt.size(64, 64)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                }
                ImageEdge { radius: Theme.r1; visible: toastRow.e && toastRow.e.kind === "image" }
                Icon {
                    anchors.centerIn: parent
                    visible: !(toastRow.e && (toastRow.e.kind === "image" || toastRow.e.kind === "color"))
                    name: toastRow.e ? panel.iconOf(toastRow.e) : "clipboard"
                    size: Theme.sp(Theme.glyphS)
                    color: toastRow.e && toastRow.e.secret ? Theme.orange : Theme.textSecondary
                }
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: panel.open && !panel.toastEntry ? "Clipboard" : "Copied"
                size: Theme.tBody
                weight: Theme.wSemibold
                color: Theme.green
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 220)
                elide: Text.ElideRight
                text: !toastRow.e ? ""
                    : toastRow.e.kind === "image" ? "Image " + toastRow.e.dims.replace("x", " × ")
                    : toastRow.e.secret ? "Something secret (hidden)"
                    : toastRow.e.preview.replace(/\s+/g, " ").slice(0, 80)
                size: Theme.tBody
                color: Theme.textSecondary
            }
        }

        Row {
            id: savedRow
            anchors.centerIn: parent
            spacing: 10
            opacity: panel.saved && !panel.toasting ? Math.max(0, 1 - win.m * 4) : 0
            visible: opacity > 0.01
            Icon { anchors.verticalCenter: parent.verticalCenter; name: "check"; style: "bold"; size: Theme.sp(Theme.glyphS); color: Theme.green }
            Label { anchors.verticalCenter: parent.verticalCenter; text: panel.saved ? panel.elapsed(Clipboard.recSaved.duration) : ""; size: Theme.tBody; rounded: true; weight: Theme.wSemibold; tabular: true }
            Label { anchors.verticalCenter: parent.verticalCenter; text: "Recording saved · click to open"; size: Theme.tBody; color: Theme.textSecondary }
            ClippingRectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: panel.saved && Clipboard.recSaved.thumb !== ""
                width: 46; height: 28; radius: Theme.r1
                color: Theme.wash(2)
                Image { anchors.fill: parent; source: parent.visible ? "file://" + Clipboard.recSaved.thumb : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false; sourceSize: Qt.size(92, 56) }
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: !panel.expanded
            cursorShape: Qt.PointingHandCursor
            onClicked: panel.pillClicked()
        }
        Accessible.role: panel.expanded ? Accessible.Pane : Accessible.Button
        Accessible.name: panel.expanded ? "Clipboard"
            : panel.saved ? "Recording saved, open it"
            : panel.toastEntry && panel.toastEntry.kind === "image" ? "Copied image, annotate it"
            : "Copied, open the clipboard"
        Accessible.onPressAction: if (!panel.expanded) panel.pillClicked()

        Loader {
            active: win.hosts && panel.warm
            asynchronous: true
            x: Math.round((frame.width - win.shelfW) / 2)
            y: -win.pull.lift
            width: win.shelfW
            height: win.shelfH
            opacity: (panel.setup ? 0 : Math.max(0, Math.min(1, (win.m - 0.5) / 0.4))) * (1 - 0.5 * Math.min(1, win.pull.lift * win.m / Math.max(80, win.shelfH * 0.35))) * (panel.quickLook ? Math.max(0, 1 - panel.quickLook.progress) : 1)
            visible: opacity > 0.01 || ((panel.open && !panel.qlOpen) || win.pull.held)
            sourceComponent: shelfBody
        }
        Loader {
            active: win.hosts && panel.setup
            anchors.fill: parent
            opacity: panel.setup ? Math.max(0, Math.min(1, (win.m - 0.55) / 0.4)) : 0
            visible: opacity > 0.01
            sourceComponent: RecordSetup { id: rs; panel: win.panel; Component.onCompleted: panel.setupPanel = rs; Component.onDestruction: if (panel.setupPanel === rs) panel.setupPanel = null }
        }
        Loader {
            anchors.fill: parent
            active: win.hosts && panel.warm
            asynchronous: true
            z: 30
            sourceComponent: QuickLook { panel: win.panel }
            onLoaded: panel.quickLook = item
        }
        PullCatch { pull: win.pull }
        PullGrip {
            id: clipGrabber
            z: 50
            pull: win.pull
            anchors.horizontalCenter: parent.horizontalCenter
            y: frame.height - height
            width: Math.min(frame.width - 300, implicitWidth)
            visible: pull.held || (panel.expanded && !panel.reading && !panel.setup && width >= 48 && frame.height >= win.pillH + height)
            Accessible.name: "Close clipboard"
            Accessible.onPressAction: Clipboard.open = false
        }
    }
    Component {
        id: shelfBody
        ClipboardShelf { panel: win.panel; pull: win.pull }
    }
}
