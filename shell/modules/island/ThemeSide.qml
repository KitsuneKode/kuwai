import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import qs.modules.screensaver
import qs.components.ui as Ui
import "../../services/drawnWalls.mjs" as Drawn
import "../../services/keynav.mjs" as Nav

Flickable {
    id: side
    required property var picker
    readonly property alias menu: targetMenu
    property KeyPath path: KeyPath { scope: side }
    function enter() { return visible && path.enter(true); }
    function key(event) {
        const dir = Nav.bare(event.modifiers) ? Nav.direction(event.key) : "";
        const at = picker.Window.activeFocusItem;
        if (!dir || !visible || !path.owns(at)) return false;
        if (path.go(at, dir)) return true;
        if (dir === "left") picker.toGrid();
        return dir !== "up";
    }
    visible: !picker.showPacks && opacity > 0
    opacity: picker.guide ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: picker.guide ? Theme.exitMs : Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    anchors { right: parent.right; rightMargin: 22 - Theme.s1; top: parent.top; topMargin: picker.galleryTop; bottom: parent.bottom; bottomMargin: 14 }
    width: 310 + 2 * Theme.s1
    contentHeight: sideCol.height
    readonly property real natural: preview.height + Theme.s3 + (controls.visible ? controls.implicitHeight : 0)
    onNaturalChanged: if (natural > picker.sideNeeds) picker.sideNeeds = natural
    interactive: contentHeight > height
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    Column {
        id: sideCol
        x: Theme.s1
        width: side.width - 2 * Theme.s1
        Item {
            id: preview
            width: parent.width
            visible: !!it || picker.loading
            height: !visible ? 0 : big.height + 14 + (previewSkeleton.visible ? Theme.s5 * 2 + Theme.s3 : details.implicitHeight)
            readonly property var it: picker.items[picker.current] || null
            readonly property color groundInk: it && it.bg ? Theme.inkOver(it.bg) : Theme.textSecondary
            ClippingRectangle {
                id: big
                width: parent.width; height: Math.round(width * (Theme.textScale > 1.5 ? 0.36 : 0.5625))
                radius: Theme.r3
                color: preview.it && preview.it.bg ? preview.it.bg : Theme.pill
                ProgressiveImage {
                    id: bigImg
                    anchors.fill: parent
                    thumb: preview.it ? (preview.it.thumb || "") : ""
                    path: preview.it && picker.mode !== "themes" ? (preview.it.path || "") : ""
                    pending: !!preview.it && !!preview.it.thumbPending
                    fallback: !!preview.it && !preview.it.off && !picker.awaitsDownload(preview.it)
                    sourceSize: Qt.size(620, 349)
                    radius: big.radius
                    sheen: picker.sheen
                    showImage: !(picker.mode === "lock" && picker.lockSurface === "lock")
                }
                MultiEffect {
                    anchors.fill: parent
                    visible: picker.mode === "lock" && picker.lockSurface === "lock" && bigImg.ready
                    source: bigImg.image
                    blurEnabled: true
                    blur: 0.5
                    blurMax: 24
                    saturation: 0.65
                }
                Item {
                    anchors.fill: parent
                    visible: picker.mode === "lock" && !!preview.it
                    readonly property date now: new Date()
                    readonly property string clockText: Qt.formatTime(now, Settings.clock24 ? "HH:mm" : "h:mm")
                    readonly property string topLine: picker.lockSurface === "login"
                        ? (now.getHours() < 5 ? "Up late" : now.getHours() < 12 ? "Good morning" : now.getHours() < 17 ? "Good afternoon" : "Good evening")
                        : Qt.formatDate(now, "dddd, MMMM d")
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; top: parent.top }
                        height: parent.height * 0.48
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.pictureShade(0.5) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                    }
                    Column {
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: Theme.s3 }
                        spacing: Theme.s1
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: parent.parent.topLine
                            size: Theme.tCaption
                            weight: Theme.wMedium
                            color: Theme.pictureInk
                        }
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: parent.parent.clockText
                            size: Theme.textScale > 1.5 ? Theme.tHeadline : Theme.tTitle1
                            weight: Theme.wBold
                            color: Theme.lockTint(Theme.accentSeed)
                        }
                    }
                    Rectangle {
                        visible: picker.lockSurface === "lock" && Theme.textScale <= 1.5
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.s3 }
                        width: lockHintLbl.implicitWidth + Theme.s4
                        height: lockHintLbl.implicitHeight + Theme.s2
                        radius: height / 2
                        color: Theme.pictureChip
                        border.width: 1; border.color: Theme.pictureEdge
                        Label {
                            id: lockHintLbl
                            anchors.centerIn: parent
                            text: "Press any key to unlock"
                            size: Theme.tCaption
                            color: Theme.pictureInkSoft
                        }
                    }
                    Row {
                        visible: picker.lockSurface === "login" && Theme.textScale <= 1.5
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.s3 }
                        spacing: Theme.s2
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.sp(26); height: Theme.sp(26); radius: height / 2
                            color: Theme.pictureChip
                            border.width: 2; border.color: Theme.accentSeed
                            ClippingRectangle {
                                anchors { fill: parent; margins: 2 }
                                radius: height / 2
                                color: "transparent"
                                Image {
                                    anchors.fill: parent
                                    source: "file://" + picker.home + "/.face"
                                    sourceSize: Qt.size(48, 48)
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                }
                            }
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Quickshell.env("USER") || "user"
                            size: Theme.tCaption
                            weight: Theme.wSemibold
                            color: Theme.pictureInk
                        }
                    }
                }
                Column {
                    visible: !!preview.it && picker.awaitsDownload(preview.it)
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Theme.s4 }
                    spacing: Theme.s2
                    Icon {
                        visible: Theme.textScale <= 1.25
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: "palette"
                        size: Theme.glyphL
                        color: preview.groundInk
                    }
                    Label {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: "Downloads on first use"
                        size: Theme.tSub
                        color: preview.groundInk
                    }
                }
                Loader {
                    id: previewVideo
                    anchors.fill: parent
                    active: picker.visible && picker.previewPath !== "" && previewDwell.ready && picker.previewPlaying
                    source: "../wallpaper/VideoPlayback.qml"
                }
                Binding { target: previewVideo.item; property: "mediaPath"; value: picker.previewPath; when: !!previewVideo.item }
                Binding { target: previewVideo.item; property: "playing"; value: true; when: !!previewVideo.item }
                Loader {
                    anchors.fill: parent
                    active: picker.visible && picker.previewScene !== "" && previewDwell.ready && picker.previewPlaying
                    sourceComponent: picker.previewScene === "borealis" ? borealisPreview : picker.previewScene === "flow" ? flowPreview : duskPreview
                }
                Component { id: duskPreview; DuskScene { running: true } }
                Component { id: borealisPreview; BorealisScene { running: true } }
                Component { id: flowPreview; FlowScene { running: true } }
                Row {
                    visible: picker.canPreview || picker.mode === "saver"
                    anchors { right: parent.right; bottom: parent.bottom; margins: 10 }
                    spacing: 6
                    Ui.Button {
                        height: Theme.sp(30); size: Theme.tSub
                        visible: picker.mode === "saver"
                        text: "Use and show"
                        onClicked: picker.previewSaver()
                        onChangeRequested: (value, details) => picker.refocus(details)
                    }
                    Ui.Button {
                        height: Theme.sp(30); size: Theme.tSub
                        visible: picker.canPreview
                        text: picker.previewPlaying ? "Stop preview" : "Preview"
                        onClicked: picker.previewPlaying = !picker.previewPlaying
                        onChangeRequested: (value, details) => picker.refocus(details)
                    }
                }
                Timer { id: previewDwell; property bool ready: false; interval: 250; onTriggered: ready = true }
                Connections { target: picker; function onCurrentChanged() { previewDwell.ready = false; previewDwell.restart(); } function onModeChanged() { previewDwell.ready = false; previewDwell.restart(); } }
                Row {
                    visible: !!preview.it && !!preview.it.off
                    anchors.centerIn: parent
                    spacing: Theme.s2
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "image"; size: Theme.sp(15); color: Theme.textSecondary }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: "Still wallpaper"; size: Theme.tCallout; color: Theme.textSecondary }
                }
            }
            Item {
                id: previewSkeleton
                visible: picker.loading && picker.listed
                width: parent.width
                Skeleton { width: big.width; height: big.height; radius: big.radius; phase: picker.sheen }
                Skeleton { y: big.height + 14 + 3; width: 170; height: 16; phase: picker.sheen }
                Skeleton { y: big.height + 14 + 22 + 6 + 4; width: parent.width; height: 14; radius: height / 2; phase: picker.sheen }
            }
            Column {
                id: details
                visible: !previewSkeleton.visible
                anchors { top: big.bottom; topMargin: 14; left: parent.left; right: parent.right }
                spacing: 6
                Label {
                    width: parent.width
                    wrapMode: picker.mode === "wallpapers" || picker.mode === "lock" ? Text.Wrap : Text.NoWrap
                    maximumLineCount: picker.mode === "wallpapers" || picker.mode === "lock" ? 2 : 1
                    elide: Text.ElideRight
                    text: preview.it ? picker.displayName(preview.it) : ""
                    size: Theme.tTitle3; weight: Theme.wSemibold
                }
                Item {
                    width: parent.width; height: 22 + palCaption.implicitHeight
                    visible: !!(preview.it && preview.it.palette && preview.it.palette.length)
                    ClippingRectangle {
                        y: 4; width: parent.width; height: 14; radius: height / 2
                        color: "transparent"
                        Row {
                            anchors.fill: parent
                            Repeater {
                                model: preview.it && preview.it.palette ? preview.it.palette : []
                                Rectangle {
                                    required property var modelData
                                    width: parent.width / (preview.it.palette.length || 1); height: parent.height
                                    color: modelData
                                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                                }
                            }
                        }
                    }
                    Label { id: palCaption; y: 22; text: picker.mode === "themes" ? "Theme palette" : "Wallpaper colors"; size: Theme.tFootnote; color: Theme.textTertiary }
                }
                Column {
                    visible: !!preview.it && !picker.needsRender
                    width: parent.width
                    spacing: Theme.s2
                    Ui.Button {
                        id: applyBtn
                        readonly property bool inUse: picker.isItemCurrent(preview.it)
                        width: parent.width
                        kind: inUse ? "secondary" : "primary"
                        enabled: !inUse && !picker.applying
                        elideText: true
                        icon: inUse ? "check" : ""
                        text: picker.applyLabel(preview.it)
                        onClicked: picker.apply(picker.current)
                        onChangeRequested: (value, details) => picker.refocus(details)
                    }
                    Row {
                        visible: picker.mode === "themes" && !!preview.it
                        spacing: Theme.s2
                        Ui.Button {
                            id: favBtn
                            readonly property bool fav: !!preview.it && picker.favs.includes(preview.it.name)
                            anchors.verticalCenter: parent.verticalCenter
                            height: Theme.sp(30); size: Theme.tSub
                            kind: "quiet"
                            icon: "star"; iconStyle: fav ? "fill" : "bold"
                            tone: fav ? Theme.yellow : Theme.textSecondary
                            text: fav ? "In favourites" : "Add to favourites"
                            label: (fav ? "Remove from favourites" : "Add to favourites") + " (Ctrl+D)"
                            onClicked: picker.toggleFav(picker.current)
                            onChangeRequested: (value, details) => picker.refocus(details)
                        }
                        KeyCap { visible: favBtn.width + parent.spacing + width <= parent.parent.width; anchors.verticalCenter: parent.verticalCenter; text: "Ctrl+D" }
                    }
                    Ui.Button {
                        visible: picker.mode === "lock" && !!preview.it
                        width: parent.width
                        height: Theme.sp(30); size: Theme.tSub
                        kind: "quiet"
                        elideText: true
                        text: "Open preview"
                        onClicked: picker.previewLockOrLogin()
                        onChangeRequested: (value, details) => picker.refocus(details)
                    }
                    Row {
                        visible: picker.mode === "wallpapers" && Settings.wallDayNight && !!preview.it && !!preview.it.path
                        width: parent.width
                        spacing: Theme.s2
                        Repeater {
                            model: ["day", "night"]
                            Ui.Button {
                                required property string modelData
                                readonly property bool paired: !!preview.it && picker.dayNightPair[modelData] === preview.it.path
                                width: (parent.width - parent.spacing) / 2
                                height: Theme.sp(30); size: Theme.tSub
                                elideText: true
                                enabled: !picker.pairing
                                icon: modelData === "day" ? "sun" : "moon"
                                text: modelData === "day" ? (paired ? "Day ✓" : Theme.textScale >= 1.5 ? "Day" : "Set day") : (paired ? "Night ✓" : Theme.textScale >= 1.5 ? "Night" : "Set night")
                                onClicked: picker.pairWall(modelData)
                                onChangeRequested: (value, details) => picker.refocus(details)
                            }
                        }
                    }
                }
                Row {
                    id: applyLine
                    readonly property bool busy: picker.applying
                    readonly property string words: busy ? (picker.applyingName ? "Applying " + picker.applyingName.replace(/-/g, " ") + "…" : "Updating colors…") : picker.applyError !== "" ? picker.applyError : picker.applyNote
                    visible: words !== ""
                    spacing: 6
                    Accessible.role: Accessible.StatusBar
                    Accessible.name: words
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: applyLine.busy ? "spinner" : picker.applyError !== "" ? "warning" : "check"
                        size: Theme.sp(Theme.tCallout)
                        color: picker.applyError !== "" && !applyLine.busy ? Theme.orange : applyLine.busy ? Theme.textSecondary : Theme.green
                        RotationAnimation on rotation { running: applyLine.busy && !Theme.reduceMotion; loops: Animation.Infinite; from: 0; to: 360; duration: Theme.spinMs }
                        onVisibleChanged: rotation = 0
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, preview.width - 24)
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        text: applyLine.words
                        size: Theme.tSub
                        color: picker.applyError !== "" && !applyLine.busy ? Theme.orange : Theme.textSecondary
                    }
                }
                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    visible: picker.needsRender
                    text: KoiRender.state === "failed" ? (KoiRender.message || "The pond couldn’t be rendered.") : KoiRender.state === "rendering"
                        ? (KoiRender.progress > 0 ? "Rendering · " + KoiRender.progress + "%" : "Preparing the pond…")
                        : "Render a video loop for the wallpaper and a night version for the screensaver."
                    size: Theme.tSub
                    color: KoiRender.state === "failed" ? Theme.orange : Theme.textSecondary
                    Accessible.role: Accessible.StatusBar
                }
                Ui.Button {
                    visible: picker.needsRender && KoiRender.state !== "rendering"
                    text: KoiRender.state === "failed" ? "Render again" : "Render loop"
                    onClicked: { picker.touched = true; KoiRender.start(); }
                    onChangeRequested: (value, details) => picker.refocus(details)
                }
                Label {
                    visible: text !== "" && !picker.needsRender && !applyLine.visible
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: {
                        const inUse = picker.isItemCurrent(preview.it);
                        if (picker.drawnSelected) return preview.it.about;
                        if (picker.pondSelected) return inUse ? "Video loop in use" : "Video loop · ↵ to play";
                        if (preview.it && preview.it.interactive) return inUse ? "Active on " + picker.pondOutput + " · click clear desktop to splash" : "Interactive WebGL pond on " + picker.pondOutput + " · ↵ to start";
                        if (picker.mode === "lock") {
                            if (inUse) {
                                if (preview.it && preview.it.follow) return picker.lockTarget === "login" ? "Matches your lock screen" : "Matches your desktop wallpaper";
                                if (picker.lockLoginSplit) return picker.lockTarget === "login" ? "Login screen only" : "Lock screen only";
                                return "";
                            }
                            if (preview.it && preview.it.follow) return picker.lockTarget === "login" ? "Match your lock screen wallpaper" : "Match your desktop wallpaper";
                            return preview.it && preview.it.themeLock ? "Theme's calm lock frame" : "";
                        }
                        return "";
                    }
                    size: Theme.tSub
                    color: Theme.textSecondary
                }
                Label { visible: picker.drawnSelected; width: parent.width; wrapMode: Text.Wrap; text: Drawn.cost(Settings.liveOnBattery, picker.drawnStill); size: Theme.tFootnote; color: Theme.textTertiary }
                Label { visible: picker.mode === "live" && !picker.drawnSelected && !picker.pondSelected && !(preview.it && preview.it.interactive); width: parent.width; wrapMode: Text.Wrap; text: "Add a clip: kuwai wall add FILE.mp4 \"name\""; size: Theme.tFootnote; color: Theme.textTertiary }
                Label { visible: picker.mode === "saver"; width: parent.width; wrapMode: Text.Wrap; text: "Add a clip: kuwai saver add FILE.mp4"; size: Theme.tFootnote; color: Theme.textTertiary }
            }
        }
        Item {
            width: 1
            height: Math.max(Theme.s3, side.height - preview.height - (controls.visible ? controls.implicitHeight : 0))
        }
        Column {
            id: controls
            visible: (picker.listed && !picker.bare) || (picker.mode === "live" && picker.liveDisplays.length > 0)
            width: parent.width
            spacing: Theme.s2
            Column {
                visible: picker.mode === "lock"
                width: parent.width
                spacing: Theme.s1
                Label {
                    visible: Theme.textScale <= 1.5
                    width: parent.width
                    elide: Text.ElideRight
                    text: "Apply to"
                    size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary
                }
                Segmented {
                    width: parent.width
                    options: [{ id: "both", label: "Lock & login" }, { id: "lock", label: "Lock" }, { id: "login", label: "Login" }]
                    current: picker.lockTarget
                    onPicked: id => picker.lockTarget = id
                    onChangeRequested: (value, details) => picker.refocus(details)
                }
            }
            Column {
                visible: picker.mode === "live"
                width: parent.width
                spacing: Theme.s1
                Label {
                    visible: Theme.textScale <= 1.5
                    width: parent.width
                    elide: Text.ElideRight
                    text: "Play on"
                    size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary
                }
                Segmented {
                    width: parent.width
                    options: [{ id: "", label: "All displays" }].concat(picker.liveDisplays.map(name => ({ id: name, label: name })))
                        .concat(picker.liveOutput && !picker.liveDisplays.includes(picker.liveOutput) ? [{ id: picker.liveOutput, label: picker.liveOutput + " (offline)" }] : [])
                    current: picker.liveOutput
                    onPicked: output => picker.liveOutput = output
                    onChangeRequested: (value, details) => picker.refocus(details)
                }
            }
            Item {
                visible: picker.mode === "wallpapers" && (picker.wallTargets.length > 1 || picker.wallTarget !== "")
                width: parent.width
                height: targetBtn.height
                Label {
                    id: targetLbl
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    text: "Apply to"
                    size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary
                }
                Ui.Button {
                    id: targetBtn
                    anchors { left: targetLbl.right; leftMargin: Theme.s2; right: parent.right; verticalCenter: parent.verticalCenter }
                    height: Theme.sp(30); size: Theme.tSub
                    elideText: true
                    icon: "monitor"
                    text: picker.wallTarget && !picker.wallTargetInfo ? picker.wallTarget + " (offline)" : picker.screenShort(picker.wallTargetInfo)
                    onClicked: picker.openTargets()
                }
                Ui.ContextMenu {
                    id: targetMenu
                    target: targetBtn
                    bounds: picker
                    title: "Apply to"
                    items: picker.targetEntries
                }
            }
            Item {
                visible: picker.mode === "wallpapers"
                width: parent.width
                height: Math.max(dayNightLbl.implicitHeight, dayNightToggle.height)
                Label {
                    id: dayNightLbl
                    anchors { left: parent.left; right: dayNightToggle.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: "Day/night"
                    size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary
                }
                Toggle {
                    id: dayNightToggle
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    label: "Day and night wallpapers"
                    on: Settings.wallDayNight
                    onToggled: Settings.set("wallDayNight", !Settings.wallDayNight)
                }
            }
            Label { visible: picker.listed && picker.mode !== "lock"; text: "Colors"; size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary }
            Segmented {
                visible: picker.listed && picker.mode !== "lock"
                width: parent.width
                options: [{ id: "theme", label: "Theme" }, { id: "auto", label: "Wallpaper" }, { id: "dark", label: "Dark" }, { id: "light", label: "Light" }]
                current: picker.colorMode
                onPicked: id => picker.setColorMode(id)
                onChangeRequested: (value, details) => picker.refocus(details)
            }
        }
    }
}
