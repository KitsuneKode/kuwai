import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui
import qs.services

SettingsGroup {
    title: "Meetings"
    SettingsRow {
        key: "meetingsInIsland"
        label: "Meetings in the island"; detail: Settings.meetingsInIsland ? "Time, level and captions in the island" : "In their own window"
        Toggle { on: Settings.meetingsInIsland; label: "Meetings in the island"; onToggled: Settings.set("meetingsInIsland", !Settings.meetingsInIsland) }
    }
    SettingsRow {
        key: "meetingOffers"
        label: "Offer to record calls"; detail: "Asks once; never records on its own"
        Toggle { on: Settings.meetingOffers; label: "Offer to record calls"; onToggled: Settings.set("meetingOffers", !Settings.meetingOffers) }
    }
    SettingsRow {
        label: "Past meetings"; detail: "Transcripts, summaries, and action items"
        Button { height: Theme.sp(30); size: Theme.tSub; text: "Open"; onClicked: { Meeting.startView = "past"; Island.open("meeting", Island.screen, Island.via, "island"); } }
    }
}
