import QtQuick
import qs.config
import qs.components
import qs.services

Item {
    id: menu

    property Item anchorItem
    property bool open: false
    readonly property real menuW: Math.min(Theme.sp(390), width - Theme.s4)
    Accessible.role: Accessible.PopupMenu
    Accessible.name: "Models"
    signal closed()

    anchors.fill: parent
    visible: t.value > 0.002 || open
    z: 40

    function toggle() { open = !open; }
    onOpenChanged: {
        query = "";
        if (open) {
            OllamaService.probe();
            from = anchorItem ? anchorItem.mapToItem(menu, 0, 0, anchorItem.width, anchorItem.height) : Qt.rect(20, height - 60, 120, 30);
            sel = Math.max(0, shown.findIndex(m => m.id === OllamaService.model));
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
        return n % 1000 === 0 ? n / 1000 + "k" : String(n);
    }
    function describe(name) {
        const i = OllamaService.modelInfo[name] || {};
        const facts = [];
        if (i.params) facts.push(i.params);
        if (i.sizeGb) facts.push(i.sizeGb + " GB");
        facts.push(tokens(OllamaService.contextFor(name)) + " context requested");
        if (i.contextLength) facts.push(tokens(i.contextLength) + " max");
        return facts.join(" · ");
    }
    readonly property var models: OllamaService.availableModels.map(n => ({
        id: n, role: guidance(n), detail: describe(n), loaded: OllamaService.isLoaded(n) }))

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
        if (!q) return models;
        return models.map(m => ({ m: m, r: Math.min(rank(m.role, q), rank(m.id, q)) }))
            .filter(x => x.r < 9).sort((a, b) => a.r - b.r).map(x => x.m);
    }
    property int sel: 0
    property bool keyboard: false
    onQueryChanged: sel = 0

    function pick(m) {
        if (!m) return;
        OllamaService.model = m.id;
        OllamaService.syncCurrentSession();
        open = false;
    }
    function pickFork(m) {
        if (!m) return;
        OllamaService.forkAt(-1, m.id);
        open = false;
    }

    function key(event) {
        if (!open) return false;
        const k = event.key;
        if (k === Qt.Key_Escape || ((event.modifiers & Qt.ControlModifier) && k === Qt.Key_K)) open = false;
        else if (k === Qt.Key_Down) { keyboard = true; sel = Math.min(shown.length - 1, sel + 1); }
        else if (k === Qt.Key_Up) { keyboard = true; sel = Math.max(0, sel - 1); }
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) pickFork(shown[sel]);
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) pick(shown[sel]);
        else if (k === Qt.Key_Backspace) query = query.slice(0, -1);
        else if (event.text && event.text.length === 1 && event.text >= " " && !(event.modifiers & Qt.ControlModifier)) query += event.text;
        return true;
    }

    property rect from: Qt.rect(0, 0, 120, 30)
    readonly property real toW: menuW
    readonly property real toH: Math.min(height - Theme.s4, Theme.sp(460), head.height + list.contentHeight + 14)
    readonly property real toX: Math.max(8, Math.min(width - toW - 8, from.x))
    readonly property real toY: Math.max(8, from.y - toH - 8)
    Spring { id: t; tier: Theme.springModerate; epsilon: 0.001 }
    function lerp(a, b, k) { return a + (b - a) * k; }

    MouseArea {
        anchors.fill: parent
        enabled: menu.open
        onClicked: menu.open = false
    }

    Item {
        id: frame
        x: menu.lerp(menu.from.x, menu.toX, t.value)
        y: menu.lerp(menu.from.y, menu.toY, t.value)
        width: Math.max(1, menu.lerp(menu.from.width, menu.toW, t.value))
        height: Math.max(1, menu.lerp(menu.from.height, menu.toH, t.value))
        property real radius: menu.lerp(menu.from.height / 2, Theme.r2, Math.min(1, t.value))
        opacity: Math.min(1, t.value * 4)
        clip: true

        GlassCard { anchors.fill: parent; level: "menu"; radius: frame.radius; edgeColor: Theme.menuEdge }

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
                    text: !menu.models.length ? (OllamaService.status === "ready" ? "No local chat models installed" : "Ollama is offline")
                        : menu.query || (OllamaService.availableModels.includes(OllamaService.model) ? "Model" : "Choose a local model")
                    size: Theme.tBody
                    weight: menu.query ? Theme.wRegular : Theme.wSemibold
                    color: menu.query ? Theme.textPrimary : Theme.textSecondary
                }
                Label {
                    id: hint
                    anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    text: !menu.models.length ? "" : menu.query ? (menu.shown.length ? "" : "No match")
                        : OllamaService.messages.length > 0 ? "Ctrl+↵ new chat" : "Type to filter"
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.menuEdge }
            }

            ListView {
                id: list
                anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; margins: 6 }
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                model: menu.shown
                currentIndex: menu.sel
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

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
                    readonly property bool current: modelData.id === OllamaService.model
                    readonly property Item hit: row
                    width: ListView.view.width
                    height: details.implicitHeight + Theme.s4

                    Column {
                        id: details
                        anchors { left: parent.left; right: parent.right; margins: Theme.s3; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Label {
                            id: modelName
                            width: Math.max(0, parent.width - marks.width - Theme.s2)
                            text: row.modelData.id
                            size: Theme.tBody
                            weight: Theme.wMedium
                            elide: Text.ElideMiddle
                        }
                        Label {
                            width: parent.width
                            text: row.modelData.role
                            size: Theme.tSub
                            color: Theme.textSecondary
                            wrapMode: Text.Wrap
                        }
                        Label {
                            width: parent.width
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
                            visible: row.current
                            name: "check"
                            style: "bold"
                            size: 14
                            color: Theme.accent
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: { menu.keyboard = false; menu.sel = row.index; }
                        onClicked: menu.pick(row.modelData)
                    }
                    Tip { text: row.modelData.id; shown: modelName.truncated && rowArea.containsMouse }
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: row.modelData.id + ", " + row.modelData.role
                    Accessible.description: (row.modelData.detail || "") + (row.modelData.loaded ? ". Loaded" : "")
                    Accessible.checkable: true
                    Accessible.checked: row.current
                    Accessible.selected: menu.sel === row.index
                    Accessible.onPressAction: menu.pick(row.modelData)
                }
            }
            ScrollFade { flickable: list }
            ScrollHint { flickable: list; inside: true }
        }
    }
}
