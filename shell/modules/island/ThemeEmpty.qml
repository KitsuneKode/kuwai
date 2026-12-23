import QtQuick
import qs.config
import qs.services
import qs.components.ui as Ui

Ui.EmptyState {
    required property Item picker
    required property Item grid
    readonly property bool sourced: Hyde.sourced(picker.info)
    visible: !picker.showPacks && !picker.loading && picker.listed && picker.items.length === 0
    readonly property bool searched: String(picker.searchQuery || "").trim() !== ""
    x: ((picker.bare ? picker.width : grid.x * 2 + grid.width) - width) / 2
    anchors.verticalCenter: grid.verticalCenter
    width: Math.min(grid.width - 40, Theme.sp(340))
    icon: picker.mode === "themes" ? "palette" : "image"
    title: !sourced ? Hyde.absentTitle
        : picker.favsOnly ? "No favorites match" : searched ? (picker.mode === "themes" ? "No themes match" : "No wallpapers match")
        : picker.mode === "themes" ? "No themes found" : picker.useLook ? "No wallpapers yet" : "This theme has no wallpapers of its own"
    body: !sourced ? "Live wallpapers and screensavers (their tabs) work without it." : ""
    actionLabel: picker.favsOnly ? "Show every theme" : sourced && !searched ? "How to add" : ""
    onActionTriggered: if (picker.favsOnly) picker.toggleFavsOnly(); else picker.guide = true
}
