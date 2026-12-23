import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/welcomeNotes.mjs" as W
import "../../services/shortcutMeta.mjs" as SM

FocusScope {
    id: wp
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("welcome")
    implicitWidth: Theme.panelS
    implicitHeight: Math.min(Theme.panelMaxH, col.implicitHeight + buttons.height + Theme.s5 + Theme.s5 + Theme.s3)
    focus: true

    property string shownMode: ""
    property string activeGroup: ""
    property bool firstEntryDone: Theme.reduceMotion || Welcome.mode === ""
    readonly property real swapOpacity: Theme.reduceMotion ? 1 : Math.max(0, Math.min(1, swapSpring.value))
    readonly property real swapOffset: Theme.reduceMotion ? 0 : (1 - Math.max(0, Math.min(1, swapSpring.value))) * Theme.s2
    readonly property bool first: shownMode === "first"
    readonly property var grouped: W.groupNotes(Welcome.notes)
    readonly property var visibleGroups: activeGroup === "" ? grouped : grouped.filter(g => g.group === activeGroup)
    readonly property int totalNotes: Welcome.notes ? Welcome.notes.length : 0

    function groupColor(tone) {
        if (tone === "green") return Theme.green;
        if (tone === "blue") return Theme.blue;
        if (tone === "purple") return Theme.purple;
        if (tone === "accent") return Theme.accent;
        return Theme.textSecondary;
    }

    function pickGroup(name) {
        if (activeGroup === name) return;
        firstEntryDone = true;
        activeGroup = name;
        flick.contentY = 0;
        swapSpring.replay(0.4);
    }

    Component.onCompleted: {
        const ceremony = Welcome.mode !== "";
        shownMode = Welcome.tour ? "first" : Welcome.mode || "new";
        Welcome.tour = false;
        swapSpring.settle();
        if (!Theme.reduceMotion && ceremony) {
            enterAnim.start();
            entryDoneTimer.start();
        } else firstEntryDone = true;
    }
    Component.onDestruction: Welcome.markSeen()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            event.accepted = true;
            Island.close();
            return;
        }
        if (event.key !== Qt.Key_PageDown && event.key !== Qt.Key_PageUp) return;
        const offset = (event.key === Qt.Key_PageDown ? 1 : -1) * (flick.height - Theme.s4);
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY + offset));
        event.accepted = true;
    }
    Keys.onEscapePressed: Island.close()

    Spring {
        id: swapSpring
        tier: Theme.springModerate
        target: 1
        epsilon: 0.005
    }

    Timer {
        id: entryDoneTimer
        interval: Theme.enterMs + Theme.staggerAt(4)
        onTriggered: wp.firstEntryDone = true
    }

    ParallelAnimation {
        id: enterAnim
        NumberAnimation { target: heroWrap; property: "opacity"; from: 0; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: heroShift; property: "y"; from: Theme.s2; to: 0; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: markBadge; property: "scale"; from: 0.95; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }

    readonly property var chords: [
        { keys: KeyBinds.capsFor("SUPER+A"), what: "Find an app or file" },
        { keys: KeyBinds.capsFor("SUPER+CTRL+I"), what: "Open Settings" },
        { keys: KeyBinds.capsFor("SUPER+L"), what: "Lock the screen" },
        { keys: KeyBinds.capsFor("SUPER+SLASH"), what: "Every shortcut" }
    ].filter(c => c.keys.length > 0)
    readonly property var essentialWords: ({
        "SUPER+CTRL+RETURN": "The notch: its card, the toasts, the capsules",
        "SUPER+SHIFT+BACKSPACE": "Dismiss the newest, keeping your window",
        "SUPER+CTRL+N": "Go to what needs you",
        "SUPER+N": "Notifications, to read and answer",
        "SUPER+CTRL+SPACE": "Open Controls",
        "SUPER+BACKSPACE": "Power menu · Settings → Power & Idle",
        "SUPER+A": "Launcher",
        "SUPER+CTRL+A": "The agent that needs you"
    })
    readonly property var essentials: SM.ESSENTIALS.map(aid => ({ keys: KeyBinds.capsFor(aid), what: essentialWords[aid] || "" }))
        .filter(e => e.keys.length > 0 && e.what)
    function unshown(list, shown) {
        return list.filter(e => !shown.some(c => c.keys.join("+") === e.keys.join("+")));
    }
    readonly property var essentialsShown: first ? unshown(essentials, chords) : essentials
    property real capW: 0
    property real chordWidth: 0

    Flickable {
        id: flick
        x: Theme.s4; y: Theme.s4
        width: parent.width - Theme.s4 * 2
        height: parent.height - Theme.s5 - buttons.height - Theme.s4
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
            id: col
            width: flick.width
            spacing: Theme.s3

            Item {
                id: heroWrap
                width: parent.width
                height: Math.max(markBadge.height, heroText.implicitHeight)
                transform: Translate { id: heroShift; y: 0 }

                Rectangle {
                    id: markBadge
                    width: Theme.sp(38); height: width
                    radius: Theme.r2
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.wash(2)
                    border.width: 1
                    border.color: Theme.edge(2)

                    Image {
                        anchors.centerIn: parent
                        width: Theme.sp(26); height: width
                        source: Qt.resolvedUrl("../../assets/brand/kuwai-mark-on-dark.svg")
                        sourceSize: Qt.size(Theme.sp(52), Theme.sp(52))
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true; smooth: true; mipmap: true
                    }
                }

                Column {
                    id: heroText
                    anchors {
                        left: markBadge.right; leftMargin: Theme.s3
                        right: versionChip.visible ? versionChip.left : parent.right
                        rightMargin: versionChip.visible ? Theme.s2 : 0
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: Theme.s1 / 2

                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: wp.first ? "Welcome to kuwai" : "What’s new"
                        size: Theme.tTitle2; weight: Theme.wSemibold
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: wp.first
                            ? "Super is the Windows key. On a Mac keyboard, use Command."
                            : wp.totalNotes > 0
                                ? wp.totalNotes + (wp.totalNotes === 1 ? " highlight" : " highlights")
                                  + (wp.grouped.length > 1 ? " · " + wp.grouped.length + " areas" : "")
                                : "Release notes for kuwai " + Welcome.version
                        size: Theme.tFootnote
                        color: Theme.textSecondary
                        tabular: true
                    }
                }

                Ui.Chip {
                    id: versionChip
                    visible: !wp.first && Welcome.version !== ""
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    maxWidth: Math.round(heroWrap.width * 0.36)
                    text: "v" + Welcome.version
                    tone: Theme.accent
                }
            }

            Label {
                visible: wp.first
                width: parent.width
                wrapMode: Text.Wrap
                text: "You’re ready. Choose Done to skip setup. Search for Welcome in the launcher to come back."
                color: Theme.textSecondary
                size: Theme.tSub
            }

            Ui.Card {
                visible: wp.first
                spacing: Theme.s2
                Repeater {
                    model: wp.chords
                    Item {
                        required property var modelData
                        width: parent.width
                        id: chordRow
                        readonly property bool stacked: wp.chordWidth > width * 0.48
                        height: stacked ? caps.height + Theme.s1 + what.implicitHeight : Math.max(caps.height, what.implicitHeight)
                        Row {
                            id: caps
                            y: chordRow.stacked ? 0 : Math.round((chordRow.height - height) / 2)
                            onImplicitWidthChanged: wp.chordWidth = Math.max(wp.chordWidth, implicitWidth)
                            spacing: Theme.s1
                            Repeater { model: modelData.keys; KeyCap { required property string modelData; text: modelData; size: Theme.tFootnote } }
                        }
                        Label {
                            id: what
                            x: chordRow.stacked ? 0 : wp.chordWidth + Theme.s3
                            width: parent.width - x
                            y: chordRow.stacked ? caps.height + Theme.s1 : Math.round((chordRow.height - height) / 2)
                            wrapMode: Text.Wrap
                            text: modelData.what
                            size: Theme.tBody
                        }
                    }
                }
            }

            SettingsGroup {
                visible: wp.first
                title: "Try it now"
                SettingsRow {
                    label: "Open the launcher"
                    detail: "Apps, files, settings and more"
                    Ui.Button {
                        kind: "secondary"
                        height: Theme.sp(28); size: Theme.tFootnote
                        text: "Launcher"
                        onClicked: Island.open("launcher", Island.screen, Island.via)
                    }
                }
                SettingsRow {
                    label: "Switch theme"
                    detail: "Colors and wallpaper"
                    Ui.Button {
                        kind: "secondary"
                        height: Theme.sp(28); size: Theme.tFootnote
                        text: "Themes"
                        onClicked: Island.open("theme", Island.screen, Island.via, "island")
                    }
                }
                SettingsRow {
                    label: "Power & Idle"
                    detail: "When the screen dims, locks and sleeps"
                    Ui.Button {
                        kind: "secondary"
                        height: Theme.sp(28); size: Theme.tFootnote
                        text: "Power"
                        onClicked: Island.openSettings("power")
                    }
                }
                SettingsRow {
                    label: "Displays"
                    detail: "Scale, refresh rate, sleep"
                    Ui.Button {
                        kind: "secondary"
                        height: Theme.sp(28); size: Theme.tFootnote
                        text: "Displays"
                        onClicked: Island.openSettings("displays")
                    }
                }
            }

            SettingsGroup {
                visible: wp.first
                title: "Optional · change these anytime"
                SettingsRow {
                    label: "Clipboard history"
                    detail: "Text and images you copy, until you clear them"
                    Toggle { on: Welcome.collecting("clipboard"); onToggled: Welcome.setCollecting("clipboard", !on) }
                }
                SettingsRow {
                    label: "GitHub and Gmail"
                    detail: "Reads GitHub notifications, including private repositories. Gmail needs separate setup."
                    Toggle { on: Welcome.collecting("feeds"); onToggled: Welcome.setCollecting("feeds", !on) }
                }
            }

            Ui.Card {
                id: essCard
                visible: wp.first || wp.activeGroup === ""
                spacing: Theme.s2
                Accessible.role: Accessible.List
                Accessible.name: "Essentials: notch and notifications without a mouse"
                Column {
                    width: parent.width
                    spacing: Theme.s1 / 2
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "Essentials"
                        size: Theme.tSub; weight: Theme.wSemibold
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "Notch, notifications and controls without a mouse"
                        size: Theme.tFootnote
                        color: Theme.textSecondary
                    }
                }
                Repeater {
                    model: wp.essentialsShown
                    Item {
                        id: essRow
                        required property var modelData
                        readonly property bool stacked: wp.capW > width * 0.48
                        width: parent.width
                        height: stacked ? essKeys.height + Theme.s1 + essWhat.implicitHeight : Math.max(essKeys.height, essWhat.implicitHeight)
                        Accessible.role: Accessible.ListItem
                        Accessible.name: modelData.keys.join(" + ") + ": " + modelData.what
                        Row {
                            id: essKeys
                            y: essRow.stacked ? 0 : Math.round((essRow.height - height) / 2)
                            spacing: Theme.s1
                            onImplicitWidthChanged: wp.capW = Math.max(wp.capW, implicitWidth)
                            Repeater { model: essRow.modelData.keys; KeyCap { required property string modelData; text: modelData; size: Theme.tFootnote } }
                        }
                        Label {
                            id: essWhat
                            x: essRow.stacked ? 0 : wp.capW + Theme.s3
                            y: essRow.stacked ? essKeys.height + Theme.s1 : Math.round((essRow.height - implicitHeight) / 2)
                            width: essRow.width - x
                            wrapMode: Text.Wrap
                            text: essRow.modelData.what
                            size: Theme.tBody
                        }
                    }
                }
            }

            Item {
                id: filterWrap
                visible: !wp.first && wp.grouped.length > 1
                width: parent.width
                height: filterFlow.implicitHeight
                readonly property var filterModel: [{ group: "", label: "All", icon: "sparkle" }].concat(wp.grouped.map(g => ({ group: g.group, label: g.group, icon: g.icon })))
                readonly property int activeIndex: Math.max(0, filterModel.findIndex(m => m.group === wp.activeGroup))

                FluidHighlight {
                    z: 0
                    target: filterRep.count > filterWrap.activeIndex ? filterRep.itemAt(filterWrap.activeIndex) : null
                    lit: target !== null
                    radius: Theme.sp(26) / 2
                    fill: Theme.tint(Theme.accent, Theme.tintChip)
                    edge: Qt.alpha(Theme.accent, 0.36)
                    glideKeys: true
                }

                Flow {
                    id: filterFlow
                    z: 1
                    width: parent.width
                    spacing: Theme.s2

                    Repeater {
                        id: filterRep
                        model: filterWrap.filterModel
                        Rectangle {
                            id: pill
                            required property var modelData
                            required property int index
                            function step(d) {
                                const to = filterRep.itemAt(pill.index + d);
                                if (!to) return;
                                to.forceActiveFocus(Qt.TabFocusReason);
                                wp.pickGroup(to.modelData.group);
                            }
                            Keys.onLeftPressed: pill.step(-1)
                            Keys.onRightPressed: pill.step(1)
                            readonly property bool selected: wp.activeGroup === modelData.group
                            width: pillRow.implicitWidth + Theme.s3 + Theme.s2
                            height: Theme.sp(26)
                            radius: height / 2
                            color: selected ? "transparent" : pillArea.containsMouse ? Theme.wash(2) : Theme.wash(1)
                            border.width: selected ? 0 : 1
                            border.color: Theme.edge(1)
                            scale: pillArea.pressed ? Theme.pressScale : 1
                            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                            Behavior on scale { NumberAnimation { duration: pillArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

                            Row {
                                id: pillRow
                                anchors.centerIn: parent
                                spacing: Theme.s1
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: pill.modelData.icon
                                    style: pill.selected ? "fill" : "regular"
                                    size: Theme.tFootnote
                                    color: pill.selected ? Theme.accent : Theme.textTertiary
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: pill.modelData.label
                                    size: Theme.tFootnote
                                    weight: Theme.wMedium
                                    color: pill.selected ? Theme.textPrimary : Theme.textSecondary
                                }
                            }
                            MouseArea {
                                id: pillArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: wp.pickGroup(pill.modelData.group)
                            }
                            activeFocusOnTab: true
                            Accessible.role: Accessible.PageTab
                            Accessible.name: pill.modelData.label
                            Accessible.selected: pill.selected
                            Accessible.onPressAction: wp.pickGroup(pill.modelData.group)
                            Keys.onReturnPressed: wp.pickGroup(pill.modelData.group)
                            Keys.onSpacePressed: wp.pickGroup(pill.modelData.group)
                            FocusRing { cornerRadius: pill.radius }
                        }
                    }
                }
            }

            Column {
                visible: !wp.first
                width: parent.width
                spacing: Theme.s3
                opacity: wp.swapOpacity
                transform: Translate { y: wp.swapOffset }

                Repeater {
                    model: wp.visibleGroups
                    Item {
                        id: cardSlot
                        required property var modelData
                        required property int index
                        readonly property color accentTone: wp.groupColor(modelData.tone)
                        width: parent.width
                        implicitHeight: groupCard.implicitHeight
                        height: implicitHeight
                        opacity: Theme.reduceMotion || wp.firstEntryDone ? 1 : 0
                        transform: Translate { id: cardShift; y: Theme.reduceMotion || wp.firstEntryDone ? 0 : Theme.s2 }

                        Component.onCompleted: {
                            if (!Theme.reduceMotion && !wp.firstEntryDone) cardIn.start();
                        }
                        SequentialAnimation {
                            id: cardIn
                            PauseAnimation { duration: Theme.staggerAt(cardSlot.index) }
                            ParallelAnimation {
                                NumberAnimation { target: cardSlot; property: "opacity"; from: 0; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                                NumberAnimation { target: cardShift; property: "y"; from: Theme.s2; to: 0; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                            }
                        }

                        Ui.Card {
                            id: groupCard
                            padding: Theme.s3
                            spacing: Theme.s2

                            Item {
                                width: parent.width
                                height: Theme.sp(26)

                                Rectangle {
                                    id: iconWell
                                    width: Theme.sp(24); height: width
                                    radius: Theme.r1
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Theme.tint(cardSlot.accentTone, Theme.tintChip)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: cardSlot.modelData.icon
                                        style: "duotone"
                                        size: Theme.tBody
                                        color: cardSlot.accentTone
                                    }
                                }
                                Label {
                                    anchors {
                                        left: iconWell.right; leftMargin: Theme.s2
                                        right: countTag.left; rightMargin: Theme.s2
                                        verticalCenter: parent.verticalCenter
                                    }
                                    elide: Text.ElideRight
                                    text: cardSlot.modelData.group
                                    size: Theme.tSub; weight: Theme.wSemibold
                                    color: Theme.textPrimary
                                }
                                Label {
                                    id: countTag
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    text: cardSlot.modelData.items.length
                                    size: Theme.tCaption; weight: Theme.wMedium
                                    color: Theme.textTertiary
                                    tabular: true
                                }
                            }

                            Repeater {
                                model: cardSlot.modelData.items
                                Column {
                                    id: noteWrap
                                    required property var modelData
                                    required property int index
                                    width: parent.width
                                    spacing: Theme.s2

                                    Rectangle {
                                        visible: noteWrap.index > 0
                                        width: parent.width
                                        height: 1
                                        color: Theme.cardEdge
                                    }

                                    Item {
                                        width: parent.width
                                        height: noteTextCol.implicitHeight

                                        Rectangle {
                                            width: Theme.s1 + 1; height: width
                                            radius: width / 2
                                            x: Theme.s1 / 2
                                            y: Math.round(Theme.sp(Theme.tBody) * 0.45)
                                            color: Qt.alpha(cardSlot.accentTone, 0.85)
                                        }

                                        Column {
                                            id: noteTextCol
                                            anchors { left: parent.left; leftMargin: Theme.s4; right: parent.right }
                                            spacing: Theme.s1 / 2

                                            Label {
                                                width: parent.width
                                                wrapMode: Text.Wrap
                                                text: noteWrap.modelData.lead
                                                size: Theme.tSub
                                                weight: noteWrap.modelData.detail !== "" ? Theme.wMedium : Theme.wRegular
                                                color: Theme.textPrimary
                                                lineHeight: 1.32
                                            }
                                            Label {
                                                visible: noteWrap.modelData.detail !== ""
                                                width: parent.width
                                                wrapMode: Text.Wrap
                                                text: noteWrap.modelData.detail
                                                size: Theme.tFootnote
                                                color: Theme.textSecondary
                                                lineHeight: Theme.leadRead
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Ui.EmptyState {
                    visible: wp.totalNotes === 0
                    width: parent.width
                    icon: "list-bullets"
                    title: "No notes for this version"
                    body: "Open the full changelog to read every release."
                }
            }
        }
    }
    ScrollFade { flickable: flick }
    ScrollHint { flickable: flick; inside: true }

    Row {
        id: buttons
        anchors { right: parent.right; rightMargin: Theme.s4; bottom: parent.bottom; bottomMargin: Theme.s4 }
        spacing: Theme.s2
        Ui.Button {
            kind: "secondary"
            icon: wp.first ? "keyboard" : "arrow-up-right"
            text: wp.first ? "Shortcuts" : "Full changelog"
            onClicked: wp.first ? Island.open("keys", Island.screen, Island.via)
                                : Apps.open("https://github.com/KitsuneKode/kuwai/blob/main/CHANGELOG.md")
        }
        Ui.Button {
            primary: true
            text: "Done"
            onClicked: Island.close()
        }
    }
}
