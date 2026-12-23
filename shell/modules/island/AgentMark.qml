import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/providers.mjs" as P

Item {
    id: am
    property string agent: ""
    property string name: ""
    property string model: ""
    property bool t3: false
    readonly property string vendor: {
        const v = P.vendorOf(model);
        return v && v !== AgentArt.markFile(agent) ? v : "";
    }
    implicitWidth: Theme.sp(Theme.s5); implicitHeight: implicitWidth
    Accessible.ignored: true

    Image {
        id: tileImg
        anchors.fill: parent
        readonly property int px: Math.ceil(am.width * Theme.pixelRatio(am))
        sourceSize: Qt.size(px, px)
        source: AgentArt.tile(am.agent)
        asynchronous: true; smooth: true; mipmap: true
    }
    Loader {
        anchors.fill: parent
        active: tileImg.source == "" || tileImg.status === Image.Error
        sourceComponent: MarkTile {
            readonly property var ink: AgentArt.ink(am.agent)
            size: Math.round(am.width)
            tone: am.agent === "other" ? "graphite" : "purple"
            fill: ink || Theme.tileTone(tone)
            icon: am.agent === "other" ? "dots-three" : ""
            letter: am.agent === "other" ? "" : P.monogram(am.name || am.agent).charAt(0).toUpperCase()
        }
    }
    Rectangle {
        visible: am.vendor !== "" && vendorImg.status === Image.Ready
        anchors { right: parent.right; top: parent.top; rightMargin: -Theme.s1; topMargin: -Theme.s1 }
        width: Math.round(am.width * 0.5); height: width; radius: width / 2
        color: Theme.cutout
        Image {
            id: vendorImg
            anchors.centerIn: parent
            width: parent.width - Theme.s1; height: width
            sourceSize: Qt.size(32, 32)
            source: Theme.mark(AgentArt.vendor(am.vendor))
            asynchronous: true; smooth: true; mipmap: true
        }
    }
    Rectangle {
        visible: am.t3 && t3Img.status === Image.Ready
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: -Theme.s1; bottomMargin: -Theme.s1 }
        width: Math.round(am.width * 0.53); height: width; radius: Theme.r1 - 3
        color: Theme.cutout
        Image {
            id: t3Img
            anchors.centerIn: parent
            width: parent.width - 3; height: width
            sourceSize: Qt.size(26, 26)
            source: am.t3 ? (NotifAdapters.entryIcon("t3code") || NotifAdapters.entryIcon("com.t3tools.T3Code") || AgentArt.t3) : ""
            asynchronous: true; smooth: true; mipmap: true
        }
    }
}
