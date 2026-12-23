// Segmented tabs, Fluid Functionalism's sizing: a 36px track with 4px
// padding around 28px segments; the selected pill slides on the moderate
// spring (critically damped: it lands exactly). Corners are concentric
// (pill radius = track radius − padding). The selected label turns semibold.
//
//   Segmented { options: [{ id: "a", label: "Notifications", badge: 3 }, …]; current: "a"; onPicked: id => … }
import QtQuick
import Quickshell
import QtQuick.Layouts
import QtQuick.Controls as QtControls
import qs.config
import "../services/change.mjs" as Change
import "../services/controlsRegistry.mjs" as ControlRegistry

Rectangle {
    id: seg

    property var options: []
    readonly property var available: (options || []).filter(o => o && !o.disabled)
    property string current: ""
    property string label: ""
    property Item downTarget: null
    property string agentRef: ""
    property string agentPanel: ""
    property string agentGroup: ""
    property string agentConfirm: ""
    property bool agentSecret: false
    property bool agentHidden: false
    property bool agentUntrusted: false
    property string _regId: ""
    readonly property string rowLabel: {
        if (seg.label) return seg.label;
        for (let p = seg.parent, k = 0; p && k < 4; p = p.parent, k++)
            if (typeof p.label === "string" && p.label) return p.label;
        return "";
    }
    signal picked(string id)
    signal changeRequested(var value, var details)

    function request(value, reason, source) {
        if (!seg.enabled) return false;
        const id = String(value === undefined || value === null ? "" : value);
        if (!id) return false;
        const opts = seg.available;
        let found = false;
        for (let i = 0; i < opts.length; i++) {
            if (opts[i] && String(opts[i].id) === id) { found = true; break; }
        }
        if (!found) return false;
        const details = Change.details(reason || "program", source || "person");
        seg.changeRequested(id, details);
        if (details.cancelled) return false;
        seg.picked(id);
        return true;
    }

    readonly property int pad: 4
    implicitHeight: Math.max(Theme.controlMin, 36, Math.ceil(Theme.tBody * Theme.textScale) + 16)
    height: implicitHeight
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.preferredWidth: implicitWidth
    radius: 12
    // Given a width, the segments share the spare room evenly on top of
    // their natural widths (so a long label never squeezes a short one).
    implicitWidth: naturalSum + pad * 2
    // Summed when segments come and go or change size (itemAt() isn't
    // something a binding can watch: built in the background, the segments
    // arrive after a binding would have run).
    // A pixel of slack: at 120 % text the natural width is a fraction, a
    // layout hands back a whole number, and the control fell into its
    // drop-down form for want of 0.4 px (Settings → Top bar).
    readonly property bool compact: width < naturalSum + pad * 2 - 1
    // Too narrow for its segments: the same choice as a drop-down, drawn as
    // the rest of the shell is (the toolkit's own is a white box).
    QtControls.ComboBox {
        id: drop
        anchors.fill: parent
        visible: seg.compact
        model: seg.available
        textRole: "label"
        valueRole: "id"
        currentIndex: seg.available.findIndex(o => o.id === seg.current)
        font.pixelSize: Math.round(Theme.tBody * Theme.textScale)
        Accessible.name: seg.rowLabel || "Choose section"
        onActivated: seg.request(currentValue, "select", "person")
        background: Item {}
        contentItem: Label {
            leftPadding: 12; rightPadding: 28
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            text: drop.displayText
            size: Theme.tBody; weight: Theme.wSemibold
        }
        indicator: Icon {
            x: drop.width - width - 10
            anchors.verticalCenter: parent.verticalCenter
            name: "caret-down"
            size: Theme.glyphS
            color: Theme.textSecondary
        }
        delegate: QtControls.ItemDelegate {
            id: choice
            required property var modelData
            required property int index
            width: drop.width
            height: Theme.sp(32)
            highlighted: drop.highlightedIndex === index
            background: Rectangle { radius: Theme.r1; color: choice.highlighted ? Theme.rowHover : "transparent" }
            contentItem: Label {
                leftPadding: 8
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: choice.modelData.label
                size: Theme.tBody; weight: choice.index === drop.currentIndex ? Theme.wSemibold : Theme.wRegular
            }
        }
        popup: QtControls.Popup {
            y: drop.height + 4
            width: drop.width
            padding: 4
            implicitHeight: contentItem.implicitHeight + 8
            background: Rectangle { radius: Theme.r2; color: Theme.glassSolid; border.width: 1; border.color: Theme.cardEdge }
            contentItem: ListView {
                clip: true
                implicitHeight: contentHeight
                model: drop.popup.visible ? drop.delegateModel : null
                currentIndex: drop.highlightedIndex
            }
        }
    }
    property real naturalSum: 0
    function measure() {
        let sum = 0;
        for (let k = 0; k < rep.count; k++) { const it = rep.itemAt(k); if (it) sum += it.natural; }
        naturalSum = sum;
        pickCurrent();
    }
    readonly property real extra: rep.count ? Math.max(0, (width - pad * 2 - naturalSum) / rep.count) : 0
    color: Theme.trough

    // Found, not bound: a binding over itemAt() ran once, before the
    // segments existed, and stayed null, so the selected pill never showed
    // (the center's tabs had only a bolder label). Looked up again whenever
    // the segments or the choice change.
    property Item currentItem: null
    function pickCurrent() {
        let found = null;
        for (let k = 0; k < rep.count; k++) {
            const it = rep.itemAt(k);
            if (it && it.optionId === current) { found = it; break; }
        }
        const first = !currentItem;
        currentItem = found;
        if (found) place(first);
    }
    onCurrentChanged: pickCurrent()
    // Deferred: on a reload the item can be gone by the time this runs.
    function measureLater() { Qt.callLater(() => { if (seg && typeof seg.measure === "function" && typeof seg.pickCurrent === "function") seg.measure(); }); }
    function placeLater() { Qt.callLater(() => { if (seg && typeof seg.place === "function") seg.place(true); }); }
    onExtraChanged: placeLater()
    Component.onCompleted: {
        placeLater();
        seg._regId = ControlRegistry.registerControl(seg, {
            role: "segmented",
            name: () => seg.Accessible.name,
            value: () => seg.current,
            enabled: () => seg.enabled,
            actions: ["select", "set"],
            items: () => seg.available.map(o => ({ id: String(o.id), label: String(o.label || o.id) })),
            request: (v, r, s) => seg.request(v, r, s),
            invokeAction: (act, args, src) => seg.request(args && args.value !== undefined ? args.value : args, "program", src),
        });
    }
    Component.onDestruction: ControlRegistry.unregisterControl(seg._regId)
    function place(snap) {
        if (!currentItem) return;
        if (snap) { px.snap(currentItem.x); pw.snap(currentItem.width); }
        else { px.target = currentItem.x; pw.target = currentItem.width; }
    }
    Connections {
        target: seg.currentItem
        function onXChanged() { seg.place(px.settled && pw.settled); }
        function onWidthChanged() { seg.place(px.settled && pw.settled); }
    }
    Spring { id: px; tier: Theme.springModerate; epsilon: 0.25 }
    Spring { id: pw; tier: Theme.springModerate; epsilon: 0.25 }

    Rectangle {
        visible: !seg.compact
        x: seg.pad + px.value
        y: seg.pad
        width: pw.value
        height: seg.height - seg.pad * 2
        radius: seg.radius - seg.pad
        color: Theme.thumb
        border.width: 1
        border.color: Theme.edge(1)
    }

    Row {
        id: row
        visible: !seg.compact
        x: seg.pad
        y: seg.pad
        Repeater {
            id: rep
            model: ScriptModel { values: seg.options || []; objectProp: "id" }
            onItemAdded: seg.measureLater()
            onItemRemoved: seg.measureLater()
            delegate: Item {
                id: opt
                required property var modelData
                readonly property string optionId: modelData.id
                enabled: !modelData.disabled
                readonly property bool on: seg.current === modelData.id
                readonly property real natural: inner.implicitWidth + 20
                onNaturalChanged: seg.measureLater()
                width: natural + seg.extra
                height: seg.height - seg.pad * 2
                scale: optArea.pressed ? Theme.pressScale : 1
                Behavior on scale { NumberAnimation { duration: optArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

                Row {
                    id: inner
                    anchors.centerIn: parent
                    spacing: 6
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: opt.modelData.label
                        size: Theme.tBody
                        weight: opt.on ? Theme.wSemibold : Theme.wRegular
                        color: opt.modelData.disabled ? Theme.textTertiary : opt.on ? Theme.textPrimary : Theme.textSecondary
                    }
                    Rectangle {
                        visible: (opt.modelData.badge || 0) > 0
                        anchors.verticalCenter: parent.verticalCenter
                        height: 16; radius: Theme.r1
                        width: Math.max(16, badgeText.implicitWidth + 9)
                        color: opt.modelData.alert ? Theme.red : Theme.wash(3)
                        Label {
                            id: badgeText
                            rounded: true
                            anchors.centerIn: parent
                            text: opt.modelData.badge || ""
                            size: Theme.tFootnote
                            weight: Theme.wSemibold
                            tabular: true
                        }
                    }
                }
                MouseArea {
                    id: optArea
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: seg.request(opt.modelData.id, "press", "person")
                }
                Accessible.role: Accessible.PageTab
                Accessible.name: opt.modelData.label
                Accessible.description: (opt.modelData.badge || 0) > 0 ? String(opt.modelData.badge) : ""
                Accessible.selected: opt.on
                Accessible.onPressAction: seg.request(opt.modelData.id, "program", "person")
            }
        }
    }

    // Keyboard and screen readers: a tab bar; ←→ move between its options.
    activeFocusOnTab: !seg.compact
    Accessible.role: Accessible.PageTabList
    Accessible.name: seg.rowLabel || (seg.options.find(o => o.id === seg.current) || {}).label || ""
    Accessible.description: seg.rowLabel ? (seg.options.find(o => o.id === seg.current) || {}).label || "" : ""
    property ListKeys keys: ListKeys {
        axis: "horizontal"
        activate: false
        count: seg.options.length
        skip: i => !!seg.options[i]?.disabled
        recoverOnShrink: false
        current: seg.options.findIndex(o => o.id === seg.current)
        onMoved: i => seg.request(seg.options[i].id, "key", "person")
    }
    function leaveDown() {
        const to = seg.downTarget && seg.downTarget.visible && seg.downTarget.enabled ? seg.downTarget : seg.nextItemInFocusChain(true);
        if (to && to !== seg) to.forceActiveFocus(Qt.TabFocusReason);
    }
    Keys.onPressed: e => {
        if (seg.keys.handle(e) || e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { e.accepted = true; return; }
        if ((e.key === Qt.Key_Up || e.key === Qt.Key_Down) && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            if (e.key === Qt.Key_Down) seg.leaveDown();
            e.accepted = true;
        }
    }
    FocusRing { focusOf: seg.compact ? drop : seg }
}
