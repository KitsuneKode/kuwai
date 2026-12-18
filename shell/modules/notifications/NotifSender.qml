import QtQuick
import qs.components
import "../../services/notifWeb.mjs" as Web

Label {
    id: label
    required property string sender
    required property real available
    readonly property string service: Web.service(sender)
    readonly property string shortName: Web.label(sender)
    width: Math.max(0, Math.min(implicitWidth, available))
    text: service && metrics.advanceWidth > available ? service : shortName
    Accessible.name: sender
    TextMetrics {
        id: metrics
        font: label.font
        text: label.shortName
    }
}
