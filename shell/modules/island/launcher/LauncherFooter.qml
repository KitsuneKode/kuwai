import QtQuick
import qs.config
import qs.components
import qs.components.ui

Item {
    id: footer
    required property var host
    required property var hints
    readonly property var result: host.results[host.current] || null
    readonly property bool reviewing: !!host.results[0]?.projectTitle
    readonly property bool quick: !reviewing && !host.hands.choosing && host.mode === "search" && !host.todoMode && !host.kuraOnly
        && (!result || result.kind === "findpkg" || (result.kind === "mode" && result.prefix === ">"))
    readonly property bool actionable: quick || !host.hands.choosing && !!result && (["app","dock","window","action","task","worktree","setting","bind","shell","emoji","glyph","symbol","file","kura","todoDone","todoReopen","todoRetry","web","note"].includes(result.kind)
        || result.kind === "vault" || (result.kind === "calc" && result.name !== "…"))
    implicitHeight: Math.max(Theme.controlMin, Theme.sp(24))

    function openQuick() { quickMenu.popup(); }
    ContextMenu {
        id: quickMenu
        target: actions
        bounds: footer.host
        enabled: footer.quick
        title: "Quick actions"
        ContextMenuItem { text: "New to-do…"; glyph: "\u{f012e}"; onTriggered: footer.host.enterMode("todo add " + footer.host.query.trim()) }
        ContextMenuItem { text: "Quick note…"; glyph: "\u{f0219}"; onTriggered: footer.host.enterMode("note " + footer.host.query.trim()) }
        ContextMenuItem { text: "Remind me…"; glyph: "\u{f009a}"; onTriggered: footer.host.enterMode("remind me in 30m to " + footer.host.query.trim()) }
        ContextMenuItem { text: "Browse commands"; glyph: "\u{f0a8c}"; onTriggered: footer.host.enterMode(">") }
    }
    Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s3
        readonly property real room: Math.max(0, footer.width - trailing.width - Theme.s3)
        id: keys
        Repeater {
            model: footer.hints
            Row {
                id: pair
                required property var modelData
                required property int index
                spacing: Theme.s1
                readonly property real start: index === 0 ? 0 : (parts.itemAt(index - 1)?.end ?? keys.room) + keys.spacing
                readonly property real end: start + cap.width + spacing + desc.implicitWidth
                visible: end <= keys.room
                KeyCap { id: cap; anchors.verticalCenter: parent.verticalCenter; text: pair.modelData[0] }
                Label { id: desc; anchors.verticalCenter: parent.verticalCenter; text: pair.modelData[1]; size: Theme.tFootnote; color: Theme.textSecondary }
            }
            id: parts
        }
    }
    Row {
        id: trailing
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s3
        Label {
            visible: !footer.reviewing && !footer.host.hands.choosing && !!footer.host.query && footer.host.mode !== "vault" && !footer.host.procMode && !footer.host.todoMode && Theme.textScale < 1.5
            anchors.verticalCenter: parent.verticalCenter
            text: footer.host.selectable + (footer.host.selectable === 1 ? " result" : " results")
            size: Theme.tSub
            color: Theme.textTertiary
            tabular: true
        }
        Pressable {
            id: actions
            visible: footer.actionable
            enabled: visible
            anchors.verticalCenter: parent.verticalCenter
            width: actionLabel.implicitWidth + Theme.s4
            height: footer.implicitHeight
            label: footer.quick ? "Quick actions" : "Actions for " + (footer.host.onDock ? footer.result?.items?.[footer.host.dockSel]?.name : footer.result?.name || "selection")
            Accessible.role: Accessible.ButtonMenu
            Accessible.description: "Control period or Menu"
            onActivated: footer.host.openActions()
            Rectangle {
                anchors.fill: parent
                color: actions.hovered || actions.activeFocus ? Theme.wash(4) : Theme.wash(2)
                radius: Theme.r1
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
            Row {
                id: actionLabel
                anchors.centerIn: parent
                spacing: Theme.s2
                Label { anchors.verticalCenter: parent.verticalCenter; text: "Actions"; size: Theme.tFootnote; weight: Theme.wMedium }
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "Ctrl+." }
            }
        }
    }
}
