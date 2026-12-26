import QtQuick
import qs.config
import qs.components
import qs.services
import "../../../services/ai/agents.mjs" as A

Item {
    id: menu

    property Item anchorItem
    property bool open: false
    readonly property real menuW: Math.min(Theme.sp(390), width - Theme.s4)
    Accessible.role: Accessible.PopupMenu
    Accessible.name: "Models"
    signal closed()
    signal moveAsked(var row)

    anchors.fill: parent
    visible: t.value > 0.002 || open
    z: 40

    function toggle() { open = !open; }
    onOpenChanged: {
        query = "";
        if (open) {
            OllamaService.probe();
            AssistantAgents.look();
            from = anchorItem ? anchorItem.mapToItem(menu, 0, 0, anchorItem.width, anchorItem.height) : Qt.rect(20, height - 60, 120, 30);
            seek();
            arriving = true;
            keyboard = false;
        } else {
            closed();
        }
        t.target = open ? 1 : 0;
        if (Theme.reduceMotion) t.settle();
    }

    function guidance(name) {
        const caps = (OllamaService.modelInfo[name] || {}).capabilities || [];
        if (!caps.length) return "Capabilities unknown";
        const tasks = [];
        if (caps.includes("tools")) tasks.push("Tools for actions");
        if (caps.includes("vision")) tasks.push("Vision for images");
        if (caps.includes("thinking")) tasks.push("Thinking");
        return tasks.join(" · ") || (caps.includes("completion") ? "Text chat" : caps.join(" · "));
    }
    function tokens(n) {
        return n < 1000 ? String(n) : Math.round(n / (n % 1024 === 0 ? 1024 : 1000)) + "k";
    }
    function describe(name) {
        const i = OllamaService.modelInfo[name] || {};
        const facts = [];
        if (i.sizeGb) facts.push(i.sizeGb + " GB");
        facts.push(tokens(OllamaService.contextFor(name)) + (i.contextLength ? " of " + tokens(i.contextLength) : "") + " context");
        return facts.join(" · ");
    }
    readonly property string here: A.whoLine("", null)
    readonly property var models: OllamaService.availableModels.map(n => ({
        kind: "local", agent: "", id: n, name: n, role: guidance(n), detail: describe(n), loaded: OllamaService.isLoaded(n), section: here }))
    readonly property var localNote: models.length || query ? [] : [{ kind: "note", agent: "", id: "", section: here, loaded: false, detail: "",
        name: OllamaService.status === "ready" ? "No models yet" : "Ollama isn't running",
        role: OllamaService.status === "ready" ? "Get one with Ollama, then open this again." : "Start it to chat without going online." }]
    readonly property var online: AssistantAgents.rows(OllamaService.agent, OllamaService.model, query)
        .map(r => ({ kind: r.kind, agent: r.agent, id: r.id, name: r.name, role: r.about, detail: "", loaded: false, section: r.section }))
    function canPick(m) { return !!m && m.kind !== "note" && m.kind !== "more"; }
    function chosen(m) {
        if (!canPick(m) || m.kind === "sign-in" || m.agent !== OllamaService.agent) return false;
        const offer = AssistantAgents.offers[m.agent];
        return m.kind === "agent" || m.id === (OllamaService.model || (offer ? offer.model : ""));
    }
    function step(by) {
        for (let i = sel + by; i >= 0 && i < shown.length; i += by) if (canPick(shown[i])) { sel = i; return; }
    }

    function rank(text, q) {
        const s = text.toLowerCase();
        if (s === q) return 0;
        if (s.startsWith(q)) return 1;
        if (s.indexOf(q) >= 0) return 2;
        let j = 0;
        for (let i = 0; i < s.length && j < q.length; i++) if (s[i] === q[j]) j++;
        return j === q.length ? 3 : 9;
    }
    property string query: ""
    readonly property var shown: {
        const q = query.toLowerCase().trim();
        const local = !q ? models : models.map(m => ({ m: m, r: Math.min(rank(m.role, q), rank(m.id, q)) }))
            .filter(x => x.r < 9).sort((a, b) => a.r - b.r).map(x => x.m);
        return local.concat(localNote, online);
    }
    property int sel: 0
    property bool keyboard: false
    onQueryChanged: seek()
    function seek() {
        const at = query ? -1 : shown.findIndex(m => chosen(m));
        sel = Math.max(0, at >= 0 ? at : shown.findIndex(m => canPick(m)));
    }

    function pick(m) {
        if (!canPick(m)) return;
        open = false;
        if (m.kind === "sign-in") AssistantAgents.signIn(m.agent);
        else if (A.movesWords(OllamaService.messages, OllamaService.agent, m.agent)) moveAsked(m);
        else OllamaService.choose(m.agent, m.id);
    }
    function pickFork(m) {
        if (!canPick(m) || m.kind === "sign-in") return;
        if (m.agent || OllamaService.agent) OllamaService.chooseInNewChat(m.agent, m.id);
        else OllamaService.forkAt(-1, m.id);
        open = false;
    }

    function key(event) {
        if (!open) return false;
        arriving = false;
        const k = event.key;
        if (k === Qt.Key_Escape || ((event.modifiers & Qt.ControlModifier) && k === Qt.Key_K)) open = false;
        else if (k === Qt.Key_Down) { keyboard = true; step(1); }
        else if (k === Qt.Key_Up) { keyboard = true; step(-1); }
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) pickFork(shown[sel]);
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) pick(shown[sel]);
        else if (k === Qt.Key_Backspace) query = query.slice(0, -1);
        else if (event.text && event.text.length === 1 && event.text >= " " && !(event.modifiers & Qt.ControlModifier)) query += event.text;
        return true;
    }

    property real floor: height
    property rect from: Qt.rect(0, 0, 120, 30)
    readonly property real toW: menuW
    readonly property real toH: Math.min(floor - 2 * Theme.s3, Theme.sp(460), head.height + list.contentHeight + foot.height + 14)
    readonly property real toX: Math.max(Theme.s2, Math.min(width - toW - Theme.s2, from.x))
    readonly property real toY: Math.max(Theme.s3, from.y - toH - Theme.s2)
    property bool arriving: false
    Spring {
        id: t
        tier: Theme.springModerate
        epsilon: 0.001
        onValueChanged: list.arrive()
    }
    function lerp(a, b, k) { return a + (b - a) * k; }

    MouseArea {
        anchors.fill: parent
        enabled: menu.open
        onClicked: menu.open = false
    }

    Elevation { target: frame; radius: frame.radius; strength: 0.7 * frame.opacity }
    Item {
        id: frame
        x: menu.lerp(menu.from.x, menu.toX, t.value)
        y: menu.lerp(menu.from.y, menu.toY, t.value)
        width: Math.max(1, menu.lerp(menu.from.width, menu.toW, t.value))
        height: Math.max(1, menu.lerp(menu.from.height, menu.toH, t.value))
        readonly property bool floats: true
        property real radius: menu.lerp(menu.from.height / 2, Theme.r2, Math.min(1, t.value))
        opacity: Math.min(1, t.value * 4)
        clip: true

        GlassCard { anchors.fill: parent; level: "solid"; radius: frame.radius; edgeColor: Theme.menuEdge }

        MouseArea { anchors.fill: parent }

        Item {
            id: inner
            width: menu.toW
            height: menu.toH
            y: frame.height - height
            opacity: Math.max(0, Math.min(1, (t.value - 0.45) / 0.4))

            Item {
                id: head
                width: parent.width
                height: Theme.sp(40)
                Label {
                    x: 14
                    width: Math.max(0, hint.x - x - Theme.s2)
                    elide: Text.ElideRight
                    anchors.verticalCenter: parent.verticalCenter
                    text: menu.query || "Who answers"
                    size: Theme.tBody
                    weight: menu.query ? Theme.wRegular : Theme.wSemibold
                    color: menu.query ? Theme.textPrimary : Theme.textSecondary
                }
                Label {
                    id: hint
                    anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    text: menu.query ? (menu.shown.length ? "" : "No match")
                        : OllamaService.messages.length > 0 ? "Ctrl+↵ new chat" : "Type to filter"
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.menuEdge }
            }

            ListView {
                id: list
                anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: foot.top; margins: 6 }
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                model: menu.shown
                currentIndex: menu.sel
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                cacheBuffer: Theme.sp(4000)
                function arrive() { if (menu.arriving) positionViewAtIndex(currentIndex, ListView.Contain); }
                onContentHeightChanged: Qt.callLater(arrive)
                onMovementStarted: menu.arriving = false

                FluidHighlight {
                    parent: list.contentItem
                    target: menu.open && list.currentItem ? list.currentItem.hit : null
                    ring: menu.keyboard
                    radius: Theme.r1
                }

                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool current: menu.chosen(modelData)
                    readonly property bool able: menu.canPick(modelData)
                    readonly property bool leads: index === 0 || menu.shown[index - 1].section !== modelData.section
                    readonly property Item hit: body
                    width: ListView.view.width
                    height: body.y + body.height

                    Item {
                        id: lead
                        visible: row.leads
                        width: parent.width
                        height: visible ? Theme.sp(28) : 0
                        Label {
                            anchors { left: parent.left; leftMargin: Theme.s3; bottom: parent.bottom; bottomMargin: Theme.s1 }
                            width: Math.max(0, left.x - x - Theme.s2)
                            text: row.modelData.section
                            size: Theme.tSub
                            weight: Theme.wSemibold
                            color: Theme.textSecondary
                            elide: Text.ElideRight
                        }
                        Label {
                            id: left
                            anchors { right: parent.right; rightMargin: Theme.s3; bottom: parent.bottom; bottomMargin: Theme.s1 }
                            text: row.modelData.agent && row.modelData.kind !== "sign-in" ? AssistantAgents.limitLine(row.modelData.agent) : ""
                            size: Theme.tFootnote
                            color: Theme.textTertiary
                        }
                    }
                    Item {
                        id: body
                        Accessible.ignored: true
                        y: lead.height
                        width: parent.width
                        height: details.implicitHeight + Theme.s4

                        Column {
                            id: details
                            anchors { left: parent.left; right: parent.right; margins: Theme.s3; verticalCenter: parent.verticalCenter }
                            spacing: 2
                            Label {
                                id: modelName
                                width: Math.max(0, parent.width - marks.width - Theme.s2)
                                text: row.modelData.name
                                size: Theme.tBody
                                weight: row.able ? Theme.wMedium : Theme.wRegular
                                color: row.able ? Theme.textPrimary : Theme.textSecondary
                                elide: Text.ElideMiddle
                            }
                            Label {
                                width: parent.width
                                visible: text !== ""
                                text: row.modelData.role
                                size: Theme.tSub
                                color: Theme.textSecondary
                                wrapMode: Text.Wrap
                            }
                            Label {
                                width: parent.width
                                visible: text !== ""
                                text: row.modelData.detail
                                size: Theme.tSub
                                color: Theme.textTertiary
                                wrapMode: Text.Wrap
                            }
                        }

                        Row {
                            id: marks
                            anchors { right: parent.right; rightMargin: Theme.s3; top: details.top }
                            spacing: 10
                            Row {
                                visible: row.modelData.loaded
                                spacing: 5
                                anchors.verticalCenter: parent.verticalCenter
                                Rectangle { width: 6; height: 6; radius: 3; color: Theme.green; anchors.verticalCenter: parent.verticalCenter }
                                Label { text: "Loaded"; size: Theme.tFootnote; color: Theme.textTertiary; anchors.verticalCenter: parent.verticalCenter }
                            }
                            Icon {
                                visible: row.modelData.kind === "sign-in"
                                name: "arrow-square-out"
                                size: Theme.sp(Theme.tBody)
                                color: Theme.textTertiary
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Icon {
                                visible: row.current
                                name: "check"
                                style: "bold"
                                size: Theme.sp(Theme.tBody)
                                color: Theme.textPrimary
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            enabled: row.able
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: { menu.arriving = false; menu.keyboard = false; menu.sel = row.index; }
                            onClicked: menu.pick(row.modelData)
                        }
                    }
                    Tip { text: row.modelData.name; shown: modelName.truncated && rowArea.containsMouse }
                    Accessible.role: row.able ? Accessible.MenuItem : Accessible.StaticText
                    Accessible.name: [row.modelData.name, row.modelData.role].filter(x => !!x).join(", ")
                    Accessible.description: row.modelData.section + ". " + (row.modelData.detail || "") + (row.modelData.loaded ? ". Loaded" : "")
                    Accessible.checkable: row.able && row.modelData.kind !== "sign-in"
                    Accessible.checked: row.current
                    Accessible.selected: menu.sel === row.index
                    Accessible.onPressAction: menu.pick(row.modelData)
                }
            }
            Item {
                id: foot
                readonly property var row: menu.shown[menu.sel]
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: goes.implicitHeight + Theme.s3 * 2
                Rectangle { width: parent.width; height: 1; color: Theme.menuEdge }
                Label {
                    id: goes
                    anchors { left: parent.left; right: parent.right; margins: 14; verticalCenter: parent.verticalCenter }
                    text: foot.row ? AssistantAgents.goesLine(foot.row.agent, foot.row.id) : ""
                    size: Theme.tSub
                    color: Theme.textSecondary
                    wrapMode: Text.Wrap
                }
            }
            ScrollFade { flickable: list }
            ScrollHint { flickable: list; inside: true }
        }
    }
}
