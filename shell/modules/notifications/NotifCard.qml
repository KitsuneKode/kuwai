// One notification toast on glass.
//
//   ┌────────────────────────────────────────────┐
//   │ [icon]  [CRITICAL] HyDE Power   ×2     now │  header
//   │    (!)  Battery low                        │  title
//   │         12% remaining, plug in soon        │  body (≤3 lines)
//   │         ✓ Thread completed                 │  status (adapter)
//   │         ( Reply ) ( Mark read )            │  extra actions
//   └────────────────────────────────────────────┘
//
// Motion: one lead per event, everything else together with it on the same
// spring (docs/design/NOTIFICATIONS.md). Popups lays the stack out; the card
// goes there from wherever it is.
//   enter     the new one drops in from its own height above; the rest sink
//             behind it at the same time
//   take over a newer one from the same app takes the card where it is
//   leave     the front one goes back up, any other fades where it stands,
//             and the gap closes while it goes
//   swipe     1:1 with the pointer; let go and it flies on at that speed,
//             catchable until it is gone
//
// Severity sets the material, not just a colour on one word:
//   critical  red wash and edge, "CRITICAL" chip, icon badge, one glow ring
//             on arrival plus the warning sound; stays until dismissed,
//             rides at the front, ignores do-not-disturb
//   warning   orange wash and edge, "WARNING" chip, icon badge, 9s
//   normal    plain glass, 5.5s
//   low       lighter glass, one line of body, 3.5s
//
// Click the card to engage (Open / actions); right click or the hover
// close button dismisses. Engaged: explicit Open, then activate.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import "../../services/approvals.mjs" as Ap
import "../../services/notchKeys.mjs" as NK
import "../../services/tileMarks.mjs" as Marks
import "../../services/notifTriage.mjs" as Triage
import qs.services
import "../../services/readline.mjs" as Readline

