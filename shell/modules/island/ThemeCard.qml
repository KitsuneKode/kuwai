import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import qs.components.ui as Ui

Item {
    id: card
    property GridView gallery
    readonly property Item picker: gallery.parent
    readonly property Item frame: shot
    required property var modelData
    required property int index
    readonly property bool on: index === picker.current
    readonly property bool isCurrent: picker.isItemCurrent(modelData)
    readonly property bool isFav: picker.mode === "themes" && picker.favs.includes(modelData.name)
    readonly property string applied: picker.mode === "lock" ? picker.lockBadge(modelData)
        : isCurrent ? "In use" : picker.mode === "wallpapers" && !picker.wallTarget && modelData.path
        ? Object.keys(picker.info.screenWallpapers || {}).filter(s => picker.info.screenWallpapers[s] === modelData.path).join(", ") : ""
    readonly property color groundInk: modelData.bg ? Theme.inkOver(modelData.bg) : Theme.textSecondary
    width: gallery.cellWidth; height: gallery.cellHeight
    Accessible.role: Accessible.ListItem
    Accessible.name: picker.displayName(card.modelData)
    Accessible.selected: card.on
    Accessible.description: card.applied
    HoverHandler { id: cardHover }

    ClippingRectangle {
        id: shot
        x: 6; y: 6
        width: parent.width - 12
        height: Math.round(width * 0.5625)
        radius: Theme.r2
        color: card.modelData.bg || Theme.pill
        Icon {
            visible: !!card.modelData.off && (!card.applied || Theme.textScale <= 1.25)
            anchors.centerIn: parent
            color: Theme.textTertiary
            name: "image"
            size: Theme.glyphL
        }
        Column {
            visible: !card.modelData.off && picker.awaitsDownload(card.modelData)
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Theme.s2; verticalCenterOffset: -2 }
            spacing: Theme.s1
            Icon {
                visible: Theme.textScale <= 1.25
                anchors.horizontalCenter: parent.horizontalCenter
                name: "palette"
                size: Theme.glyphS
                color: card.groundInk
            }
            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: "Downloads on first use"
                size: Theme.tCaption
                color: card.groundInk
            }
        }
        ProgressiveImage {
            anchors.fill: parent
            visible: !card.modelData.off
            thumb: card.modelData.thumb || ""
            path: picker.mode === "themes" ? "" : (card.modelData.path || "")
            pending: !!card.modelData.thumbPending || (picker.mode === "live" && !card.modelData.thumb)
            fallback: !picker.awaitsDownload(card.modelData)
            sourceSize: Qt.size(360, 202)
            radius: Theme.r2
            sheen: picker.sheen
        }
        Rectangle {
            visible: !!card.modelData.follow && !!card.modelData.followLabel
            anchors { left: parent.left; bottom: parent.bottom; margins: Theme.s2 }
            width: followBadgeLbl.implicitWidth + Theme.s3
            height: followBadgeLbl.implicitHeight + Theme.s1
            radius: height / 2
            color: Theme.plate(0.78)
            border.width: 1; border.color: Theme.edge(1)
            Label {
                id: followBadgeLbl
                anchors.centerIn: parent
                text: card.modelData.followLabel || ""
                size: Theme.tCaption; weight: Theme.wMedium
                color: Theme.textPrimary
            }
        }
        Rectangle {
            visible: !!card.modelData.interactive || (!!card.modelData.pond && KoiRender.state !== "rendering")
            anchors { left: parent.left; bottom: parent.bottom; margins: Theme.s2 }
            width: pondBadgeLbl.implicitWidth + Theme.s3
            height: pondBadgeLbl.implicitHeight + Theme.s1
            radius: height / 2
            color: Theme.plate(0.76)
            border.width: 1
            border.color: card.modelData.interactive ? Qt.alpha(Theme.accent, 0.65) : Theme.edge(1)
            Label {
                id: pondBadgeLbl
                anchors.centerIn: parent
                text: card.modelData.interactive ? "Interactive" : "Video"
                size: Theme.tCaption; weight: Theme.wMedium
                color: card.modelData.interactive ? Theme.accent : Theme.textSecondary
            }
        }
        Ui.LevelBar {
            visible: !!card.modelData.pond && KoiRender.state === "rendering"
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.s2 }
            value: KoiRender.progress / 100
            trackColor: Theme.chip
            Accessible.name: "Pond render progress"
        }
        Row {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 5
            visible: !!(card.modelData.palette && card.modelData.palette.length)
            Repeater {
                model: card.modelData.palette || []
                Rectangle { required property var modelData; width: shot.width / card.modelData.palette.length; height: 5; color: modelData }
            }
        }
        scale: cardArea.pressed ? Theme.pressScale : 1
        Behavior on scale { NumberAnimation { duration: cardArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    }
    Rectangle {
        x: shot.x - 3; y: shot.y - 3
        width: shot.width + 6; height: shot.height + 6
        radius: shot.radius + 3
        color: "transparent"
        border.width: card.on ? 2 : cardArea.containsMouse ? 1 : 0
        border.color: card.on ? Theme.accent : Theme.edge(3)
    }
    Rectangle {
        visible: picker.applying && picker.applyingName === card.modelData.name && !card.isCurrent
        anchors { right: shot.right; top: shot.top; margins: 8 }
        width: 22; height: 22; radius: height / 2
        color: Theme.chip
        Icon {
            id: spinGlyph
            anchors.centerIn: parent; name: "spinner"; size: Theme.sp(Theme.tBody); color: Theme.textPrimary
            RotationAnimation on rotation { running: spinGlyph.visible && !Theme.reduceMotion; loops: Animation.Infinite; from: 0; to: 360; duration: Theme.spinMs }
        }
    }
    Rectangle {
        readonly property string phase: picker.dayNightOf(card.modelData)
        visible: phase !== ""
        anchors { left: shot.left; top: shot.top; margins: Theme.s2 }
        width: height; height: Theme.sp(22); radius: height / 2
        color: Theme.plate(0.76)
        border.width: 1; border.color: Theme.edge(1)
        Accessible.role: Accessible.StaticText
        Accessible.name: phase === "day" ? "Day picture" : "Night picture"
        Icon { anchors.centerIn: parent; name: parent.phase === "day" ? "sun" : "moon"; size: Theme.sp(Theme.tCaption); color: Theme.textPrimary }
    }
    Rectangle {
        visible: picker.mode === "lock" && !!card.modelData.themeLock
        anchors { left: shot.left; bottom: shot.bottom; margins: Theme.s2 }
        width: Math.min(shot.width - Theme.s4, themeTag.implicitWidth + Theme.s4)
        height: Theme.sp(22); radius: height / 2
        color: Theme.plate(0.76)
        border.width: 1; border.color: Theme.edge(1)
        Accessible.role: Accessible.StaticText
        Accessible.name: "Paired with the current theme"
        Label {
            id: themeTag
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Math.max(0, parent.width - Theme.s4))
            text: "Theme"; size: Theme.tCaption; weight: Theme.wMedium
            color: Theme.textPrimary; elide: Text.ElideRight
        }
    }
    Rectangle {
        visible: card.applied !== ""
        anchors { right: shot.right; top: shot.top; margins: Theme.s2 }
        width: Math.min(shot.width - Theme.s4, appliedLabel.implicitWidth + Theme.s4)
        height: appliedLabel.implicitHeight + Theme.s2; radius: height / 2
        color: Theme.accentFill
        Label {
            id: appliedLabel
            anchors.centerIn: parent
            width: Math.max(0, parent.width - Theme.s4)
            text: card.applied; size: Theme.tCaption; weight: Theme.wSemibold
            color: Theme.contrastInk(Theme.accentFill); elide: Text.ElideRight
        }
    }
    Row {
        anchors { left: shot.left; leftMargin: 2; top: shot.bottom; topMargin: 8 }
        width: shot.width
        spacing: 6
        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - (starBox.visible ? starBox.width + parent.spacing : 0)
            wrapMode: picker.mode === "wallpapers" || picker.mode === "lock" ? Text.Wrap : Text.NoWrap
            maximumLineCount: picker.mode === "wallpapers" || picker.mode === "lock" ? 2 : 1
            elide: Text.ElideRight
            text: picker.displayName(card.modelData)
            size: Theme.tSub; weight: card.on ? Theme.wMedium : Theme.wRegular
            color: card.on ? Theme.textPrimary : Theme.textSecondary
        }
        Item {
            id: starBox
            visible: picker.mode === "themes"
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.sp(28); height: width
            opacity: card.isFav || card.on || cardArea.containsMouse || cardHover.hovered || starArea.containsMouse ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: starArea.containsMouse ? Theme.rowHover : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
            }
            Icon {
                anchors.centerIn: parent
                name: "star"
                style: card.isFav ? "fill" : "bold"
                size: Theme.sp(Theme.tSub)
                color: card.isFav ? Theme.yellow : starArea.containsMouse ? Theme.textPrimary : Theme.textTertiary
                scale: starArea.pressed ? Theme.pressScaleSmall : starArea.containsMouse && !Theme.reduceMotion ? 1.15 : 1
                Behavior on scale { NumberAnimation { duration: starArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            }
            MouseArea {
                id: starArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { picker.toggleFav(card.index); picker.toGrid(); }
                Accessible.role: Accessible.CheckBox
                Accessible.name: "Favourite " + card.modelData.name.replace(/-/g, " ")
                Accessible.checkable: true
                Accessible.checked: card.isFav
                Accessible.onPressAction: picker.toggleFav(card.index)
                Accessible.onToggleAction: picker.toggleFav(card.index)
            }
        }
    }
    MouseArea {
        id: cardArea
        anchors.fill: shot
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { picker.touched = true; picker.current = card.index; picker.toGrid(); }
        onDoubleClicked: { picker.touched = true; picker.current = card.index; if (!card.modelData.pond || card.modelData.path) picker.apply(card.index); }
        Accessible.role: Accessible.ListItem
        Accessible.name: picker.displayName(card.modelData)
        Accessible.selected: card.on
        Accessible.onPressAction: picker.apply(card.index)
    }
}
