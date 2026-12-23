import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/clipstate.mjs" as ClipState

Item {
    id: bodyRoot
    required property var panel

    Item {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: panel.headH
        DragHandler {
            target: null
            xAxis.enabled: false
            dragThreshold: 4
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
            readonly property Fling fling: Fling {}
            property bool canceled: false
            onCanceled: canceled = true
            onActiveChanged: {
                if (active) {
                    canceled = false;
                    fling.reset();
                    fling.add(0, 0);
                    const dy0 = centroid.scenePosition.y - centroid.scenePressPosition.y;
                    if (dy0 !== 0) { fling.add(0, dy0); panel.dragPulled(-dy0); }
                    return;
                }
                if (canceled) { panel.dragCanceled(); return; }
                panel.dragReleased(fling.vy());
            }
            onCentroidChanged: {
                if (!active) return;
                const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
                fling.add(0, dy);
                panel.dragPulled(-dy);
            }
        }
        Icon {
            id: glyph
            x: 20
            anchors.verticalCenter: parent.verticalCenter
            name: "magnifying-glass"
            size: Theme.sp(Theme.glyphM)
            color: Theme.textTertiary
        }
        Rectangle {
            id: scope
            visible: panel.filter !== "all"
            anchors { left: glyph.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
            width: visible ? scopeRow.implicitWidth + 16 : 0
            height: Theme.sp(26); radius: Theme.r1
            color: Theme.tint(Theme.accent, 0.20)
            border.width: 1
            border.color: Qt.alpha(Theme.accent, 0.45)
            Row {
                id: scopeRow
                anchors.centerIn: parent
                spacing: 6
                Label { anchors.verticalCenter: parent.verticalCenter; text: panel.filterLabel(panel.filter); size: Theme.tSub; weight: Theme.wSemibold }
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "x"; style: "bold"; size: Theme.sp(Theme.tCaption); color: Theme.textSecondary }
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: panel.tip(scope, containsMouse, "Show everything", ["⌫"])
                onClicked: { panel.tip(scope, false); panel.filter = "all"; panel.focusSearch(); }
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Clear the filter " + panel.filterLabel(panel.filter) + ", show everything"
            Accessible.onPressAction: { panel.filter = "all"; panel.focusSearch(); }
        }
        Rectangle {
            id: whenTag
            visible: panel.whenLabel !== "" && !panel.typedDate
            anchors { left: scope.visible ? scope.right : glyph.right; leftMargin: scope.visible ? 6 : 10; verticalCenter: parent.verticalCenter }
            width: visible ? whenRow.implicitWidth + 16 : 0
            height: Theme.sp(26); radius: Theme.r1
            color: Theme.tint(Theme.orange, 0.20)
            border.width: 1
            border.color: Qt.alpha(Theme.orange, 0.42)
            Row {
                id: whenRow
                anchors.centerIn: parent
                spacing: 6
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "calendar"; size: Theme.sp(Theme.tCaption); color: Theme.orange }
                Label { anchors.verticalCenter: parent.verticalCenter; text: panel.whenLabel; size: Theme.tSub; weight: Theme.wSemibold }
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "x"; style: "bold"; size: Theme.sp(Theme.tCaption); color: Theme.textSecondary }
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: panel.tip(whenTag, containsMouse, "Any time")
                onClicked: { panel.tip(whenTag, false); panel.setDate(0, 0, ""); panel.focusSearch(); }
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Clear the date " + panel.whenLabel + ", any time"
            Accessible.onPressAction: { panel.setDate(0, 0, ""); panel.focusSearch(); }
        }
        TextInput {
            id: search
            Component.onCompleted: {
                panel.searchField = search;
                if (panel.query) { search.text = panel.query; search.cursorPosition = search.length; }
                if (panel.open) search.forceActiveFocus();
            }
            Component.onDestruction: if (panel.searchField === search) panel.searchField = null
            anchors { left: whenTag.visible ? whenTag.right : scope.visible ? scope.right : glyph.right; leftMargin: 12; right: dateBtn.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            color: Theme.textPrimary
            selectionColor: Qt.alpha(Theme.accent, 0.45)
            font.family: Theme.fontText
            font.pixelSize: Theme.sp(Theme.tTitle3)
            font.variableAxes: ({ "opsz": Theme.opszFor(Theme.tTitle3), "wght": Theme.wRegular })
            font.letterSpacing: Theme.tracking(Theme.tTitle3, false)
            renderType: Text.NativeRendering
            cursorDelegate: SpringCaret {}
            clip: true
            selectByMouse: true
            onTextChanged: panel.query = text
            Label {
                visible: search.text === ""
                anchors.verticalCenter: parent.verticalCenter
                text: panel.filter === "all" ? "Search" : "Search " + panel.filterLabel(panel.filter).toLowerCase()
                size: Theme.tTitle3
                color: Theme.textTertiary
            }
            Keys.forwardTo: [panel.searchKeys]
            Accessible.role: Accessible.EditableText
            Accessible.name: "Search the clipboard"
            Accessible.description: !panel.entry ? "" : panel.entry.secret ? "Hidden secret"
                : panel.entry.kind === "image" ? "Image" : String(panel.entry.preview || "").replace(/\s+/g, " ").slice(0, 120)
        }
        Rectangle {
            id: dateBtn
            Component.onCompleted: panel.dateButton = dateBtn
            anchors { right: typeBtn.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
            height: Theme.sp(30); radius: Theme.r2
            width: dateRow.implicitWidth + 20
            readonly property bool lit: panel.mode === "date" || panel.whenLabel !== ""
            color: lit ? Theme.tint(Theme.accent, 0.14) : dateArea.containsMouse ? Theme.pillHover : Theme.wash(2)
            border.width: 1
            border.color: lit ? Qt.alpha(Theme.accent, 0.45) : Theme.edge(1)
            scale: dateArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
            Behavior on scale { NumberAnimation { duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Row {
                id: dateRow
                anchors.centerIn: parent
                spacing: 6
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "calendar"; size: Theme.sp(Theme.tSub); color: dateBtn.lit ? Theme.accent : Theme.textSecondary }
                Label { anchors.verticalCenter: parent.verticalCenter; text: panel.whenLabel || "Any time"; size: Theme.tSub; weight: Theme.wMedium }
            }
            MouseArea {
                id: dateArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: panel.tip(dateBtn, containsMouse && panel.mode !== "date", "When it was copied", ["Ctrl", "D"])
                onClicked: { panel.tip(dateBtn, false); panel.toggleMode("date"); panel.focusSearch(); }
            }
            Accessible.role: Accessible.ButtonDropDown
            Accessible.name: "When it was copied, " + (panel.whenLabel || "any time")
            Accessible.description: "Control D"
            Accessible.expandable: true
            Accessible.expanded: panel.mode === "date"
            Accessible.onPressAction: { panel.toggleMode("date"); panel.focusSearch(); }
        }
        Rectangle {
            id: closeBtn
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            width: Theme.sp(30); height: width; radius: Theme.r2
            color: closeArea.containsMouse ? Theme.pillHover : "transparent"
            border.width: closeArea.containsMouse ? 1 : 0
            border.color: Theme.edge(1)
            scale: closeArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
            Behavior on scale { NumberAnimation { duration: closeArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Icon { anchors.centerIn: parent; name: "x"; style: "bold"; size: Theme.sp(Theme.glyphS); color: closeArea.containsMouse ? Theme.textPrimary : Theme.textSecondary }
            MouseArea {
                id: closeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: panel.tip(closeBtn, containsMouse, "Close", ["Esc"])
                onClicked: { panel.tip(closeBtn, false); Clipboard.open = false; }
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Close"
            Accessible.description: "Escape"
            Accessible.onPressAction: Clipboard.open = false
        }
        Rectangle {
            id: typeBtn
            Component.onCompleted: panel.typeButton = typeBtn
            Component.onDestruction: if (panel.typeButton === typeBtn) panel.typeButton = null
            anchors { right: closeBtn.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
            height: Theme.sp(30); radius: Theme.r2
            width: typeRow.implicitWidth + 20
            readonly property bool lit: panel.mode === "filter" || panel.filter !== "all"
            color: lit ? Theme.tint(Theme.accent, 0.14) : typeArea.containsMouse ? Theme.pillHover : Theme.wash(2)
            border.width: 1
            border.color: lit ? Qt.alpha(Theme.accent, 0.45) : Theme.edge(1)
            scale: typeArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
            Behavior on scale { NumberAnimation { duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Row {
                id: typeRow
                anchors.centerIn: parent
                spacing: 6
                Label { anchors.verticalCenter: parent.verticalCenter; text: panel.filterLabel(panel.filter); size: Theme.tSub; weight: Theme.wMedium }
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "caret-down"; size: Theme.sp(Theme.glyphS); color: typeBtn.lit ? Theme.accent : Theme.textSecondary }
            }
            MouseArea {
                id: typeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: panel.tip(typeBtn, containsMouse && panel.mode !== "filter", "Filter by type", ["Ctrl", "Tab"])
                onClicked: { panel.tip(typeBtn, false); panel.toggleMode("filter"); panel.focusSearch(); }
            }
            Accessible.role: Accessible.ButtonDropDown
            Accessible.name: "Filter by type, " + panel.filterLabel(panel.filter)
            Accessible.description: "Ctrl+Tab cycles the types"
            Accessible.expandable: true
            Accessible.expanded: panel.mode === "filter"
            Accessible.onPressAction: { panel.toggleMode("filter"); panel.focusSearch(); }
        }
    }

    ListView {
        id: shelf
        Component.onCompleted: { panel.listView = shelf; panel.toStart = true; Qt.callLater(panel.settleRows); }
        Component.onDestruction: if (panel.listView === shelf) panel.listView = null
        onCountChanged: Qt.callLater(panel.settleRows)
        onWidthChanged: { panel.toStart = true; Qt.callLater(panel.settleRows); }
        anchors { left: parent.left; right: parent.right; top: head.bottom; leftMargin: 1; rightMargin: 1 }
        leftMargin: Theme.s4 - 1
        rightMargin: Theme.s4 - 1
        height: panel.cardH
        orientation: ListView.Horizontal
        spacing: 8
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 600
        model: ScriptModel { values: panel.rows; objectProp: "key" }
        delegate: ClipCard { panel: bodyRoot.panel }
        function startX() { return originX - leftMargin; }
        function clampX(x) { return Math.max(startX(), Math.min(Math.max(startX(), originX + contentWidth + rightMargin - width), x)); }
        readonly property real keepIn: Math.max(leftMargin, shelfFade.reach)
        readonly property bool pointerOwns: wheelGlide.running || scrollSettle.running || moving
        function letGo() { wheelGlide.stop(); cancelFlick(); scrollSettle.stop(); }
        function showStart() {
            letGo();
            forceLayout();
            if (count > 0 && !itemAtIndex(0)) positionViewAtBeginning();
            contentX = startX();
        }
        function show(i) {
            if (pointerOwns) { forceLayout(); contentX = clampX(contentX); return; }
            forceLayout();
            if (i < 0 || i >= count) { contentX = clampX(contentX); return; }
            const lead = panel.rows.slice(0, i).every(r => r.header);
            if (!itemAtIndex(i)) { if (lead) positionViewAtBeginning(); else positionViewAtIndex(i, ListView.Contain); }
            const it = itemAtIndex(i);
            if (!it || width < it.width + 2 * keepIn) return;
            contentX = ClipState.shelfX({ x: it.x, w: it.width, lead: lead },
                                        { at: contentX, width: width, keep: keepIn, start: startX(), end: originX + contentWidth + rightMargin - width });
        }
        property real wheelTo: 0
        property int lastDir: 0
        property real dragFrom: 0
        onMovementStarted: { wheelGlide.stop(); dragFrom = contentX; }
        onMovementEnded: { lastDir = contentX >= dragFrom ? 1 : -1; scrollSettle.restart(); }
        NumberAnimation { id: wheelGlide; target: shelf; property: "contentX"; duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        function scrollBy(d) {
            wheelGlide.stop();
            shelf.lastDir = d > 0 ? 1 : -1;
            shelf.contentX = shelf.clampX(shelf.contentX + d);
            scrollSettle.restart();
        }
        function notches(n) {
            const step = (panel.cardW + shelf.spacing) * n;
            shelf.lastDir = step > 0 ? 1 : -1;
            const from = wheelGlide.running ? shelf.wheelTo : shelf.contentX;
            shelf.wheelTo = shelf.clampX(from + step);
            wheelGlide.stop();
            wheelGlide.to = shelf.wheelTo;
            if (Theme.reduceMotion) shelf.contentX = shelf.wheelTo; else wheelGlide.start();
            scrollSettle.restart();
        }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const px = event.pixelDelta, ad = event.angleDelta;
                if (px.x !== 0 || px.y !== 0) shelf.scrollBy(Math.abs(px.x) > Math.abs(px.y) ? -px.x : -px.y);
                else {
                    const d = Math.abs(ad.x) > Math.abs(ad.y) ? ad.x : ad.y;
                    shelf.notches((d > 0 ? -1 : 1) * Math.max(1, Math.round(Math.abs(d) / 120)));
                }
                panel.touched();
                event.accepted = true;
            }
        }
        Timer {
            id: scrollSettle
            interval: 180
            onTriggered: {
                if (shelf.moving || wheelGlide.running) { restart(); return; }
                const cards = panel.rows.map((r, j) => { const it = shelf.itemAtIndex(j); return it ? { x: it.x, w: it.width, header: !!r.header } : null; });
                const j = ClipState.followScroll(cards, panel.rows.findIndex(r => r.key === panel.curKey),
                                                 { at: shelf.contentX, width: shelf.width, keep: shelf.keepIn }, shelf.lastDir);
                if (j >= 0) panel.followPointer(panel.rows[j].key);
            }
        }
    }
    ScrollFade { id: shelfFade; flickable: shelf; horizontal: true }

    Row {
        visible: !panel.historyLoaded
        anchors { left: shelf.left; top: shelf.top; leftMargin: 16; topMargin: 4 }
        spacing: 8
        Repeater {
            model: 5
            Column {
                spacing: 10
                Skeleton { width: panel.cardW; height: 182; radius: Theme.r3 }
                Skeleton { width: Theme.sp(130); height: Theme.sp(11) }
                Skeleton { width: Theme.sp(80); height: Theme.sp(9) }
            }
        }
    }
    Column {
        id: emptyNote
        readonly property bool off: !panel.dictation && !panel.query && panel.filter !== "pinned" && !Welcome.collecting("clipboard")
        visible: panel.historyLoaded && panel.entries.length === 0
        anchors.centerIn: shelf
        spacing: 6
        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: panel.query ? "magnifying-glass" : panel.dictation ? "microphone" : "clipboard"
            style: "duotone"
            size: Theme.sp(Theme.glyphXL)
            color: Theme.textTertiary
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: panel.dictation && Clipboard.dictationState === "unavailable" ? "Couldn't read dictations"
                : panel.shots && Clipboard.shotState === "unavailable" ? "Couldn't read screenshots"
                : panel.query ? "No results" : panel.dictation ? "No dictations yet"
                : panel.shots ? "No indexed screenshots yet"
                : panel.filter === "pinned" ? "No pins yet" : emptyNote.off ? "Clipboard history is off" : "Nothing here yet"
            size: Theme.tCallout
            weight: Theme.wSemibold
            color: Theme.textSecondary
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: text !== ""
            text: panel.dictation ? "" : panel.query ? `Nothing matches “${panel.query}”.` : panel.filter === "pinned" ? "Ctrl+P pins the selected card." : emptyNote.off ? "Kept on this computer only" : "Copy something and it lands here."
            size: Theme.tSub
            color: Theme.textTertiary
        }
        Item { width: 1; height: Theme.s2; visible: emptyNote.off || (panel.dictation && Clipboard.dictationState === "unavailable") }
        Ui.Button {
            visible: emptyNote.off
            anchors.horizontalCenter: parent.horizontalCenter
            height: Theme.sp(30); size: Theme.tSub; kind: "primary"; text: "Turn on"
            onClicked: Welcome.setCollecting("clipboard", true)
        }
        Ui.Button {
            visible: panel.dictation && Clipboard.dictationState === "unavailable"
            anchors.horizontalCenter: parent.horizontalCenter
            height: Theme.sp(30); size: Theme.tSub; kind: "secondary"; text: "Read dictations again"
            onClicked: Clipboard.refreshDictation()
        }
    }

    Item {
        id: detail
        anchors { left: parent.left; right: parent.right; top: shelf.bottom; bottom: foot.top; leftMargin: 20; rightMargin: 20 }
        Label {
            id: detailTitle
            anchors { left: parent.left; right: detailMeta.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            textFormat: Text.StyledText
            text: !panel.entry ? ""
                : panel.entry.kind === "image" ? "Image"
                : panel.entry.secret && !panel.revealed ? "Looks like a secret · Ctrl+H to show"
                : Clipboard.marked(panel.entry.preview.replace(/\s+/g, " ").slice(0, 200), panel.current && panel.current.m ? panel.current.m.pos : [], Theme.yellow)
            size: Theme.tCallout
            weight: Theme.wMedium
            font.family: panel.entry && panel.entry.kind === "code" ? Theme.fontMono : Theme.fontText
        }
        Label {
            id: detailMeta
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            text: panel.entry ? panel.kindOf(panel.entry) + "  ·  " + panel.detailOf(panel.entry, "") : ""
            size: Theme.tSub
            color: Theme.textTertiary
        }
    }

    Rectangle {
        Keys.forwardTo: [panel.namingKeys]
        anchors { horizontalCenter: parent.horizontalCenter; bottom: foot.top; bottomMargin: 8 }
        width: Theme.sp(460); height: Theme.sp(40); radius: Theme.r2
        z: 21
        visible: opacity > 0.01
        opacity: panel.naming ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.quickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        color: Theme.sheet(Qt.rgba(0.11, 0.11, 0.13, 0.98))
        border.width: 1
        border.color: Qt.alpha(Theme.accent, 0.6)
        Icon { id: saveGlyph; x: 12; anchors.verticalCenter: parent.verticalCenter; name: "floppy-disk"; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary }
        TextInput {
            id: nameInput
            Component.onCompleted: panel.nameField = nameInput
            anchors { left: saveGlyph.right; leftMargin: 10; right: ext.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
            color: Theme.textPrimary
            selectionColor: Qt.alpha(Theme.accent, 0.45)
            font.family: Theme.fontText
            font.pixelSize: Theme.sp(Theme.tBody)
            renderType: Text.NativeRendering
            cursorDelegate: SpringCaret {}
            clip: true
            selectByMouse: true
            Keys.forwardTo: [panel.nameKeys]
        }
        Label { id: ext; anchors { right: nameActs.left; rightMargin: 10; verticalCenter: parent.verticalCenter } text: "." + (panel.entry && panel.entry.ext ? panel.entry.ext : "png"); size: Theme.tBody; color: Theme.textTertiary }
        Row {
            id: nameActs
            anchors { right: parent.right; rightMargin: Theme.s1; verticalCenter: parent.verticalCenter }
            spacing: Theme.s1
            Ui.Button { height: Theme.sp(30); size: Theme.tSub; kind: "quiet"; text: "Cancel"; onClicked: panel.finishNaming(false) }
            Ui.Button { height: Theme.sp(30); size: Theme.tSub; kind: "primary"; text: "Save"; onClicked: panel.finishNaming(true) }
        }
    }

    Rectangle {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: foot.top; bottomMargin: 8 }
        height: Theme.sp(30); radius: height / 2
        color: Theme.sheet(Qt.rgba(0.18, 0.18, 0.21, 0.98), 0.9)
        border.width: 1
        border.color: panel.confirmWipe ? Qt.alpha(Theme.red, 0.5) : Theme.edge(1)
        opacity: panel.status ? 1 : 0
        visible: opacity > 0.01
        scale: panel.status || Theme.reduceMotion ? 1 : 0.96
        z: 20
        Behavior on opacity { NumberAnimation { duration: panel.status ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Behavior on scale { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        width: statusRow.implicitWidth + 28
        Row {
            id: statusRow
            anchors.centerIn: parent
            spacing: Theme.s2
            Label { id: statusLabel; anchors.verticalCenter: parent.verticalCenter; text: panel.status; size: Theme.tSub; weight: Theme.wMedium; color: panel.confirmWipe ? Theme.red : Theme.textPrimary }
            Ui.Button {
                visible: panel.statusAct === "undo" || (panel.statusAct === "wipe" && panel.confirmWipe)
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.sp(24); size: Theme.tSub
                kind: panel.statusAct === "wipe" ? "danger" : "quiet"
                text: panel.statusAct === "wipe" ? (panel.dictation ? "Clear dictations" : "Clear history") : "Undo"
                onClicked: { if (panel.statusAct === "wipe") panel.run("wipe"); else panel.undoDelete(); panel.focusSearch(); }
            }
        }
    }

    Item {
        id: foot
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: panel.footH
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 16; rightMargin: 16 } height: 1; color: Theme.wash(1) }
        Row {
            x: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 16
            visible: panel.entry !== null
            FootHint {
                act: "paste"
                visible: !panel.dictation || (panel.entry && panel.entry.hasClean)
                spacing: 7
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "clipboard-text"; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary }
                Label { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, Theme.sp(220)); elide: Text.ElideRight; text: panel.shots ? "Annotate" : panel.dictation ? "Paste cleaned" : Clipboard.targetName() ? "Paste to " + Clipboard.targetName() : "Paste"; size: Theme.tBody; weight: Theme.wMedium }
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "↵" }
            }
            Rectangle { visible: !panel.dictation || (panel.entry && panel.entry.hasClean && panel.entry.hasRaw); width: 1; height: Theme.sp(16); anchors.verticalCenter: parent.verticalCenter; color: Theme.wash(2) }
            FootHint {
                act: "copy"
                visible: !panel.dictation || (panel.entry && panel.entry.hasRaw)
                spacing: 6
                Label { anchors.verticalCenter: parent.verticalCenter; text: panel.shots ? "Copy image" : panel.dictation ? "Paste raw" : "Copy"; size: Theme.tSub; color: Theme.textTertiary }
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "Shift" }
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "↵" }
            }
        }
        FootHint {
            act: "keys"
            anchors { right: actionsBtn.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
            spacing: 6
            KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "?" }
        }
        Rectangle {
            id: actionsBtn
            Component.onCompleted: panel.actionsButton = actionsBtn
            Component.onDestruction: if (panel.actionsButton === actionsBtn) panel.actionsButton = null
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            height: Theme.sp(30); radius: Theme.r2
            width: actRow.implicitWidth + 20
            color: actArea.containsMouse || panel.mode === "actions" ? Theme.pillHover : "transparent"
            scale: actArea.pressed ? Theme.pressScale : 1
            Behavior on scale { NumberAnimation { duration: actArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Row {
                id: actRow
                anchors.centerIn: parent
                spacing: 6
                Label { anchors.verticalCenter: parent.verticalCenter; text: panel.dictation && Clipboard.dictationBusy ? "Working…" : "Actions"; size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary }
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "Ctrl" }
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "K" }
            }
            MouseArea {
                id: actArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: panel.tip(actionsBtn, containsMouse && panel.mode !== "actions", "Every action for this card")
                onClicked: { panel.tip(actionsBtn, false); panel.toggleMode("actions"); panel.focusSearch(); }
            }
            Accessible.role: Accessible.ButtonMenu
            Accessible.name: "Actions"
            Accessible.description: "Every action for this card. Control K"
            Accessible.expandable: true
            Accessible.expanded: panel.mode === "actions"
            Accessible.onPressAction: { panel.toggleMode("actions"); panel.focusSearch(); }
        }
    }

    DatePicker {
        id: dates
        Component.onCompleted: panel.datePicker = dates
        open: panel.surf.datePicker
        onDismissed: panel.leave("date")
        anchorItem: dateBtn
        counts: panel.dayCounts
        from: panel.fromMs
        to: panel.toMs
        onPicked: (from, to, label) => { panel.setDate(from, to, label); if (panel.searchField) panel.focusSearch(); }
    }
    KeySheet {
        id: sheet
        Component.onCompleted: panel.keySheet = sheet
        title: "Clipboard shortcuts"
        sections: panel.shelfKeys.sections
    }
    Binding { target: sheet; property: "open"; value: panel.surf.keySheet }
    Connections { target: sheet; function onOpenChanged() { if (!sheet.open) panel.leave("keys"); } }
    Binding { target: actions; property: "open"; value: panel.surf.actionMenu }
    Connections { target: actions; function onOpenChanged() { if (!actions.open) panel.leave("actions"); } }
    Binding { target: types; property: "open"; value: panel.surf.filterMenu }
    Connections { target: types; function onOpenChanged() { if (!types.open) panel.leave("filter"); } }
    ActionMenu {
        id: actions
        Component.onCompleted: panel.actionMenu = actions
        anchorItem: actionsBtn
        title: panel.entry ? panel.kindOf(panel.entry) + " actions" : "Actions"
        items: panel.actionItems
        onPicked: id => panel.run(id)
    }
    ActionMenu {
        id: types
        Component.onCompleted: panel.filterMenu = types
        anchorItem: typeBtn
        below: true
        menuW: 220
        title: "Show"
        items: panel.filters.map(f => ({ id: f.id, label: f.label, glyph: f.glyph, keys: f.id === panel.filter ? ["✓"] : [] }))
        onPicked: id => { panel.filter = id; panel.focusSearch(); }
    }
    Tips {
        id: tipLayer
        Component.onCompleted: panel.tips = tipLayer
    }

    component FootHint: Item {
        id: fh
        property string act
        default property alias content: inner.data
        property alias spacing: inner.spacing
        implicitWidth: inner.implicitWidth
        implicitHeight: inner.implicitHeight
        Rectangle {
            anchors { fill: parent; leftMargin: -Theme.s2; rightMargin: -Theme.s2; topMargin: -Theme.s1; bottomMargin: -Theme.s1 }
            radius: Theme.r1
            color: fhArea.containsMouse ? Theme.pill : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        }
        Row { id: inner; anchors.verticalCenter: parent.verticalCenter }
        MouseArea {
            id: fhArea
            anchors { fill: parent; leftMargin: -Theme.s2; rightMargin: -Theme.s2; topMargin: -Theme.s1; bottomMargin: -Theme.s1 }
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onContainsMouseChanged: if (fh.act === "keys") bodyRoot.panel.tip(fh, containsMouse, "Shortcuts", ["?"])
            onClicked: { if (fh.act === "keys") bodyRoot.panel.toggleMode("keys"); else bodyRoot.panel.run(fh.act); bodyRoot.panel.focusSearch(); }
            Accessible.role: Accessible.Button
            Accessible.name: ({ paste: bodyRoot.panel.dictation ? "Paste cleaned text" : "Paste", quicklook: "Quick Look",
                                copy: bodyRoot.panel.dictation ? "Paste raw text" : "Copy", keys: "Shortcuts" })[fh.act] || fh.act
            Accessible.onPressAction: { if (fh.act === "keys") bodyRoot.panel.toggleMode("keys"); else bodyRoot.panel.run(fh.act); }
        }
    }
}
