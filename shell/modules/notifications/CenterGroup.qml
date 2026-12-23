// One app's notifications in the center.
//
//   [icon] T3 Code  3                       3 more  Clear 3
//   ┌───────────────────────────────────────────────┐
//   │ newest notification                            │
//   └───────────────────────────────────────────────┘
//     └─────────────────────────────────────────┘      ← collapsed: the rest
//        └───────────────────────────────────┘           peek out underneath
//
// Collapsed, a group is a stack like the toasts': the newest on top, up to
// two plates peeking out below it. "Clear N" takes the whole group and leaves
// a ghost row in its place ([icon] App · N cleared  Undo) while Notifs holds
// the clear.
import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.config
import qs.components
import qs.services

Item {
    id: group

    required property var modelData
    required property int index
    property var center
    property bool expanded: false
    property bool canFold: true
    signal toggled()

    readonly property bool ghost: !!modelData.ghost
    readonly property var items: modelData.items
    readonly property int count: items.length
    readonly property bool stacked: !expanded && count > 1
    readonly property int peeks: stacked ? Math.min(2, count - 1) : 0
    readonly property string title: modelData.label || modelData.app
    readonly property bool clearHot: clearArea.containsMouse && !ghost

    width: ListView.view ? ListView.view.width : 0
    readonly property real fullH: ghost ? ghostRow.height
        : header.height + Theme.s2 + (listOn ? (listLoader.item ? listLoader.item.height : 0) : first.height + peeks * Theme.s2)
    readonly property bool still: Theme.reduceMotion || (!!group.center && group.center.instant)

    property bool swapping: false
    property real lastH: 0
    property bool lastExpanded: false
    property bool lastGhost: false
    Spring {
        id: swapSpring
        tier: Theme.springModerate
        epsilon: 0.25
        onSettledChanged: if (settled) group.swapping = false
    }
    function sway(from) {
        if (swapping) return;
        swapSpring.snap(from);
        swapping = true;
    }
    onFullHChanged: {
        if ((lastExpanded !== expanded || ghost !== lastGhost) && !still && lastH > 0 && Math.abs(lastH - fullH) > 1) sway(lastH);
        if (swapping && !clearing) swapSpring.target = fullH;
        lastExpanded = expanded;
        lastGhost = ghost;
        lastH = fullH;
    }
    height: swapping ? swapSpring.value : fullH
    clip: swapping

    property bool listOn: false
    property bool fanning: false
    function openList() {
        if (expanded && !listOn) {
            fanning = true;
            Qt.callLater(() => group.fanning = false);
        }
        listOn = expanded;
    }
    onExpandedChanged: openList()
    Component.onCompleted: { openList(); lastH = fullH; lastExpanded = expanded; lastGhost = ghost; }

    property bool clearing: false
    property real fade: 1
    SequentialAnimation {
        id: clearOut
        NumberAnimation { target: group; property: "fade"; to: 0; duration: Theme.reduceMotion ? 0 : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        ScriptAction {
            script: {
                if (group.center) group.center.clearGroup(group.modelData.key);
                group.clearing = false;
                if (!group.ghost) fadeIn.restart();
            }
        }
    }
    function clearAll() {
        if (clearing || ghost) return;
        if (!still) {
            sway(height);
            swapSpring.target = ghostRow.height;
        }
        clearing = true;
        if (group.center) group.center.stepOff(group.items);
        clearOut.start();
    }
    onGhostChanged: {
        clearOut.stop();
        clearing = false;
        if (swapping) swapSpring.target = fullH;
        fade = 0;
        fadeIn.restart();
    }
    NumberAnimation { id: fadeIn; target: group; property: "fade"; to: 1; duration: Theme.reduceMotion ? 0 : Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }

    Item {
        id: header
        visible: !group.ghost
        opacity: group.fade
        width: parent.width
        height: Theme.sp(26)

        HoverHandler { id: headerHover }

        Row {
            anchors.left: parent.left
            anchors.leftMargin: Theme.s1
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s2

            AppMark {
                anchors.verticalCenter: parent.verticalCenter
                entry: group.modelData
            }
            NotifSender {
                anchors.verticalCenter: parent.verticalCenter
                available: group.width - moreRow.width - Theme.sp(60)
                elide: Text.ElideRight
                sender: group.title
                size: Theme.tBody
                weight: Theme.wSemibold
                color: Theme.textSecondary
            }
            Rectangle {
                visible: group.count > 1
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.sp(16); radius: height / 2
                width: countLabel.implicitWidth + Theme.s3
                color: Theme.pill
                border.width: 1
                border.color: Theme.edge(0)
                Label {
                    id: countLabel
                    rounded: true
                    anchors.centerIn: parent
                    text: group.count
                    size: Theme.tCaption
                    weight: Theme.wSemibold
                    tabular: true
                    color: Theme.textSecondary
                }
            }
        }

        Row {
            id: moreRow
            layoutDirection: Qt.RightToLeft
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s2

            Rectangle {
                visible: group.canFold && group.count > 1
                height: Theme.sp(22); radius: height / 2
                width: lessLabel.implicitWidth + Theme.sp(18)
                color: lessArea.containsMouse ? Theme.pillHover : Theme.pill
                border.width: 1
                border.color: lessArea.containsMouse ? Theme.edge(2) : Theme.edge(1)
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                Label {
                    id: lessLabel
                    anchors.centerIn: parent
                    text: group.expanded ? "Show less" : group.count - 1 + " more"
                    size: Theme.tFootnote
                    weight: Theme.wSemibold
                }
                MouseArea {
                    id: lessArea
                    anchors.fill: parent
                    anchors.margins: -2
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: group.toggled()
                }
                Accessible.role: Accessible.Button
                Accessible.name: (group.expanded ? "Show less from " : "Show all from ") + group.title
                Accessible.onPressAction: group.toggled()
            }
            Rectangle {
                opacity: headerHover.hovered || group.expanded || clearArea.activeFocus ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }
                height: Theme.sp(22); radius: height / 2
                width: clearLabel.implicitWidth + Theme.sp(18)
                color: group.clearHot ? Theme.tint(Theme.red, Theme.tintChip) : Theme.pill
                border.width: 1
                border.color: group.clearHot ? Qt.alpha(Theme.red, 0.35) : Theme.edge(1)
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                Label {
                    id: clearLabel
                    anchors.centerIn: parent
                    text: "Clear " + group.count
                    size: Theme.tFootnote
                    weight: Theme.wSemibold
                    tabular: true
                    color: group.clearHot ? Theme.redText : Theme.textPrimary
                }
                MouseArea {
                    id: clearArea
                    anchors.fill: parent
                    anchors.margins: -Theme.s1
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: group.clearAll()
                }
                Accessible.role: Accessible.Button
                Accessible.name: "Clear " + group.count + " from " + group.title
                Accessible.description: "Shift+Delete"
                Accessible.onPressAction: group.clearAll()
            }
        }
    }

    Item {
        id: stackView
        visible: !group.expanded && !group.ghost
        opacity: group.fade
        Accessible.role: group.stacked ? Accessible.Button : Accessible.Grouping
        Accessible.name: group.stacked ? group.title + ", " + group.count + " notifications" : group.title
        Accessible.expandable: group.stacked
        Accessible.expanded: group.expanded
        Accessible.onPressAction: if (group.stacked) stackView.unfold()
        anchors.top: header.bottom
        anchors.topMargin: Theme.s2
        width: parent.width
        height: first.height + group.peeks * Theme.s2

        Repeater {
            model: group.peeks
            Item {
                required property int index
                readonly property int depth: index + 1
                width: stackView.width * (1 - Theme.stackScaleStep * depth)
                x: (stackView.width - width) / 2
                y: first.height + Theme.s2 * (depth - 1)
                height: Theme.s2
                clip: true
                Rectangle {
                    width: parent.width
                    height: Theme.sp(36)
                    y: parent.height - height
                    radius: Theme.r3
                    color: Theme.cardTop
                    opacity: parent.depth === 1 ? 0.8 : 0.5
                    border.width: 1
                    border.color: group.clearHot ? Qt.alpha(Theme.red, 0.35) : Theme.edge(1)
                }
            }
        }

        function unfold() {
            if (!group.center) return;
            group.center.setExpanded(group.modelData.key, true);
            group.center.keyboard = false;
        }
        CenterRow {
            id: first
            item: group.items[0] || null
            center: group.center
            folded: group.stacked
            groupDoomed: group.clearHot
            onUnfold: stackView.unfold()
        }
        MouseArea {
            visible: group.stacked
            x: 0; y: first.height + group.peeks * Theme.s2 - height
            width: parent.width; height: Math.max(Theme.hitMin, group.peeks * Theme.s2)
            cursorShape: Qt.PointingHandCursor
            onClicked: stackView.unfold()
            Accessible.ignored: true
        }
    }

    Loader {
        id: listLoader
        active: group.listOn && !group.ghost
        opacity: group.fade
        anchors.top: header.bottom
        anchors.topMargin: Theme.s2
        width: parent.width
        sourceComponent: Component {
            Column {
                width: group.width
                spacing: Theme.s2
                Repeater {
                    model: ScriptModel { values: group.items }
                    CenterRow {
                        required property var modelData
                        required property int index
                        item: modelData
                        center: group.center
                        startShown: group.fanning
                        groupDoomed: group.clearHot
                    }
                }
            }
        }
    }

    Item {
        id: ghostRow
        visible: group.ghost
        opacity: group.fade
        width: parent.width
        height: Theme.sp(40)
        Accessible.role: Accessible.Grouping
        Accessible.name: group.title + ", " + (group.modelData.count || 0) + " cleared"

        property real drain: 0
        function restartDrain() {
            drainRun.stop();
            const at = Number(group.modelData.latest) || Date.now();
            const left = Math.max(0, at + Theme.undoMs - Date.now());
            drain = left / Theme.undoMs;
            drainRun.duration = left;
            if (left > 0) drainRun.start();
        }
        NumberAnimation { id: drainRun; target: ghostRow; property: "drain"; to: 0 }
        Connections {
            target: group
            function onModelDataChanged() { if (group.ghost) ghostRow.restartDrain(); }
            function onGhostChanged() { if (group.ghost) ghostRow.restartDrain(); else drainRun.stop(); }
        }
        Component.onCompleted: if (group.ghost) restartDrain()

        Rectangle {
            anchors.fill: parent
            radius: Theme.r3
            color: "transparent"
            border.width: 1
            border.color: Theme.edge(1)
        }
        Row {
            anchors { left: parent.left; leftMargin: Theme.s3; verticalCenter: parent.verticalCenter }
            spacing: Theme.s2
            AppMark {
                anchors.verticalCenter: parent.verticalCenter
                entry: group.modelData
                opacity: 0.7
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, ghostRow.width - undoPill.width - Theme.sp(72))
                elide: Text.ElideRight
                text: group.title + " · " + (group.modelData.count || 0) + " cleared"
                size: Theme.tSub
                color: Theme.textTertiary
                tabular: true
            }
        }
        Rectangle {
            id: undoPill
            anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
            height: Theme.sp(26); radius: height / 2
            width: undoRow.implicitWidth + Theme.s4
            color: undoArea.containsMouse ? Theme.pillHover : Theme.pill
            border.width: 1
            border.color: undoArea.containsMouse ? Theme.edge(2) : Theme.edge(1)
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
            Row {
                id: undoRow
                anchors.centerIn: parent
                spacing: Theme.s1
                Shape {
                    id: ring
                    readonly property real d: Theme.sp(Theme.tFootnote)
                    width: d; height: d
                    anchors.verticalCenter: parent.verticalCenter
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Theme.edge(2); strokeWidth: 2; fillColor: "transparent"
                        PathAngleArc { centerX: ring.d / 2; centerY: ring.d / 2; radiusX: ring.d / 2 - 1; radiusY: ring.d / 2 - 1; startAngle: -90; sweepAngle: 360 }
                    }
                    ShapePath {
                        strokeColor: Theme.textSecondary; strokeWidth: 2; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                        PathAngleArc { centerX: ring.d / 2; centerY: ring.d / 2; radiusX: ring.d / 2 - 1; radiusY: ring.d / 2 - 1; startAngle: -90; sweepAngle: 360 * ghostRow.drain }
                    }
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Undo"
                    size: Theme.tSub
                    weight: Theme.wMedium
                }
            }
            MouseArea {
                id: undoArea
                anchors.fill: parent
                anchors.margins: -Theme.s1
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Notifs.undoClear()
            }
            activeFocusOnTab: group.ghost
            Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Notifs.undoClear(); e.accepted = true; } }
            FocusRing { cornerRadius: undoPill.radius }
            Accessible.role: Accessible.Button
            Accessible.name: "Undo: bring back " + (group.modelData.count || 0) + " from " + group.title
            Accessible.description: "Control+Z"
            Accessible.onPressAction: Notifs.undoClear()
        }
    }
}
