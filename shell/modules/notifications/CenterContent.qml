// What's inside the center's card: header, search, the four views, the key
// hints. Center owns the surface and the motion; this owns the content, and
// is built once per monitor that hosts the card (see Center's Loader).
import QtQuick
import qs.config
import qs.components
import qs.services
import qs.components.ui as Ui

Item {
    id: content

    required property var center
    // Only the hosting monitor's copy polls and meters; the others sleep.
    property bool hosting: false

    // For Center: the pieces it resets, focuses and asks for keys.
    readonly property alias search: search
    readonly property alias sheet: sheet
    readonly property alias tabs: tabs
    readonly property alias notifications: notifications
    readonly property alias sound: sound
    readonly property alias display: display
    readonly property alias tips: tipLayer
    readonly property var order: !center.inIsland ? ["notifications", "sound", "controls"]
                                 : center.tab === "notifications" ? ["notifications"] : ["controls", "sound"]

    function currentView() {
        return ({ notifications: notifications, sound: sound, controls: display })[center.tab] || notifications;
    }
    readonly property int inset: Theme.s4
    readonly property real wantH: pages.y + Theme.s4 + footer.height + Theme.s4
                                  + Math.max(160, currentView().naturalHeight || 0)
    property bool usedKeys: false
    property bool searchOpen: false
    readonly property bool searchTucked: center.tab === "controls" && search.text === "" && !searchOpen
    readonly property string tab: center.tab
    onTabChanged: searchOpen = false
    function openSearch() { searchOpen = true; search.forceActiveFocus(); }
    function reset() {
        usedKeys = false;
        searchOpen = false;
        search.text = "";
        sheet.open = false;
        notifications.reset();
        sound.reset();
        display.reset();
    }

    readonly property string settingsPage: ({ notifications: "notifs", sound: "sound", controls: "displays" })[content.center.tab] || ""
    readonly property var sections: ({
        notifications: { id: "notifications", label: "Notifications", glyph: "bell", badge: notifications.unreadCount },
        sound: { id: "sound", label: "Sound", glyph: "speaker-high" },
        controls: { id: "controls", label: "Controls", glyph: "sliders-horizontal" }
    })
    Item {
        id: header
        x: content.inset; y: content.inset
        width: content.width - 2 * content.inset
        readonly property real line: Math.max(Theme.sp(26), title.implicitHeight)
        readonly property bool stack: side.width > 0 && title.implicitWidth + Theme.s3 + side.width > width
        height: stack ? line + Theme.s2 + side.height : Math.max(line, side.height)
        Label {
            id: title
            y: (header.line - implicitHeight) / 2
            width: Math.min(implicitWidth, header.width - (header.stack || side.width === 0 ? 0 : side.width + Theme.s3))
            elide: Text.ElideRight
            text: (content.sections[content.center.tab] || content.sections.notifications).label
            size: Theme.tTitle3; weight: Theme.wSemibold
            Accessible.role: Accessible.Heading
        }
        Row {
            id: side
            x: header.width - width
            y: header.stack ? header.line + Theme.s2 : (header.height - height) / 2
            spacing: Theme.s2
            readonly property bool notifs: content.center.tab === "notifications"
            Ui.Button {
                visible: side.notifs
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.sp(28)
                width: Theme.sp(28)
                kind: "quiet"
                icon: "moon-stars"
                label: Notifs.dnd ? "Do Not Disturb is on" : Notifs.dndMute ? "Do Not Disturb (held while sharing)" : "Do Not Disturb"
                tone: Notifs.dnd ? Theme.textPrimary : Theme.textSecondary
                onClicked: Notifs.toggleUserDnd()
            }
            Ui.Button {
                visible: side.notifs && Notifs.items.length > 0 && !notifications.narrowed && !notifications.undoing
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.sp(28)
                size: Theme.tFootnote
                text: "Clear"
                onClicked: notifications.clearAll()
            }
            Ui.Button {
                visible: content.searchTucked
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.sp(28)
                width: Theme.sp(28)
                kind: "quiet"
                icon: "magnifying-glass"
                label: "Search controls"
                tone: Theme.textSecondary
                onClicked: content.openSearch()
            }
            UndoPill {
                anchors.verticalCenter: parent.verticalCenter
                live: side.notifs && notifications.undoing && Notifs.undoLabel !== ""
                label: Notifs.undoLabel
                count: Notifs.undoCount
                onUndoRequested: Notifs.undoClear()
            }
            SectionChips {
                id: tabs
                visible: content.order.length > 1
                anchors.verticalCenter: parent.verticalCenter
                model: content.order.map(id => content.sections[id])
                current: content.center.tab
                onPicked: id => { Notifs.centerTab = id; search.forceActiveFocus(); }
            }
        }
    }

    // ── Search ───────────────────────────────────────────────────────────
    Rectangle {
        id: searchBox
        anchors { left: parent.left; right: parent.right; top: header.bottom; margins: content.inset; topMargin: Theme.s3 * reveal }
        readonly property bool want: !content.searchTucked
        property real reveal: want ? 1 : 0
        onWantChanged: {
            revealAnim.stop();
            if (want && !Theme.reduceMotion && content.center.tab === "controls") revealAnim.start();
            else reveal = want ? 1 : 0;
        }
        NumberAnimation { id: revealAnim; target: searchBox; property: "reveal"; from: 0; to: 1; duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        height: Theme.sp(36) * reveal
        opacity: reveal
        clip: true
        radius: Theme.r2
        color: Theme.wash(search.activeFocus ? 2 : 1)
        border.width: 1
        // Focused: a soft white edge, not the accent (that means "where you are").
        border.color: search.activeFocus ? Theme.edge(3) : Theme.edge(0)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }

        Icon {
            id: searchGlyph
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            name: "magnifying-glass"
            size: Theme.sp(Theme.glyphS)
            color: Theme.textTertiary
        }

        TextInput {
            id: search
            anchors { left: searchGlyph.right; right: clearSearch.left; top: parent.top; bottom: parent.bottom; leftMargin: 9; rightMargin: 6 }
            verticalAlignment: TextInput.AlignVCenter
            onTextChanged: {
                content.center.query = text;
                Qt.callLater(() => content.currentView().selectFirst());
            }
            color: Theme.textPrimary
            selectionColor: Qt.alpha(Theme.accent, 0.45)
            selectedTextColor: Theme.textPrimary
            font.family: Theme.fontText
            readonly property int px: Math.round(Theme.tBody * Theme.textScale)
            font.pixelSize: px
            font.variableAxes: ({ "opsz": Theme.opszFor(px), "wght": Theme.wRegular })
            font.letterSpacing: Theme.tracking(px, false)
            renderType: Text.NativeRendering
            cursorDelegate: SpringCaret {}
            clip: true

            Label {
                visible: search.text === ""
                width: parent.width
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
                text: ({ notifications: "Search notifications", sound: "Search sound", controls: "Search controls" })[content.center.tab] || "Search"
                size: Theme.tBody
                color: Theme.textTertiary
            }

            Keys.onPressed: event => {
                const k = event.key;
                if ([Qt.Key_Up, Qt.Key_Down, Qt.Key_Return, Qt.Key_Enter, Qt.Key_Tab, Qt.Key_Backtab, Qt.Key_Delete].indexOf(k) >= 0
                    || (k === Qt.Key_Backspace && search.text === ""))
                    content.usedKeys = true;
                const ctrl = event.modifiers & Qt.ControlModifier;
                const alt = event.modifiers & Qt.AltModifier;
                const shift = event.modifiers & Qt.ShiftModifier;
                if ((ctrl && k === Qt.Key_F) || (k === Qt.Key_Slash && !ctrl && content.searchTucked)) {
                    content.openSearch();
                    event.accepted = true;
                    return;
                }
                const help = k === Qt.Key_F1 || (ctrl && k === Qt.Key_Slash)
                          || (k === Qt.Key_Question && search.text === "");
                if (help) {
                    sheet.open = !sheet.open;
                } else if (sheet.open && k === Qt.Key_Escape) {
                    sheet.open = false;
                } else if (ctrl && k === Qt.Key_D) {
                    Notifs.toggleUserDnd();
                } else if (ctrl && shift && (k === Qt.Key_Backspace || k === Qt.Key_Delete) && content.center.tab === "notifications") {
                    notifications.clearAll();
                } else if (k === Qt.Key_Escape) {
                    if (search.text !== "") search.text = "";
                    else if (content.searchOpen && content.center.tab === "controls") content.searchOpen = false;
                    else if (!content.currentView().back || !content.currentView().back())
                        Notifs.centerBack();
                } else if (ctrl && (k === Qt.Key_Tab || k === Qt.Key_Backtab)) {
                    const n = content.order.length;
                    const i = Math.max(0, content.order.indexOf(content.center.tab));
                    Notifs.centerTab = content.order[(i + (k === Qt.Key_Backtab ? n - 1 : 1)) % n];
                } else if (alt && k >= Qt.Key_1 && k < Qt.Key_1 + content.order.length) {
                    Notifs.centerTab = content.order[k - Qt.Key_1];
                } else if (!content.currentView().key(event, search.text === "")) {
                    return;
                }
                event.accepted = true;
            }
        }

        Rectangle {
            id: clearSearch
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.sp(20); height: width; radius: height / 2
            opacity: search.text !== "" ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
            color: clearQueryArea.containsMouse ? Theme.pillHover : Theme.pill
            border.width: 1
            border.color: clearQueryArea.containsMouse ? Theme.edge(2) : Theme.edge(1)
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
            Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
            Icon {
                anchors.centerIn: parent
                color: Theme.textPrimary
                name: "x"
                size: Theme.sp(Theme.tCaption)
            }
            MouseArea {
                id: clearQueryArea
                anchors.fill: parent
                anchors.margins: -Theme.s1
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { search.text = ""; search.forceActiveFocus(); }
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Clear search"
            Accessible.onPressAction: { search.text = ""; search.forceActiveFocus(); }
        }
    }

    // ── The tabs' content: crossfade, a short drift toward the side the new
    // tab sits on (the motion hints where it came from) ────────────────────
    Item {
        id: pages
        anchors { left: parent.left; right: parent.right; top: searchBox.bottom; bottom: footer.top; leftMargin: content.inset; rightMargin: content.inset; topMargin: Theme.s3; bottomMargin: Theme.s4 }

        // A switch crossfades only the two pages involved (12 px drift, none
        // from a key); retargeted mid-way, the more visible page leaves.
        readonly property var rank: ["notifications", "sound", "controls"]
        property string shown: content.center.tab
        property string prev: ""
        property int dir: 1
        property bool keyed: false
        readonly property string asked: content.center.tab
        onAskedChanged: {
            if (asked === shown) return;
            prev = swapT.value >= 0.5 || prev === "" ? shown : prev;
            const seq = content.order.indexOf(asked) >= 0 && content.order.indexOf(prev) >= 0 ? content.order : rank;
            dir = seq.indexOf(asked) >= seq.indexOf(prev) ? 1 : -1;
            keyed = content.usedKeys;
            shown = asked;
            swapT.snap(0);
            swapT.target = 1;
        }
        Spring { id: swapT; tier: Theme.springModerate; target: 1; Component.onCompleted: swapT.settle() }
        function vis(id) { return id === shown ? swapT.value : id === prev ? 1 - swapT.value : 0; }
        function drift(id) {
            if (Theme.reduceMotion || keyed) return 0;
            return id === shown ? dir * 12 * (1 - swapT.value) : id === prev ? -dir * 12 * swapT.value : 0;
        }

        NotificationsView {
            hosting: content.hosting
            searchField: search
            id: notifications
            center: content.center
            anchors.fill: parent
            visible: opacity > 0.01
            opacity: pages.vis("notifications")
            transform: Translate { x: pages.drift("notifications") }
        }
        SoundView {
            hosting: content.hosting
            searchField: search
            id: sound
            center: content.center
            anchors.fill: parent
            visible: opacity > 0.01
            opacity: pages.vis("sound")
            transform: Translate { x: pages.drift("sound") }
        }
        DisplayView {
            hosting: content.hosting
            searchField: search
            id: display
            center: content.center
            anchors.fill: parent
            visible: opacity > 0.01
            opacity: pages.vis("controls")
            transform: Translate { x: pages.drift("controls") }
        }
    }

    // ── Keyboard hints: the few that matter here, as keys ────────────────
    Item {
        id: footer
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: content.inset; bottomMargin: Theme.s4 }
        height: Theme.sp(22)

        // Hairline above: where the list ends and the chrome begins.
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.top; bottomMargin: Theme.s2 }
            height: 1
            color: Theme.wash(1)
        }

        Row {
            id: hints
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14
            opacity: content.usedKeys || sheet.open ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Repeater {
                model: content.center.tab === "notifications"
                    ? (Notifs.undoSurface === "center"
                        ? [{ k: ["↑", "↓"], t: "Select" }, { k: ["↵"], t: "Open" }, { k: ["⌫"], t: "Dismiss" }, { k: ["Ctrl", "Z"], t: "Undo" }]
                        : [{ k: ["↑", "↓"], t: "Select" }, { k: ["↵"], t: "Open" }, { k: ["r"], t: "Reply" }, { k: ["⌫"], t: "Dismiss" }])
                    : [{ k: ["Alt", content.center.inIsland ? "1–2" : "1–3"], t: "Tabs" }, { k: ["Esc"], t: "Close" }]
                Row {
                    id: hint
                    required property var modelData
                    spacing: 5
                    Row {
                        spacing: 3
                        anchors.verticalCenter: parent.verticalCenter
                        Repeater {
                            model: hint.modelData.k
                            KeyCap { required property string modelData; text: modelData }
                        }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: hint.modelData.t
                        size: Theme.tFootnote
                        color: Theme.textTertiary
                    }
                }
            }
        }

        // All shortcuts. The hit area is a sibling, not a child: a child
        // sized to the Row makes the Row lay itself out forever.
        Row {
            id: helpRow
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5
            opacity: helpArea.containsMouse ? 1 : 0.85
            KeyCap { text: "?"; anchors.verticalCenter: parent.verticalCenter }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: "Shortcuts"
                size: Theme.tFootnote
                color: helpArea.containsMouse ? Theme.textSecondary : Theme.textTertiary
            }
        }
        Row {
            id: settingsRow
            anchors.right: helpRow.left
            anchors.rightMargin: Theme.s4
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5
            opacity: settingsArea.containsMouse ? 1 : 0.85
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                color: settingsArea.containsMouse ? Theme.textSecondary : Theme.textTertiary
                name: "gear-six"
                size: Theme.sp(Theme.tFootnote)
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: "Settings"
                size: Theme.tFootnote
                color: settingsArea.containsMouse ? Theme.textSecondary : Theme.textTertiary
            }
        }
        MouseArea {
            id: settingsArea
            anchors { fill: settingsRow; leftMargin: -Theme.s1; rightMargin: -Theme.s1; topMargin: -Theme.s2; bottomMargin: -Theme.s2 }
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Island.openSettings(content.settingsPage)
            Accessible.role: Accessible.Button
            Accessible.name: "Settings"
            Accessible.onPressAction: Island.openSettings(content.settingsPage)
        }
        MouseArea {
            id: helpArea
            anchors.fill: helpRow
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { sheet.open = !sheet.open; search.forceActiveFocus(); }
            Accessible.role: Accessible.Button
            Accessible.name: "Shortcuts"
            Accessible.description: "Question mark or F1"
            Accessible.onPressAction: { sheet.open = !sheet.open; search.forceActiveFocus(); }
        }
    }

    ShortcutSheet {
        id: sheet
        order: content.order
        anchors.fill: parent
        z: 10
    }

    Tips { id: tipLayer }
}
