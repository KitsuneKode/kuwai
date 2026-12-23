import QtQuick
import qs.config
import qs.components.ui as Ui

Ui.EmptyState {
    required property Item picker
    required property Item grid
    readonly property bool hyde: picker.info.hyde !== false
    visible: !picker.showPacks && !picker.loading && picker.listed && picker.items.length === 0
    readonly property bool searched: String(picker.searchQuery || "").trim() !== ""
    x: ((picker.bare ? picker.width : grid.x * 2 + grid.width) - width) / 2
    anchors.verticalCenter: grid.verticalCenter
    width: Math.min(grid.width - 40, Theme.sp(340))
    icon: picker.mode === "themes" ? "palette" : "image"
    title: !hyde ? "Themes and wallpapers come from HyDE, which isn't installed"
        : picker.favsOnly ? "No favourites match" : searched ? (picker.mode === "themes" ? "No themes match" : "No wallpapers match")
        : picker.mode === "themes" ? "No themes found" : picker.useLook ? "No wallpapers yet" : "This theme has no wallpapers of its own"
    body: !hyde ? "Live wallpapers and screensavers (their tabs) work without it." : ""
    actionLabel: picker.favsOnly ? "Show every theme" : hyde && !searched ? "How to add" : ""
    onActionTriggered: if (picker.favsOnly) picker.toggleFavsOnly(); else picker.guide = true
}
