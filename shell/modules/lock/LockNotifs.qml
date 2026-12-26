// The notifications that matter, on the lock screen, under what's playing:
// what the island's missed dot counts (Notifs.missed's rule: critical or
// warning, or something you can act on), since you last looked, newest
// first. As on an iPhone, a preview: the app, when, the headline and one
// line of it, and the app's own status where its adapter gives one
// ("✓ Completed", "Usage limit reached"). One card per conversation or
// thread (the adapter's group), with a count and a card peeking out behind
// it; three at most, "N more" opens the list, a card's arrow the message. A code (a verification or sign-in
// message) never shows: "Code hidden · unlock to see". A new one springs in
// at the top and the rest make room. A click asks for the password and
// opens that notification once you're in (`tapped(item)`).
import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import "../../services/notifPrivacy.mjs" as Privacy
import "lockKeys.mjs" as LockKeys
import "lockSamples.mjs" as Samples

Column {
    id: stack
    signal tapped(var item)
    signal ended()
    property string last: ""
    property string mode: "full"
    property bool sample: false
    property bool open: false
    readonly property var items: sample ? Samples.messages(now) : Notifs.items
    readonly property bool folded: mode === "count" && !open && !privateStack
    readonly property int count: folded ? groups.length : list.count
    property string reading: ""
    readonly property bool canOpen: !open && !privateStack && remaining > 0
    readonly property bool canFold: open && !privateStack && (mode === "count" || groups.length > 3)
    readonly property bool restOn: mode !== "off" && (remaining > 0 || canFold) && rest.height <= room
    readonly property bool sweepOn: mode !== "off" && (undoable > 0 || open && clearable.length > 0) && sweep.height <= room
    readonly property int undoable: Notifs.undo && Notifs.undo.surface === "lock" ? Notifs.undo.held.length : 0
    onModeChanged: open = false
    onOpenChanged: if (!open) reading = ""
    property bool fresh: false
    function settleFresh() { fresh = false; }
    function covers(from, p) {
        const hit = i => !!i && i.enabled && i.visible && i.contains(i.mapFromItem(from, p));
        if (fresh || hit(rest) || hit(sweep)) return true;
        const at = list.mapFromItem(from, p);
        const card = list.contains(at) ? list.itemAt(at.x + list.contentX, at.y + list.contentY) : null;
        return !!card && hit(card.arrow);
    }
    function touched() { fresh = true; Qt.callLater(settleFresh); }
    function unfold(i) {
        touched();
        open = true;
        syncModel();
        list.forceLayout();
        focusAt(i);
    }
    function read(k, on) {
        touched();
        if (on) open = true;
        reading = on ? k : "";
    }
    readonly property int stop: { for (let i = 0; i < shownGroups.length; i++) if (shownGroups[i].k === last) return i; return 0; }
    function focusAt(i) {
        if (folded) { if (groups.length) unfold(i); return; }
        const at = i < 0 ? list.count - 1 : i;
        if (list.interactive) list.positionViewAtIndex(at, ListView.Contain);
        const card = list.itemAtIndex(at);
        if (card) card.button.forceActiveFocus(Qt.TabFocusReason);
    }
    function step(e, at) {
        const to = LockKeys.down(e, at, list.count);
        if (to === null) return;
        e.accepted = true;
        if (to === "leave") ended();
        else focusAt(to);
    }
    function handOn(want) {
        const keys = [];
        let held = -1;
        for (let i = 0; i < list.count; i++) {
            const card = list.itemAtIndex(i);
            keys.push(card ? card.k : "");
            if (card && card.button.activeFocus) held = i;
        }
        if (held < 0) return;
        const to = LockKeys.heir(keys, held, want);
        if (to < 0) ended();
        else if (to !== held) focusAt(to);
    }
    property real plate: 0
    spacing: 8
    width: Theme.sp(430)
    readonly property real move: Theme.reduceMotion ? 0 : 1

    function notable(i) { return Notifs.notable(i); }
    function key(i) { return i.groupKey || (i.nid + ":" + i.time); }
    // Newest first, one entry per group: { k, item (the newest), count }.
    readonly property var groups: {
        const out = [], at = Object.create(null);
        for (const i of items.filter(notable).sort((a, b) => b.time - a.time)) {
            const k = key(i);
            if (at[k] === undefined) { at[k] = out.length; out.push({ k: k, item: i, count: 1 }); }
            else out[at[k]].count++;
        }
        return out;
    }
    property real room: Infinity
    function fits(total, room, each, gap, note) {
        const h = k => Array.isArray(each) ? Number(each[k]) || 0 : each;
        let n = Math.min(3, total);
        const used = m => { let t = 0; for (let k = 0; k < m; k++) t += h(k); return t; };
        while (n > 0 && used(n) + (n - 1) * gap + (n < total ? gap + note : 0) > room) n--;
        return n;
    }
    function guardNote(g) { return guarded(members(g.k)) && !isCode(g.item) && !Notifs.lockHidden(g.item); }
    function cardHeight(g) {
        const i = g.item;
        const sub = probeSub.implicitHeight;
        const words = sub + 2 + probeHead.implicitHeight
            + (preview(i) !== "" ? 2 + probeBody.implicitHeight : 0)
            + (!!i.status && !Notifs.lockHidden(i) ? 2 + 2 + Math.max(Theme.sp(13), sub) : 0)
            + (guardNote(g) ? 2 + 2 + sub : 0);
        return Math.max(Theme.sp(64), Math.max(Theme.sp(38) + 28, words + 27)) + (g.count > 1 ? 8 : 0);
    }
    Label { id: probeSub; visible: false; text: "Ag"; size: Theme.tSub; weight: Theme.wMedium }
    Label { id: probeHead; visible: false; text: "Ag"; size: Theme.tCallout; weight: Theme.wSemibold }
    Label { id: probeBody; visible: false; text: "Ag"; size: Theme.tBody; weight: Theme.wMedium }
    readonly property bool privateStack: groups.length > 0 && groups.every(g => Notifs.lockHidden(g.item))
    readonly property var shownGroups: privateStack || folded || mode === "off" ? [] : open ? groups : groups.slice(0, fits(groups.length, room, groups.slice(0, 3).map(cardHeight), spacing, probeBody.implicitHeight + Theme.s2))
    readonly property var byKey: { const m = Object.create(null); for (const g of shownGroups) m[g.k] = g; return m; }

    readonly property int remaining: groups.slice(shownGroups.length).reduce((n, group) => n + group.count, 0)
    readonly property string summary: remaining === 0 ? "" : shownGroups.length ? remaining + " more"
        : remaining === 1 ? "1 notification" : remaining + " notifications"

    // A code can sit in the title as well as the body ("123456 is your
    // code"), and the title is drawn on its own line: both are checked, both hidden.
    // At least as careful as the rest of the shell (review 2026-11-10, finding
    // 06): anything Notifs.otpOf calls a code (grouped "123 456", a Security
    // PIN) is one here too, and so is a text that talks about a code and has
    // a number that could be one (Notifs.otpLikely). Not a link, a date or a
    // branch name: "Code hidden" on every GitHub notification taught nothing.
    function isCode(i) { return Notifs.otpOf(i) !== "" || Notifs.otpLikely(i); }
    function heading(i) {
        if (isCode(i) && Notifs.codeShaped(i.title || "")) return (i.app || "Verification") + " · code";
        if (Notifs.lockHidden(i)) return i.app || "Message";
        return i.title || i.app || "";
    }
    function preview(i) {
        if (isCode(i)) return "Unlock to see the code";
        if (Notifs.lockHidden(i)) return "Unlock to read";
        return Privacy.glance(i.body);
    }

    function guarded(list) { return list.some(i => Notifs.lockHidden(i) || isCode(i) || Notifs.urgent(i)); }
    function members(k) { return items.filter(i => key(i) === k); }
    function clear(k) {
        const all = members(k);
        if (guarded(all)) return false;
        Notifs.clear(all, "lock");
        return true;
    }
    readonly property var clearable: groups.filter(g => !guarded(members(g.k)))
    function clearAll() {
        touched();
        const all = [];
        for (const g of clearable) for (const i of members(g.k)) all.push(i);
        if (all.length) Notifs.clear(all, "lock");
    }
    function shows(i) { return !isCode(i) && !Notifs.lockHidden(i); }
    function whole(i) { return shows(i) ? Privacy.reading(i.body) : preview(i); }
    function earlier(k) {
        return members(k).filter(shows).sort((a, b) => b.time - a.time).slice(1, 5);
    }
    function was(i, now) { return i.title && i.title !== now.title ? i.title + " · " + Privacy.glance(i.body) : Privacy.glance(i.body) || i.title || ""; }

    property real now: Date.now()
    onVisibleChanged: if (visible) now = Date.now()
    Timer { interval: 30000; running: stack.visible && !Saver.screensOff && stack.groups.length > 0; repeat: true; onTriggered: stack.now = Date.now() }
    function ago(t) {
        const m = Math.floor((now - t) / 60000);
        return m < 1 ? "now" : m < 60 ? m + "m ago" : Math.floor(m / 60) + "h ago";
    }

    // Kept as a model of keys, so only what changed animates (a fresh array
    // would replay every card).
    ListModel { id: model }
    onShownGroupsChanged: Qt.callLater(stack.syncModel)
    function syncModel() {
        if (!stack || !stack.handOn) return;
        const want = shownGroups.map(g => g.k);
        handOn(want);
        for (let i = model.count - 1; i >= 0; i--)
            if (want.indexOf(model.get(i).k) < 0) model.remove(i);
        want.forEach((k, i) => {
            let at = -1;
            for (let j = 0; j < model.count; j++) if (model.get(j).k === k) at = j;
            if (at < 0) model.insert(i, { k: k });
            else if (at !== i) model.move(at, i, 1);
        });
    }

    ListView {
        id: list
        width: parent.width
        visible: stack.shownGroups.length > 0
        readonly property real most: stack.open ? Math.max(Theme.sp(64), stack.room - (stack.restOn || stack.sweepOn ? tools.height + stack.spacing : 0)) : Infinity
        height: Math.min(contentHeight, most)
        interactive: stack.open && contentHeight > height + 1
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds
        spacing: 8
        model: model
        // One moment, one timing family: the arriving card (the lead) and the
        // cards it pushes down move together, same curve, same length. No
        // overshoot: a notification arriving isn't a flick or a plug-in
        // (STATES.md), and the lock screen should read calm.
        add: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                NumberAnimation { property: "scale"; from: 1 - 0.04 * stack.move; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            }
        }
        displaced: Transition {
            NumberAnimation { property: "y"; duration: Theme.reduceMotion ? 0 : Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            NumberAnimation { properties: "opacity,scale"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        }
        remove: Transition {
            NumberAnimation { property: "opacity"; to: 0; duration: Theme.microMs }
        }
        delegate: Item {
            id: card
            required property string k
            required property int index
            readonly property alias button: face
            readonly property alias arrow: more
            readonly property bool open: stack.reading === k
            readonly property var before: stack.shows(item) ? stack.earlier(k) : []
            readonly property bool opens: stack.shows(item) && (open || before.length > 0 || headLabel.truncated || lineLabel.truncated || stack.whole(item).length > line.length)
            readonly property var group: stack.byKey[k] || ({ item: ({}), count: 0 })
            readonly property var item: group.item
            readonly property bool loud: item.severity === "critical" || item.severity === "warning"
            readonly property color tone: item.severity === "critical" ? Theme.red : Theme.orange
            readonly property color statusColor: item.statusTone === "positive" ? Theme.green : item.statusTone === "caution" ? Theme.orange
                : item.statusTone === "critical" ? Theme.red : Qt.rgba(1, 1, 1, 0.7)
            readonly property string line: stack.preview(item)
            readonly property bool stacked: group.count > 1
            readonly property bool guarded: stack.guarded(stack.members(k))
            readonly property bool guardNote: stack.guardNote(group)
            width: list.width
            height: face.height + (stacked ? 8 : 0)

            // More from the same conversation: a card peeking out below.
            Item {
                visible: card.stacked
                anchors { left: parent.left; right: parent.right; top: face.bottom; bottom: parent.bottom }
                clip: true
                GlassCard {
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                    width: parent.width - 24; height: 30
                    radius: Theme.r3
                    tint: Theme.plated(stack.plate, Theme.wash(2).a)
                    sheen: 0
                    darkRing: 0
                    edgeColor: Theme.edge(1)
                }
            }
            Pressable {
                id: face
                row: true
                cornerRadius: faceBg.radius
                tabStop: activeFocus || card.index === stack.stop
                onActiveFocusChanged: if (activeFocus) stack.last = card.k
                width: parent.width
                height: Math.max(Theme.sp(64), Math.max(iconBox.height + 28, words.implicitHeight + 27))
                clip: growing.running
                Behavior on height {
                    enabled: stack.open && !Theme.reduceMotion
                    NumberAnimation { id: growing; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                }
                onHeightChanged: if (card.open && list.interactive) list.positionViewAtIndex(card.index, ListView.Contain)

                GlassCard {
                    id: faceBg
                    anchors.fill: parent
                    radius: Theme.r4
                    property real frost: face.hovered ? Theme.wash(4).a : Theme.platter.a
                    Behavior on frost { NumberAnimation { duration: Theme.colorMs } }
                    tint: Theme.plated(stack.plate, frost)
                    sheen: 0
                    darkRing: 0
                    edgeColor: card.loud ? Qt.alpha(card.tone, 0.55) : Theme.edge(3)
                }
                Item {
                    id: iconBox
                    x: 14; y: 14
                    width: Theme.sp(38); height: width
                    ClippingRectangle {
                        anchors.fill: parent
                        radius: Theme.innerRadius(Theme.r4, Theme.s3)
                        color: "transparent"
                        visible: icon.status === Image.Ready
                        Image { id: icon; anchors.fill: parent; source: Notifs.lockHidden(card.item) ? NotifAdapters.iconForApp(card.item.app || "") : NotifAdapters.resolveIcon(card.item); sourceSize: Qt.size(76, 76); fillMode: Image.PreserveAspectCrop; asynchronous: true; mipmap: true }
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: icon.status !== Image.Ready
                        radius: width / 2
                        color: card.loud ? Qt.alpha(card.tone, 0.25) : Theme.wash(3)
                        Icon {
                            anchors.centerIn: parent
                            color: card.loud ? card.tone : "white"
                            name: card.item.severity === "critical" ? "warning" : card.item.severity === "warning" ? "warning-octagon" : "bell"
                            size: Theme.sp(18)
                        }
                    }
                    // How many in this conversation.
                    Rectangle {
                        visible: card.stacked
                        anchors { right: parent.right; top: parent.top; rightMargin: -Theme.s2; topMargin: -Theme.s2 }
                        width: Math.max(height, countLabel.implicitWidth + 10); height: Math.max(Theme.sp(18), countLabel.implicitHeight + 2); radius: height / 2
                        color: "white"
                        Label { id: countLabel; anchors.centerIn: parent; text: card.group.count; size: Theme.tFootnote; weight: Theme.wBold; rounded: true; color: Theme.inkOnLight }
                    }
                }
                Column {
                    id: words
                    anchors { left: iconBox.right; leftMargin: 12; right: parent.right; rightMargin: 16; top: parent.top; topMargin: 13 }
                    spacing: 2
                    Item {
                        width: parent.width; height: appLabel.height
                        Label {
                            id: appLabel
                            anchors.left: parent.left
                            width: parent.width - when.width - when.anchors.rightMargin - 8
                            elide: Text.ElideRight
                            text: card.item.app || "Notification"
                            size: Theme.tSub; weight: Theme.wMedium
                            color: Theme.textSecondary
                        }
                        Label {
                            id: when
                            anchors { right: parent.right; rightMargin: card.opens ? more.width - Theme.s2 : 0 }
                            text: stack.ago(card.item.time)
                            size: Theme.tSub
                            color: Theme.textSecondary
                        }
                    }
                    Label {
                        id: headLabel
                        width: parent.width
                        maximumLineCount: card.open ? 3 : 1
                        wrapMode: card.open ? Text.Wrap : Text.NoWrap
                        elide: Text.ElideRight
                        text: stack.heading(card.item)
                        textFormat: Text.PlainText
                        size: Theme.tCallout; weight: Theme.wSemibold
                        color: "white"
                    }
                    Label {
                        id: lineLabel
                        visible: card.line !== ""
                        width: parent.width
                        maximumLineCount: card.open ? 8 : 1
                        wrapMode: card.open ? Text.Wrap : Text.NoWrap
                        elide: Text.ElideRight
                        text: card.open ? stack.whole(card.item) : card.line
                        textFormat: Text.PlainText
                        size: Theme.tBody
                        font.italic: stack.isCode(card.item)
                        color: Qt.rgba(1, 1, 1, stack.isCode(card.item) ? 0.7 : 0.78)
                    }
                    Row {
                        id: statusRow
                        visible: !!card.item.status && !Notifs.lockHidden(card.item)
                        topPadding: 2
                        spacing: 5
                        Icon {
                            visible: !!card.item.statusGlyph
                            anchors.verticalCenter: parent.verticalCenter
                            nerd: card.item.statusGlyph || ""
                            size: Theme.sp(13)
                            color: card.statusColor
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            text: statusRow.visible ? card.item.status : ""
                            size: Theme.tSub; weight: Theme.wMedium
                            color: card.statusColor
                        }
                    }
                    Repeater {
                        model: card.open ? card.before : []
                        Item {
                            id: past
                            required property var modelData
                            width: words.width; height: pastLine.height + Theme.s2
                            Label {
                                id: pastLine
                                anchors { left: parent.left; right: pastWhen.left; rightMargin: Theme.s2; bottom: parent.bottom }
                                maximumLineCount: 2
                                wrapMode: Text.Wrap
                                elide: Text.ElideRight
                                text: stack.was(past.modelData, card.item)
                                textFormat: Text.PlainText
                                size: Theme.tBody
                                color: Theme.textSecondary
                            }
                            Label {
                                id: pastWhen
                                anchors { right: parent.right; top: pastLine.top }
                                text: stack.ago(past.modelData.time)
                                size: Theme.tSub
                                color: Theme.textSecondary
                            }
                        }
                    }
                    Label {
                        visible: card.guardNote
                        topPadding: 2
                        text: "Unlock to clear"
                        size: Theme.tSub; weight: Theme.wMedium
                        color: Qt.rgba(1, 1, 1, 0.62)
                    }
                }
                Pressable {
                    id: more
                    visible: card.opens
                    enabled: visible
                    anchors { right: parent.right; rightMargin: Theme.s1; top: parent.top; topMargin: Theme.s1 }
                    width: Theme.sp(32); height: width
                    cornerRadius: height / 2
                    tabStop: false
                    label: card.open ? "Show less" : "Show more"
                    onActivated: stack.read(card.k, !card.open)
                    Rectangle { anchors.fill: parent; radius: height / 2; color: more.hovered ? Theme.wash(2) : "transparent"; Behavior on color { ColorAnimation { duration: Theme.hoverMs } } }
                    Icon {
                        anchors.centerIn: parent
                        name: "caret-down"
                        size: Theme.sp(Theme.glyphS)
                        color: Theme.textSecondary
                        rotation: card.open ? 180 : 0
                        Behavior on rotation { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    }
                }
                onActivated: if (!stack.fresh) stack.tapped(card.item)
                // The keyboard's way to the same two things: Enter asks to open it,
                // Delete clears the conversation (as a swipe does).
                onKeyPressed: e => {
                    const to = card.opens ? LockKeys.fold(e, card.open) : null;
                    if (to !== null) {
                        stack.read(card.k, to);
                        e.accepted = true;
                    } else if (e.key === Qt.Key_Delete) {
                        stack.clear(card.k);
                        e.accepted = true;
                    } else stack.step(e, card.index);
                }
                // Only what the lock screen already shows (its heading and line, never more).
                Accessible.name: (card.item.app || "Notification") + ": " + stack.heading(card.item)
                Accessible.description: card.line + (statusRow.visible ? ". " + card.item.status : "") + (card.guardNote ? ". Unlock to clear" : "") + (card.opens && !card.open ? ". Right arrow shows more" : "")
                // Swipe it away, either way: the shell's one swipe (components/
                // SwipeAway), as in the notch's list and the center. It follows the
                // pointer 1:1 and fades with the distance; past 40 % of its width or
                // on a flick it leaves at the pointer's speed, otherwise it comes home,
                // and it can be caught on the way. The conversation clears as it
                // leaves (it only clears; nothing opens while locked). This used to be
                // its own drag: a fixed 100 px line, a fixed-length ease whatever the
                // speed, and no fade until it was already going.
                SwipeAway {
                    id: swipe
                    span: card.width
                    held: card.guarded
                    onLeaving: stack.clear(card.k)
                }
                transform: Translate { x: swipe.offset }
                opacity: swipe.fade
            }
        }
    }
    ScrollFade { flickable: list; active: stack.open }

    component Chip: Pressable {
        id: chip
        property string text
        cornerRadius: height / 2
        width: chipText.width + Theme.s5; height: chipText.height + Theme.s3
        onKeyPressed: e => {
            if (LockKeys.down(e, 0, 1) === null) return;
            e.accepted = true;
            stack.ended();
        }
        GlassCard { anchors.fill: parent; radius: height / 2; tint: Theme.plated(stack.plate, chip.hovered ? Theme.wash(4).a : Theme.platter.a); sheen: 0; darkRing: 0 }
        Label {
            id: chipText
            anchors.centerIn: parent
            text: chip.text
            tabular: true
            size: Theme.tBody; weight: Theme.wMedium
            color: Theme.textPrimary
        }
        Accessible.name: text
    }
    Row {
        id: tools
        anchors.horizontalCenter: parent.horizontalCenter
        visible: stack.restOn || stack.sweepOn
        spacing: Theme.s2
        Chip {
            id: rest
            visible: stack.restOn
            enabled: stack.canOpen || stack.canFold
            text: stack.canFold ? "Show less" : stack.summary
            onActivated: {
                if (stack.canOpen) { stack.unfold(stack.folded ? 0 : stack.shownGroups.length); return; }
                stack.touched();
                stack.open = false;
            }
            Accessible.role: enabled ? Accessible.Button : Accessible.StaticText
            Accessible.description: stack.canOpen ? "Shows the messages" : ""
        }
        Chip {
            id: sweep
            visible: stack.sweepOn
            text: stack.undoable > 0 ? "Cleared " + stack.undoable + " · Undo" : "Clear all"
            onActivated: {
                if (stack.undoable > 0) { stack.touched(); Notifs.undoClear(); }
                else stack.clearAll();
            }
        }
    }
}