Item {
    id: card

    required property var modelData
    required property var stack                 // the Popups scope
    required property var lane
    readonly property var item: modelData

    readonly property string severity: item.severity
    readonly property bool critical: severity === "critical"
    readonly property bool warning: severity === "warning"
    readonly property bool low: severity === "low"
    readonly property color accent: critical ? Theme.red : warning ? Theme.orange : "transparent"

    // ── Place in the stack ───────────────────────────────────────────────
    readonly property int index: lane.live.indexOf(item)
    readonly property bool front: index === 0
    readonly property bool removed: item.leaving
    readonly property bool gone: index < 0
    readonly property real naturalHeight: content.implicitHeight + 30
    readonly property real offset: index > 0 ? lane.offsetOf(index) : 0

    property int lastIndex: 0
    property real lastY: 0
    readonly property real liveY: lane.expanded ? offset : front ? 0 : Theme.stackGap * Math.min(index, Theme.stackVisible)
    onIndexChanged: if (index >= 0) lastIndex = index
    onLiveYChanged: if (index >= 0) lastY = liveY

    readonly property bool engaged: stack.engaged === item
    readonly property bool canOpen: item.hasDefault || !!item.file || !!item.focusClass || !!item.jump || /^https?:\/\//.test(item.url || "")
    property bool canReply: Notifs.canReply(item)
    property bool replying: false
    property bool replyingAll: false
    property string everyone: Notifs.replyPeople(item)
    readonly property bool typingHere: card.engaged && card.canReply && card.replying
    onTypingHereChanged: {
        card.stack.typing = Math.max(0, card.stack.typing + (typingHere ? 1 : -1));
        if (typingHere) card.stack.typingOn = card.lane.name;
        else if (card.stack.typing === 0) card.stack.typingOn = "";
    }
    Component.onDestruction: {
        if (card.item && card.item.face === card) card.item.face = null;
        if (typingHere) card.stack.typing = Math.max(0, card.stack.typing - 1);
        if (card.stack.typing === 0) card.stack.typingOn = "";
        if (card.stack.keyCard === card) card.stack.keyCard = null;
    }

    readonly property bool behind: gone ? wasBehind : !front && !lane.expanded
    property bool wasBehind: false
    onBehindChanged: if (!gone) wasBehind = behind
    readonly property bool keyed: stack.pinnedOpen && stack.typing === 0 && lane.keys && index === stack.focusedIdx
    readonly property bool showButtons: card.engaged || card.keyed || card.lane.open || Triage.offersNow(card.item)
    property int keyButton: -1
    onKeyedChanged: {
        keyButton = -1;
        if (keyed) stack.keyCard = card;
        else if (stack.keyCard === card) stack.keyCard = null;
    }
    readonly property var buttons: {
        const out = [];
        if (canOpen) out.push({ kind: "open", id: "" });
        if (canReply && !replying) out.push({ kind: "reply", id: "" });
        if (everyone && !replying) out.push({ kind: "reply-all", id: "" });
        for (const a of item.actions || []) out.push({ kind: "action", id: a.id });
        return out;
    }
    function buttonAt(kind, id) { return buttons.findIndex(b => b.kind === kind && b.id === id); }
    function stepButton(delta) {
        if (!buttons.length) return;
        keyButton = keyButton < 0 ? (delta < 0 ? buttons.length - 1 : 0) : NK.walk(keyButton, buttons.length, delta);
    }
    function pressButton() {
        const b = keyButton >= 0 && keyButton < buttons.length ? buttons[keyButton] : null;
        if (!b) return false;
        if (b.kind === "reply" || b.kind === "reply-all") { beginReply(b.kind === "reply-all"); return true; }
        stack.engaged = null;
        Notifs.toastsPinned = false;
        if (b.kind === "open") Notifs.activate(item);
        else Notifs.invokeAction(item, b.id);
        return true;
    }
    function beginReply(all) {
        if (!canReply) return;
        replyingAll = !!all && everyone !== "";
        stack.engaged = item;
        stack.interacting = true;
        replying = true;
    }

    width: Theme.toastWidth
    z: gone ? lane.live.length + 1 - lastIndex : lane.live.length - index
    transformOrigin: Item.Center

    Spring { id: place; tier: card.gone ? Theme.springModerate : Theme.springSlow; epsilon: 0.25; target: card.gone ? (card.removed && card.lastIndex === 0 ? -card.height : card.lastY) : card.liveY }
    Spring { id: tall; tier: place.tier; epsilon: 0.25; target: card.behind ? card.lane.frontHeight : card.naturalHeight }
    Spring { id: depth; tier: place.tier; target: card.behind ? Math.min(card.lastIndex, Theme.stackVisible) : 0 }
    y: place.value
    height: tall.value
    scale: 1 - Theme.stackScaleStep * depth.value

    property bool landed: false
    readonly property bool present: landed && !removed && lastIndex < Theme.stackVisible
    property real fade: present ? 1 : 0
    Behavior on fade { enabled: !card.takenOver; NumberAnimation { duration: card.removed ? Theme.exitMs : Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    opacity: fade * swipeFade

    property bool takenOver: false
    property real born: 0
    function snapshot() { return { y: place.value, vy: place.velocity, h: tall.value, vh: tall.velocity, fade: fade, born: born }; }

    onNaturalHeightChanged: item.cardHeight = naturalHeight
    Component.onCompleted: {
        item.cardHeight = naturalHeight;
        item.face = card;
        born = Date.now();
        if (index >= 0) { lastIndex = index; lastY = liveY; }
        wasBehind = behind;
        depth.settle();
        const from = item.from;
        item.from = null;
        if (from && !Theme.reduceMotion) {
            place.value = from.y; place.velocity = from.vy;
            tall.value = from.h; tall.velocity = from.vh;
            takenOver = true;
            fade = from.fade;
            takenOver = false;
            if (Date.now() - from.born > Theme.toastGuardMs) said.restart();
        } else {
            tall.settle();
            place.settle();
            if (front && !Theme.reduceMotion) place.value = -naturalHeight;
        }
        fade = Qt.binding(() => card.present ? 1 : 0);
        landed = true;
        if (critical && !Theme.reduceMotion) arrival.start();
        if (removed) unmount.start();
    }

    onRemovedChanged: if (removed) unmount.restart(); else unmount.stop()
    Timer { id: unmount; interval: Theme.exitMs; onTriggered: Notifs.left(card.item) }

    Connections {
        target: card.item
        function onBumpsChanged() { if (!Theme.reduceMotion) bump.restart(); }
    }
    SequentialAnimation {
        id: bump
        NumberAnimation { target: pulse; properties: "xScale,yScale"; to: 1.02; duration: Theme.kickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: pulse; properties: "xScale,yScale"; to: 1.0; duration: Theme.bumpBackMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }

    // ── Swipe ────────────────────────────────────────────────────────────
    // While the pointer is down the card is the pointer (each move snaps the
    // springs: no easing, no lag). Let go and a spring finishes it, seeded
    // with the pointer's speed (Fling), home or out; grabbing it again
    // mid-flight catches it where it is. The fade is the way out itself, so
    // a caught exit is never left half-faded.
    Spring { id: sx; tier: Theme.springModerate; epsilon: 0.5; onSettledChanged: card.swipeLanded() }
    Spring { id: sy; tier: Theme.springModerate; epsilon: 0.5; onSettledChanged: card.swipeLanded() }
    Fling { id: fling }
    readonly property real swipeX: sx.value
    readonly property real swipeY: sy.value
    property bool swiping: false
    property bool swipingOut: false
    property string swipeAxis: ""
    property real grabX: 0
    property real grabY: 0
    property real outFrom: 0
    property real outTo: 0
    readonly property real swipeFade: !swipingOut ? 1
        : Math.max(0, Math.min(1, 1 - Math.abs((swipeAxis === "x" ? swipeX : swipeY) - outFrom) / Math.max(1, Math.abs(outTo - outFrom))))
    function swipeLanded() {
        if (swipingOut && sx.settled && sy.settled) Notifs.drop(card.item);
    }
    function setFlung(on) {
        if (on) card.item.reach = card.lastY + card.height;
        card.item.flung = on;
    }

    transform: [
        Translate { x: card.swipeX; y: card.swipeY },
        Scale { id: pulse; origin.x: card.width / 2; origin.y: card.height / 2 }
    ]

    DragHandler {
        id: drag
        target: null
        dragThreshold: Theme.s1
        onActiveChanged: {
            if (active) {
                // Caught mid-flight (going home, or on its way out): it stays
                // where it is and follows the pointer from there.
                card.swipingOut = false;
                card.setFlung(false);
                card.grabX = sx.value; card.grabY = sy.value;
                sx.snap(sx.value); sy.snap(sy.value);
                fling.reset();
                card.swiping = true;
                card.swipeAxis = card.grabX !== 0 ? "x" : card.grabY !== 0 ? "y" : "";
                card.stack.interacting = true;
                return;
            }
            card.stack.interacting = false;
            card.swiping = false;
            const x = card.swipeAxis === "x";
            const s = x ? sx : sy;
            const away = x ? 1 : -1;                         // right, up: away from the corner
            const amount = s.value * away;                   // how far out
            const flick = (x ? fling.vx() : fling.vy()) * away;   // px/ms, + is outward
            // Out past the distance, or flicked outward; a flick back home
            // keeps it even past the distance (it changed its mind).
            if (card.swipeAxis && amount > 0 && flick > -Theme.swipeFlick && (amount >= Theme.swipeThreshold || flick > Theme.swipeFlick)) {
                card.swipingOut = true;
                card.setFlung(true);
                card.outFrom = s.value;
                card.outTo = s.value + away * (x ? card.width : card.height);
                s.velocity = Math.max(0, flick) * away * 1000;
                s.target = card.outTo;
            } else {
                s.velocity = amount > 0 ? flick * away * 1000 : 0;   // the damped side gets no throw
                s.target = 0;
            }
            card.swipeLanded();                              // reduced motion: already there
        }
        onTranslationChanged: {
            const dx = translation.x, dy = translation.y;
            fling.add(dx, dy);
            if (!card.swipeAxis && (Math.abs(dx) > 1 || Math.abs(dy) > 1))
                card.swipeAxis = Math.abs(dx) > Math.abs(dy) ? "x" : "y";
            if (card.swipeAxis === "x") { const v = card.grabX + dx; sx.snap(v > 0 ? v : Theme.swipeDamp(v)); }
            else if (card.swipeAxis === "y") { const v = card.grabY + dy; sy.snap(v < 0 ? v : Theme.swipeDamp(v)); }
        }
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }

    TapHandler {
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onTapped: (point, button) => {
            if (button === Qt.RightButton) { card.stack.engaged = null; Notifs.putAway(card.item); }
            else if (Settings.notifToastInstantOpen) Notifs.activate(card.item);
            else if (card.stack.engaged !== card.item) {
                card.stack.engaged = card.item;
                card.stack.interacting = true;
                if (Settings.notifEngageReply && card.canReply)
                    Qt.callLater(() => { card.replying = true; });
            }
        }
    }
    // Screen readers: the toast is one item; press does what a click does
    // (open, or show its actions); its Dismiss button is the right-click.
    Accessible.role: Accessible.Button
    Accessible.name: card.item ? (card.item.app || "Notification") + ": " + Notifs.titleForDisplay(card.item) : ""
    Accessible.description: card.item ? Notifs.readable(Notifs.bodyForDisplay(card.item, card.engaged)) : ""
    Accessible.onPressAction: {
        if (Settings.notifToastInstantOpen) Notifs.activate(card.item);
        else if (card.stack.engaged !== card.item) { card.stack.engaged = card.item; card.stack.interacting = true; }
    }

    // ── Material ─────────────────────────────────────────────────────────
    RectangularShadow {
        anchors.fill: glass
        radius: glass.radius
        offset.y: 6
        blur: 22
        spread: -2
        color: Theme.shadow(0.26)
    }

    GlassCard {
        id: glass
        anchors.fill: parent
        radius: Theme.r4
        tint: card.low ? Theme.glassTint : Theme.glassIsland
    }

    // Severity wash: colour soaks into the glass from the top-left, where
    // the icon and chip are, and fades out across the card.
    Rectangle {
        anchors.fill: parent
        radius: glass.radius
        visible: card.critical || card.warning
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.tint(card.accent, card.critical ? 0.26 : 0.15) }
            GradientStop { position: 0.55; color: Theme.tint(card.accent, card.critical ? 0.10 : 0.05) }
            GradientStop { position: 1.0; color: Theme.tint(card.accent, card.critical ? 0.05 : 0.02) }
        }
        border.width: 1
        border.color: Qt.alpha(card.accent, card.critical ? 0.55 : 0.32)
    }

    Rectangle {
        anchors.fill: parent
        radius: glass.radius
        visible: card.engaged && !card.critical && !card.warning && !card.keyed
        color: "transparent"
        border.width: 1
        border.color: Theme.edge(3)
    }
    FocusRing { cursor: card.keyed; cornerRadius: glass.radius }

    // Critical arrival: one ring of light leaves the card. Once, not a loop.
    Rectangle {
        id: ring
        anchors.fill: parent
        radius: glass.radius
        color: "transparent"
        border.width: 2
        border.color: Theme.red
        opacity: 0
        transform: Scale { id: ringScale; origin.x: ring.width / 2; origin.y: ring.height / 2 }
    }
    ParallelAnimation {
        id: arrival
        NumberAnimation { target: ring; property: "opacity"; from: 0.9; to: 0; duration: Theme.flashFadeMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: ringScale; properties: "xScale,yScale"; from: 1; to: 1.07; duration: Theme.flashFadeMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }

    // ── Content ──────────────────────────────────────────────────────────
    Item {
        id: words
        anchors.fill: parent
        clip: !tall.settled
        opacity: card.behind ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.quickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

        Row {
            id: content
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 15; leftMargin: 15; rightMargin: 17 }
            spacing: 13

            // App icon, or a glyph platter when the app gave us nothing to draw;
            // warning/critical put a badge on it so severity reads at a glance.
            Item {
                width: 42; height: 42

                ClippingRectangle {
                    anchors.fill: parent
                    radius: 11
                    color: "transparent"
                    visible: senderArt.status === Image.Ready
                    Image {
                        id: senderArt
                        anchors.fill: parent
                        source: Theme.mark(NotifAdapters.resolveIcon(card.item))
                        sourceSize: Qt.size(84, 84)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        smooth: true
                        mipmap: true
                    }
                }
                MarkTile {
                    readonly property var sender: Marks.senderMark(card.item && card.item.app)
                    anchors.fill: parent
                    visible: senderArt.status !== Image.Ready && !card.critical && !card.warning
                    size: Math.round(width)
                    icon: sender.icon; letter: sender.letter; tone: sender.tone
                }
                Rectangle {
                    anchors.fill: parent
                    visible: senderArt.status !== Image.Ready && (card.critical || card.warning)
                    radius: 21
                    color: card.critical || card.warning ? Theme.tint(card.accent, 0.22) : Theme.platter
                    Icon {
                        anchors.centerIn: parent
                        color: card.critical || card.warning ? card.accent : Theme.textPrimary
                        name: card.critical ? "warning" : card.warning ? "warning-octagon" : "bell"   // alert / alert-outline / bell
                        size: 20
                    }
                }
                Rectangle {
                    visible: (card.critical || card.warning) && senderArt.status === Image.Ready
                    width: Math.max(18, Theme.sp(Theme.tFootnote) + Theme.s2)
                    height: width
                    radius: width / 2
                    x: parent.width - width + Theme.s1
                    y: parent.height - height + Theme.s1
                    color: card.critical ? Theme.redFill : card.accent
                    border.width: 2
                    border.color: Theme.sheet(Qt.rgba(0.08, 0.08, 0.10, 1), 0.97)
                    Label {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 0.5
                        text: "!"
                        size: Theme.tFootnote
                        weight: Theme.wBold
                        color: card.critical ? Theme.white : Theme.inked(Qt.rgba(0.12, 0.08, 0, 1), Theme.white)
                    }
                }
            }

            Column {
                id: copy
                width: content.width - 42 - content.spacing
                NumberAnimation { id: said; target: copy; property: "opacity"; from: 0; to: 1; duration: Theme.quickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                spacing: 3

                // Header: [severity chip] app ×count ··· age
                Item {
                    width: parent.width
                    height: Math.max(Theme.sp(17), age.implicitHeight)

                    Row {
                        anchors.left: parent.left
                        anchors.right: age.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Rectangle {
                            visible: card.critical || card.warning
                            anchors.verticalCenter: parent.verticalCenter
                            height: Theme.sp(16)
                            width: chipLabel.implicitWidth + 12
                            radius: Theme.r1
                            color: Qt.tint(Theme.badgeGround, Theme.tint(card.accent, card.critical ? 0.32 : 0.24))
                            Label {
                                id: chipLabel
                                anchors.centerIn: parent
                                text: card.critical ? "Critical" : "Warning"
                                size: Theme.tFootnote
                                weight: Theme.wSemibold
                                color: card.critical ? Theme.textPrimary : Theme.orange
                            }
                        }
                        NotifSender {
                            anchors.verticalCenter: parent.verticalCenter
                            available: parent.width - x
                            sender: card.item.app
                            size: Theme.tFootnote
                            weight: Theme.wMedium
                            elide: Text.ElideRight
                            color: Theme.textTertiary
                        }
                        Rectangle {
                            visible: card.item.count > 1 || card.item.burst > 0
                            anchors.verticalCenter: parent.verticalCenter
                            height: Theme.sp(16)
                            width: countLabel.implicitWidth + 10
                            radius: Theme.r1
                            color: Theme.pill
                            Label {
                                id: countLabel
                                rounded: true
                                anchors.centerIn: parent
                                // Replaced in place: ×3; a burst it stands for: +13.
                                text: card.item.burst > 0 ? "+" + card.item.burst : card.item.count
                                size: Theme.tCaption
                                weight: Theme.wSemibold
                                tabular: true
                                color: Theme.textSecondary
                            }
                        }
                    }
                    Label {
                        id: age
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: card.ageText
                        size: Theme.tFootnote
                        tabular: true
                        color: Theme.textTertiary
                    }
                }

                Label {
                    width: parent.width
                    topPadding: 1
                    text: Notifs.titleForDisplay(card.item)
                    visible: text !== ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    size: Theme.tHeadline
                    weight: Theme.wSemibold
                    lineHeight: 1.1
                    color: Theme.textPrimary
                }

                Label {
                    width: parent.width
                    // Opened (engaged) shows a chat's body, never while sharing (bodyHidden).
                    text: Notifs.bodyHidden(card.item, card.engaged) ? Notifs.bodyForDisplay(card.item, card.engaged) : Notifs.styledSafe(card.item.body)
                    visible: (card.engaged || !Notifs.otpOf(card.item) || Notifs.bodyRedacted(card.item)) && (text !== "" || Notifs.bodyRedacted(card.item))
                    textFormat: Text.StyledText
                    wrapMode: Text.Wrap
                    maximumLineCount: card.low ? 1 : 3
                    elide: Text.ElideRight
                    size: Theme.tBody
                    lineHeight: 1.18
                    color: Theme.textSecondary
                    font.italic: Notifs.bodyRedacted(card.item) && !card.engaged
                }
                LevelBar {
                    visible: card.item.part >= 0
                    width: parent.width
                    height: Theme.s1
                    value: card.item.part
                    fillColor: Theme.accent
                    Accessible.name: card.item.title
                }
                // A one-time code: the hero, with Copy.
                OtpChip {
                    readonly property string otp: Notifs.otpOf(card.item)
                    code: otp
                    spacedCode: Notifs.spacedCode(otp)
                    stale: !!card.item && Date.now() - card.item.time > 10 * 60000
                    hidden: Notifs.bodyHidden(card.item, card.engaged)
                    width: parent.width
                    onCopyRequested: Notifs.copyCode(card.item)
                }

                Row {
                    visible: card.item.status !== "" && String(card.item.status).toLowerCase() !== Notifs.titleForDisplay(card.item).toLowerCase()
                    spacing: 6
                    topPadding: 3
                    Icon {
                        visible: card.item.statusGlyph !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        nerd: card.item.statusGlyph
                        size: Theme.sp(14)
                        color: card.item.statusTone === "positive" ? Theme.positive
                             : card.item.statusTone === "caution" ? Theme.caution
                             : card.item.statusTone === "critical" ? Theme.critical
                             : Theme.textSecondary
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: card.item.status
                        size: Theme.tFootnote
                        weight: Theme.wMedium
                        color: Theme.textSecondary
                    }
                }

                Flow {
                    width: parent.width
                    visible: card.showButtons && (card.canOpen || card.canReply || card.item.actions.length > 0)
                    spacing: 6
                    topPadding: 8
                    ActionPill {
                        visible: card.canOpen
                        text: "Open"
                        light: true
                        onClicked: { card.stack.engaged = null; Notifs.activate(card.item) }
                        FocusRing { cursor: card.keyed && card.keyButton === card.buttonAt("open", "") }
                    }
                    ActionPill {
                        visible: card.canReply && !card.replying
                        text: card.keyed ? "R  Reply" : "Reply"
                        onClicked: card.beginReply(false)
                        FocusRing { cursor: card.keyed && card.keyButton === card.buttonAt("reply", "") }
                    }
                    ActionPill {
                        visible: card.everyone !== "" && !card.replying
                        text: "Reply to all"
                        Accessible.description: card.everyone
                        onClicked: card.beginReply(true)
                        FocusRing { cursor: card.keyed && card.keyButton === card.buttonAt("reply-all", "") }
                    }
                    Repeater {
                        model: card.item.actions
                        delegate: ActionPill {
                            required property var modelData
                            required property int index
                            maxWidth: parent.width
                            text: card.keyed && index < 3 ? (index + 1) + "  " + modelData.text : modelData.text
                            tone: Ap.actionTone(modelData.text, index, card.critical)
                            onClicked: Notifs.invokeAction(card.item, modelData.id)
                            FocusRing { cursor: card.keyed && card.keyButton === card.buttonAt("action", modelData.id) }
                        }
                    }
                }
                KeyHints {
                    visible: card.keyed
                    topPadding: Theme.s1
                    hints: NK.keyHints({ primary: Notifs.primaryLabel(card.item), actions: (card.item.actions || []).length, canReply: card.canReply, otp: !Notifs.sharing && Notifs.otpOf(card.item) !== "" })
                }

                Rectangle {
                    visible: card.engaged && card.canReply && card.replying
                    width: parent.width
                    height: Theme.sp(34)
                    radius: Theme.r2
                    color: Theme.wash(2)
                    border.width: 1
                    border.color: toastReply.activeFocus ? Theme.edge(3) : Theme.edge(1)
                    TextInput {
                        id: toastReply
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.textPrimary
                        font.family: Theme.fontText
                        font.pixelSize: Theme.sp(Theme.tSub)
                        clip: true
                        activeFocusOnTab: true
                        selectByMouse: true
                        Accessible.role: Accessible.EditableText
                        Accessible.name: card.replyingAll ? "Reply to " + card.everyone : "Reply to " + (card.item.app || "the app")
                        Component.onCompleted: if (card.replying) forceActiveFocus()
                        onVisibleChanged: if (visible) Qt.callLater(() => forceActiveFocus())
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                event.accepted = true;
                                if (text.trim() && !toastNote.ready(text)) return;
                                Notifs.reply(card.item, text, card.replyingAll);
                                text = "";
                                card.replying = false;
                                card.stack.engaged = null;
                            } else if (event.key === Qt.Key_Escape) {
                                text = "";
                                card.replying = false;
                                event.accepted = true;
                            } else {
                                Readline.handleKey(toastReply, event);
                            }
                        }
                        Label {
                            visible: toastReply.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: card.replyingAll ? "Reply to all…" : (card.item.notification && card.item.notification.inlineReplyPlaceholder) || "Reply…"
                            size: Theme.tBody
                            color: Theme.textTertiary
                        }
                    }
                }
                Item { visible: toastNote.visible; width: 1; height: Theme.s1 }
                ReplyNote {
                    id: toastNote
                    visible: card.typingHere && (missing || (all && people !== ""))
                    width: parent.width
                    item: card.item
                    people: card.everyone
                    all: card.replyingAll
                    draft: toastReply.text
                }
            }
        }
    }

    // Close button: macOS-style, on the top-left corner, while hovered.
    Rectangle {
        width: 22; height: 22; radius: 11
        x: -6; y: -6
        opacity: hover.hovered && !card.behind ? 1 : 0
        visible: opacity > 0
        scale: closeArea.pressed ? Theme.pressScaleSmall : 1
        Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: closeArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        color: closeArea.containsMouse ? Theme.sheet(Qt.rgba(0.30, 0.30, 0.33, 0.97), 0.86) : Theme.sheet(Qt.rgba(0.18, 0.18, 0.20, 0.95), 0.94)
        border.width: 1
        border.color: Theme.edge(2)
        Icon {
            anchors.centerIn: parent
            name: "x"
            size: Theme.sp(12)
            color: Theme.textPrimary
        }
        MouseArea {
            id: closeArea
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { card.stack.engaged = null; Notifs.putAway(card.item) }
        }
        Accessible.role: Accessible.Button
        Accessible.name: "Dismiss"
        Accessible.onPressAction: { card.stack.engaged = null; Notifs.putAway(card.item) }
    }

    // "now", "3m", "2h": refreshed while on screen.
    property string ageText: "now"
    Timer {
        running: card.visible
        repeat: true
        triggeredOnStart: true
        interval: 20000
        onTriggered: {
            const m = Math.floor((Date.now() - card.item.time) / 60000);
            card.ageText = m < 1 ? "now" : m < 60 ? m + "m" : Math.floor(m / 60) + "h";
        }
    }
}
