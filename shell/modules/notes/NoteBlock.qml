import QtQuick
import qs.config
import qs.components
import "blocks.mjs" as B

FocusScope {
    id: block
    required property int index
    required property string raw
    required property Item host

    readonly property var info: B.classify(raw)
    readonly property string kind: info.kind
    readonly property bool listed: B.isList(kind)
    readonly property bool boxed: kind === "code" || kind === "table"
    readonly property bool editing: !!host && host.editing && host.cur === index
    readonly property bool picked: !!host && host.blockSel && index >= host.selLow && index <= host.selHigh
    property Item live: null

    readonly property int px: kind === "heading" ? Theme.sp(info.level === 1 ? Theme.tTitle2 : info.level === 2 ? Theme.tTitle3 : info.level === 3 ? Theme.tHeadline : Theme.tCallout)
        : boxed ? Theme.sp(Theme.tSub) : Theme.sp(Theme.tCallout)
    readonly property int weight: kind === "heading" ? (info.level <= 2 ? Theme.wBold : Theme.wSemibold) : Theme.wRegular
    readonly property bool mono: kind === "code" || (kind === "table" && editing)
    readonly property string family: mono ? Theme.fontMono : px >= 20 ? Theme.displayFamily(weight) : Theme.textFamily(weight)
    readonly property string boldFamily: px >= 20 ? Theme.displayFamily(Theme.wBold) : Theme.textFamily(Theme.wBold)
    readonly property color ink: kind === "task" && info.done && !editing ? Theme.textTertiary : kind === "quote" ? Theme.textSecondary : Theme.textPrimary
    readonly property real gutter: listed ? Theme.sp(Theme.s5) : 0
    readonly property real inset: listed ? info.depth * Theme.sp(Theme.s5) + gutter : kind === "quote" ? Theme.s4 : boxed ? Theme.s3 : 0
    readonly property real topGap: kind === "heading" && index > 0 ? (info.level === 1 ? Theme.s4 : Theme.s3) : boxed ? Theme.s1 : 0
    readonly property real pad: boxed ? Theme.s2 : 0
    readonly property real lineH: metrics.height

    readonly property var inks: host ? { link: host.ink.link, code: host.ink.code, mono: host.ink.mono, faint: host.ink.faint, bold: boldFamily } : {}
    readonly property var shown: editing || !host ? null
        : kind === "code" ? B.renderCode(raw)
        : kind === "table" ? B.renderTable(raw, inks, { edge: host.css(Theme.edge(2)), pad: Theme.s1 })
        : kind === "divider" ? null
        : B.render(info.body, inks)

    width: ListView.view ? ListView.view.width : 0
    height: Math.max(Theme.sp(Theme.s5), topGap + body.height + pad * 2 + Theme.s1)

    function sourceAt(x, y) {
        if (!shown || kind === "table") return 0;
        const p = view.mapFromItem(block, x, y);
        const at = B.sourceAt(shown.map, view.positionAt(p.x, p.y));
        return kind === "code" ? at : info.start + at;
    }
    function caretAt(x, y) {
        if (!live) return 0;
        const p = live.mapFromItem(block, x, y);
        return live.positionAt(p.x, p.y);
    }
    function linkAt(x, y) {
        if (editing || !shown) return "";
        const p = view.mapFromItem(block, x, y);
        return view.linkAt(p.x, p.y);
    }

    FontMetrics {
        id: metrics
        font.family: block.family
        font.pixelSize: block.px
        font.weight: block.weight
    }

    Rectangle {
        visible: block.picked
        anchors.fill: parent
        anchors.bottomMargin: Theme.s1 / 2
        radius: Theme.r1
        color: Qt.alpha(Theme.accent, Theme.tintChip)
    }
    Rectangle {
        visible: block.boxed
        x: 0
        y: block.topGap
        width: parent.width - Theme.s3
        height: body.height + block.pad * 2
        radius: Theme.r1
        color: Theme.wash(1)
        border.width: 1
        border.color: Theme.edge(1)
    }
    Rectangle {
        visible: block.kind === "quote"
        x: Theme.s1
        y: block.topGap
        width: 3
        height: body.height
        radius: 1.5
        color: Theme.edge(3)
    }

    Item {
        id: mark
        visible: block.listed
        x: block.info.depth * Theme.sp(Theme.s5)
        y: block.topGap
        width: block.gutter
        height: block.lineH
        Rectangle {
            visible: block.kind === "bullet"
            anchors.centerIn: parent
            width: Theme.sp(6)
            height: width
            radius: width / 2
            color: block.info.depth % 2 === 0 ? Theme.textSecondary : "transparent"
            border.width: block.info.depth % 2 === 0 ? 0 : 1.5
            border.color: Theme.textSecondary
        }
        Label {
            visible: block.kind === "numbered"
            anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
            text: block.info.marker
            size: Theme.tCallout
            tabular: true
            color: Theme.textSecondary
        }
        Rectangle {
            id: box
            visible: block.kind === "task"
            anchors.centerIn: parent
            width: Theme.sp(16)
            height: width
            radius: 4
            color: block.info.done ? Theme.accent : boxArea.containsMouse ? Theme.wash(2) : "transparent"
            border.width: block.info.done ? 0 : 1.5
            border.color: Theme.edge(4)
            scale: boxArea.pressed ? Theme.pressScaleSmall : 1
            Behavior on color { ColorAnimation { duration: Theme.microMs } }
            Behavior on scale { NumberAnimation { duration: boxArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Icon {
                anchors.centerIn: parent
                visible: block.info.done
                name: "check"
                style: "bold"
                size: Theme.sp(Theme.tCaption)
                color: Theme.contrastInk(Theme.accent)
            }
            Accessible.role: Accessible.CheckBox
            Accessible.name: block.info.body || "Task"
            Accessible.checkable: true
            Accessible.checked: block.info.done
            Accessible.onPressAction: block.host.toggle(block.index)
            Accessible.onToggleAction: block.host.toggle(block.index)
        }
    }

    Item {
        id: body
        x: block.inset
        y: block.topGap + block.pad
        width: Math.max(Theme.sp(40), block.width - x - Theme.s3 - block.pad)
        height: Math.max(block.lineH, block.editing ? (block.live ? block.live.height : block.lineH) : block.kind === "divider" ? block.lineH : view.height)

        Rectangle {
            visible: block.kind === "divider" && !block.editing
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 1
            color: Theme.edge(2)
        }
        TextEdit {
            id: view
            visible: !block.editing && block.kind !== "divider"
            width: parent.width
            readOnly: true
            activeFocusOnPress: false
            selectByMouse: false
            textFormat: TextEdit.RichText
            wrapMode: block.kind === "code" ? TextEdit.WrapAnywhere : TextEdit.Wrap
            text: block.shown ? block.shown.html : ""
            color: block.ink
            font.family: block.family
            font.pixelSize: block.px
            font.weight: block.weight
            font.letterSpacing: block.mono ? 0 : Theme.tracking(block.px, false)
            font.variableAxes: Theme.axesFor(block.px)
            font.strikeout: block.kind === "task" && block.info.done
            renderType: Text.NativeRendering
            Accessible.role: Accessible.StaticText
            Accessible.name: block.kind === "divider" ? "Divider" : block.kind === "code" ? "Code: " + block.info.body : block.info.body
        }
        Loader {
            active: block.editing
            focus: true
            width: parent.width
            sourceComponent: TextEdit {
                id: input
                property string base: ""
                property string source: ""
                property bool quiet: false
                width: parent ? parent.width : 0
                readOnly: !block.host || !block.host.ready
                wrapMode: block.kind === "code" || block.kind === "table" ? TextEdit.WrapAnywhere : TextEdit.Wrap
                textFormat: TextEdit.PlainText
                selectByMouse: false
                persistentSelection: true
                color: block.ink
                selectionColor: Qt.alpha(Theme.accent, 0.45)
                selectedTextColor: Theme.textPrimary
                font.family: block.family
                font.pixelSize: block.px
                font.weight: block.weight
                font.letterSpacing: block.mono ? 0 : Theme.tracking(block.px, false)
                font.variableAxes: Theme.axesFor(block.px)
                renderType: Text.NativeRendering
                cursorDelegate: SpringCaret {}
                Keys.onPressed: e => { if (block.host.keyIn(block.index, input, e)) e.accepted = true; }
                onTextChanged: if (!quiet) block.host.typed(block.index, input)
                onCursorPositionChanged: if (!quiet) block.host.moved(block.index, input)
                onCursorRectangleChanged: block.host.reveal(input)
                Component.onCompleted: {
                    block.live = input;
                    block.host.adopt(block.index, input);
                }
                Component.onDestruction: {
                    if (block.live === input) block.live = null;
                    if (block.host.live === input) block.host.live = null;
                }
                Accessible.role: Accessible.EditableText
                Accessible.name: block.host ? block.host.name : ""
                Accessible.multiLine: block.boxed
            }
        }
    }

    onRawChanged: if (live) host.sync(index, live)

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        property string link: ""
        property bool overLink: false
        property bool spanning: false
        cursorShape: overLink ? Qt.PointingHandCursor : Qt.IBeamCursor
        onPressed: m => {
            spanning = false;
            if (m.modifiers & Qt.ShiftModifier) { block.host.extend(block.index); return; }
            link = block.linkAt(m.x, m.y);
            if (link !== "") return;
            if (block.editing && block.live) block.host.pointed(block.index, block.caretAt(m.x, m.y), false);
            else block.host.place(block.index, block.sourceAt(m.x, m.y));
        }
        onPositionChanged: m => {
            if (!pressed) { overLink = block.linkAt(m.x, m.y) !== ""; return; }
            if (link !== "") return;
            const row = block.host.rowAt(mapToItem(block.host.content, m.x, m.y).y);
            if (row !== block.index && row >= 0) { spanning = true; block.host.span(block.index, row); return; }
            if (spanning) { spanning = false; block.host.place(block.index, block.sourceAt(m.x, m.y)); }
            if (block.live) block.host.pointed(block.index, block.caretAt(m.x, m.y), true);
        }
        onReleased: m => {
            if (link !== "" && block.linkAt(m.x, m.y) === link) block.host.followLink(link);
            link = "";
        }
        onDoubleClicked: if (block.live) block.live.selectWord()
        Accessible.ignored: true
    }
    MouseArea {
        id: boxArea
        visible: block.kind === "task"
        x: mark.x
        y: mark.y
        width: mark.width
        height: Math.max(mark.height, Theme.sp(24))
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: block.host.toggle(block.index)
        Accessible.ignored: true
    }
}
