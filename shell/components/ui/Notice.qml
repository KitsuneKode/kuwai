// Something to know, in its tone: a mark, a title, a line of detail and at
// most one action. Orange = needs you; red = broke; green = done; white = info.
//
//   Notice { glyph: "\u{f0026}"; title: "Reboot to finish"; detail: "The kernel changed"; action: "Reboot"; onActed: … }
import QtQuick
import qs.config
import qs.components

Rectangle {
    id: n
    property string glyph: ""
    property string icon: ""
    property string iconStyle: "bold"
    property string title
    property string detail
    property color tone: Theme.orange
    property string action: ""
    property int detailLines: 2
    property string actionKind: "secondary"
    property string otherAction: ""
    property string more: ""
    property bool moreShown: false
    signal acted()
    signal otherActed()
    readonly property bool hasMore: more !== ""
    readonly property bool stacked: acts.visible && n.width - Theme.sp(42) - acts.implicitWidth - 24 < Theme.sp(180)
    readonly property real headH: stacked ? col.implicitHeight + acts.height + 30 : Math.max(Theme.sp(48), col.implicitHeight + 20, acts.visible ? acts.height + 16 : 0)

    width: parent ? parent.width : 0
    implicitHeight: headH + (moreText.visible ? moreText.implicitHeight + Theme.s3 : 0)
    height: implicitHeight
    radius: Theme.r3 - 2
    color: Theme.tint(tone, Theme.tintNotice)

    Icon { x: 14; y: n.stacked ? 10 : (n.headH - height) / 2; name: n.icon; nerd: n.glyph; style: n.iconStyle; size: Theme.sp(Theme.glyphM); color: n.tone }
    Column {
        id: col
        x: Theme.sp(42); y: n.stacked ? 10 : (n.headH - implicitHeight) / 2
        width: n.width - x - (acts.visible && !n.stacked ? acts.width + 24 : 14)
        spacing: 2
        Label { width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: n.title; size: Theme.tBody; weight: Theme.wSemibold }
        Label { width: parent.width; wrapMode: Text.Wrap; maximumLineCount: n.detailLines; elide: Text.ElideRight; text: n.detail; size: Theme.tFootnote; color: Theme.textSecondary; visible: text !== "" }
    }
    Row {
        id: acts
        visible: n.action !== "" || n.hasMore
        spacing: Theme.s1
        x: n.stacked ? col.x - Theme.s3 * (moreBtn.visible ? 1 : 0) : n.width - width - 10
        y: n.stacked ? col.y + col.implicitHeight + 10 : (n.headH - height) / 2
        Loader {
            id: moreBtn
            active: n.hasMore
            visible: active
            sourceComponent: Button {
                text: n.moreShown ? "Less" : "More"
                kind: "quiet"
                height: Theme.sp(28)
                onClicked: n.moreShown = !n.moreShown
            }
        }
        Loader {
            active: n.otherAction !== ""
            visible: active
            sourceComponent: Button {
                text: n.otherAction; kind: "quiet"
                height: Theme.sp(28)
                onClicked: n.otherActed()
            }
        }
        Loader {
            active: n.action !== ""
            visible: active
            sourceComponent: Button {
                text: n.action; kind: n.actionKind
                height: Theme.sp(28)
                onClicked: n.acted()
            }
        }
    }
    Label {
        id: moreText
        visible: n.hasMore && n.moreShown
        x: col.x
        y: n.headH
        width: n.width - x - 14
        wrapMode: Text.Wrap
        text: n.more
        size: Theme.tFootnote
        color: Theme.textSecondary
        Accessible.role: Accessible.StaticText
        Accessible.name: n.more
    }
    readonly property string news: visible ? title : ""
    onNewsChanged: if (news) Announce.say(Accessible.name, { wait: Theme.settleMs })
    Accessible.role: Accessible.AlertMessage
    Accessible.name: n.title + (n.detail ? ". " + n.detail : "")
}
