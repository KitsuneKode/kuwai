import QtQuick
import QtQuick.Controls.Basic as Controls
import qs.config
import "request.mjs" as Request
import "readline.mjs" as Readline

FocusScope {
    id: panel
    property string actionId: ""
    property string message: ""
    property string who: ""
    property string prompt: ""
    property string notice: ""
    property bool echo: false
    property bool busy: false
    property bool done: false
    property bool wrong: false
    property bool caps: false
    property bool locked: false
    property int seconds: 0
    property int tries: -1
    property bool changing: false
    property bool changedRequest: false
    property string layoutName: ""
    property bool sharing: false
    property bool ready: true
    property bool showing: true
    property bool details: false
    property bool revealed: false
    property string look: ""
    property int room: Theme.panelMaxH
    readonly property bool filled: field.length > 0
    readonly property bool blocked: changing || busy || done || locked || seconds > 0
    readonly property var request: Request.describe(actionId, message)
    readonly property string question: prompt && !/^password$/i.test(prompt) ? Request.clean(prompt) : who ? "Password for " + Request.clean(who) : "Password"
    readonly property string status: Request.status(busy, done, wrong, tries, locked, seconds, notice)
    readonly property string keyboard: [caps ? "Caps Lock" : "", layoutName].filter(Boolean).join(" · ")
    readonly property string change: changedRequest ? "New request · Check the action" : ""
    readonly property string news: [change, request.title, request.risk, question, status, keyboard, "Escape cancels"].filter(Boolean).join(". ")
    readonly property real inset: Theme.s4 + Theme.s1
    signal submitted(string value)
    signal cancelled()
    signal tucked()
    signal capsPressed()
    implicitWidth: Theme.sp(460)
    implicitHeight: body.implicitHeight + panel.inset * 2 + Theme.s1
    focus: true
    Shortcut {
        sequence: "Esc"
        enabled: panel.showing && panel.activeFocus && !panel.done
        autoRepeat: false
        onActivated: panel.cancelled()
    }
    Connections {
        target: field.Keys
        function onPressed(event) {
            if (event.key === Qt.Key_CapsLock && !event.isAutoRepeat) panel.capsPressed();
            if (panel.changing) event.accepted = true;
            else Readline.handleKey(field, event, { secret: true });
        }
    }
    function reset() {
        field.clear();
        revealed = false;
        details = false;
        unfold.settle();
        if (showing) field.forceActiveFocus();
    }
    function submit() {
        if (!ready || blocked || !filled || !showing) return;
        revealed = false;
        submitted(field.text);
        field.clear();
    }
    function overDetails(item, x, y) {
        const p = scroll.mapFromItem(item, x, y);
        return details && p.x >= 0 && p.y >= 0 && p.x < scroll.width && p.y < scroll.height;
    }
    onShowingChanged: reset()
    onWrongChanged: if (wrong) { field.clear(); revealed = false; if (showing) field.forceActiveFocus(); }
    onSharingChanged: if (sharing) revealed = false
    onDetailsChanged: if (!details) { scroll.contentY = 0; command.deselect(); }
    onNewsChanged: if (showing && (!seconds || !announcedLock)) tell.restart()
    property bool announcedLock: false
    onSecondsChanged: if (!seconds) announcedLock = false
    onChangingChanged: if (changing) reset()
    onActiveFocusChanged: if (!activeFocus) revealed = false
    Timer {
        id: tell
        interval: Theme.settleMs
        onTriggered: if (panel.showing) {
            panel.announcedLock = panel.seconds > 0;
            field.Accessible.announce(panel.news, Accessible.Assertive);
        }
    }
    Component.onCompleted: {
        unfold.settle();
        if (showing) { field.forceActiveFocus(); tell.restart(); }
    }
    Spring {
        id: unfold
        target: panel.details ? Math.max(0, Math.min(Theme.sp(192), panel.room - fixed.height - panel.inset * 2 - Theme.s1 - Theme.s3, command.implicitHeight + Theme.s4) + Theme.s3) : 0
        tier: Theme.springModerate
        epsilon: 0.1
        onTargetChanged: if (Theme.reduceMotion) settle()
    }
    Column {
        id: body
        x: panel.inset
        y: panel.inset
        width: panel.width - panel.inset * 2
        Column {
            id: fixed
            width: parent.width
            Item {
                width: parent.width
                height: Math.max(logo.height, headline.implicitHeight)
                Item {
                    id: logo
                    width: Theme.sp(40)
                    height: width
                    anchors.verticalCenter: parent.verticalCenter
                    PromptIcon {
                        anchors.centerIn: parent
                        name: panel.request.update ? "arrow-circle-up" : "lock-key"
                        size: Theme.sp(34)
                        color: panel.request.update ? Theme.accent : Theme.textSecondary
                    }
                }
                Label {
                    id: headline
                    anchors { left: logo.right; leftMargin: Theme.s3; right: tuckBtn.left; rightMargin: Theme.s1; verticalCenter: parent.verticalCenter }
                    wrapMode: Text.Wrap
                    text: panel.request.title
                    weight: Theme.wSemibold
                    size: Theme.tHeadline
                    Accessible.role: Accessible.Heading
                }
                PromptControl {
                    id: tuckBtn
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    enabled: !panel.done && !panel.busy
                    opacity: enabled ? 1 : 0
                    icon: "caret-up"
                    label: "Hide in notch"
                    onClicked: panel.tucked()
                }
            }
            Label {
                width: parent.width
                visible: text !== ""
                text: panel.change
                size: Theme.tSub
                weight: Theme.wSemibold
                color: Theme.orange
            }
            Item { width: 1; height: Theme.s4 }
            Rectangle {
                width: parent.width
                height: Theme.sp(46)
                radius: Theme.r2
                color: Theme.wash(1)
                border.width: field.activeFocus ? Theme.focusRingW : 1
                border.color: panel.wrong || panel.locked || panel.seconds ? Theme.red : field.activeFocus ? Theme.accent : Theme.edge(3)
                TextInput {
                    id: field
                    anchors { left: parent.left; leftMargin: Theme.s4; right: capsLabel.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    height: parent.height
                    verticalAlignment: TextInput.AlignVCenter
                    readOnly: !panel.showing || panel.blocked
                    echoMode: panel.echo ? TextInput.Normal : TextInput.Password
                    cursorVisible: panel.echo && activeFocus
                    selectionColor: panel.echo ? Theme.accent : "transparent"
                    selectedTextColor: color
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhHiddenText | Qt.ImhNoAutoUppercase
                    font.family: Theme.fontText
                    font.pixelSize: Theme.sp(Theme.tCallout)
                    color: panel.echo ? Theme.textPrimary : "transparent"
                    clip: true
                    focus: true
                    activeFocusOnTab: true
                    selectByMouse: true
                    passwordMaskDelay: 0
                    Accessible.role: Accessible.EditableText
                    Accessible.passwordEdit: !panel.echo
                    Accessible.name: panel.question
                    Accessible.readOnly: readOnly
                    Accessible.description: panel.news
                    onAccepted: panel.submit()
                    onTextEdited: {
                        if (!inputMethodComposing && /[\r\n\u2028\u2029]/.test(text)) {
                            const end = text.slice(0, cursorPosition).replace(/[\r\n\u2028\u2029]/g, "").length;
                            text = text.replace(/[\r\n\u2028\u2029]/g, "");
                            cursorPosition = end;
                        }
                        if (!Theme.reduceMotion && !panel.revealed) pulse.restart();
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        visible: !panel.filled
                        text: panel.question
                        size: Theme.tBody
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                    }
                    Label {
                        id: mask
                        visible: panel.filled && !panel.echo
                        anchors.verticalCenter: parent.verticalCenter
                        x: Math.min(0, field.width - implicitWidth)
                        size: Theme.tCallout
                        text: panel.revealed && !panel.sharing ? field.text : "● ● ● ● ●"
                        Accessible.ignored: true
                        Rectangle {
                            anchors.fill: parent
                            z: -1
                            radius: Theme.r1
                            visible: field.selectionStart !== field.selectionEnd
                            color: Theme.wash(4)
                        }
                        SequentialAnimation {
                            id: pulse
                            NumberAnimation { target: mask; property: "opacity"; to: 0.55; duration: Theme.hoverMs }
                            NumberAnimation { target: mask; property: "opacity"; to: 1; duration: Theme.colorMs }
                        }
                    }
                }
                Label {
                    id: capsLabel
                    anchors { right: reveal.left; verticalCenter: parent.verticalCenter }
                    width: Math.min(implicitWidth, parent.width * 0.4)
                    text: panel.keyboard
                    elide: Text.ElideRight
                    size: Theme.tFootnote
                    weight: Theme.wSemibold
                    color: Theme.orange
                }
                PromptControl {
                    id: reveal
                    anchors { right: parent.right; rightMargin: Theme.s1; verticalCenter: parent.verticalCenter }
                    visible: !panel.echo && !panel.sharing
                    enabled: !panel.blocked
                    label: panel.revealed ? "Hide password" : "Show password"
                    icon: panel.revealed ? "eye-slash" : "eye"
                    onClicked: { panel.revealed = !panel.revealed; field.forceActiveFocus(); }
                }
            }
            Label {
                width: parent.width
                visible: text !== ""
                topPadding: Theme.s2
                text: panel.request.risk
                size: Theme.tSub
                color: Theme.textSecondary
                wrapMode: Text.Wrap
            }
            Label {
                width: parent.width
                height: Theme.sp(32)
                verticalAlignment: Text.AlignVCenter
                text: panel.status || (panel.sharing ? "Password hidden during screen sharing" : "")
                size: Theme.tSub
                weight: Theme.wMedium
                color: panel.done ? Theme.green : panel.busy ? Theme.textSecondary : panel.wrong || panel.locked || panel.seconds ? Theme.redText : panel.tries === 1 ? Theme.orange : Theme.textSecondary
                elide: Text.ElideRight
            }
            Item {
                width: parent.width
                height: Theme.sp(40)
                PromptControl {
                    id: disclose
                    caption: true
                    icon: panel.details ? "caret-down" : "caret-right"
                    label: panel.details ? "Hide details" : "Show details"
                    Accessible.expanded: panel.details
                    onClicked: panel.details = !panel.details
                }
                Row {
                    anchors.right: parent.right
                    spacing: Theme.s2
                    RaisedButton {
                        height: Theme.sp(38)
                        width: Theme.sp(92)
                        kind: "secondary"
                        text: "Cancel"
                        enabled: !panel.done
                        onClicked: panel.cancelled()
                    }
                    RaisedButton {
                        height: Theme.sp(38)
                        width: Theme.sp(116)
                        enabled: panel.filled && panel.ready && !panel.blocked
                        text: panel.request.verb
                        hot: panel.look === "hover"
                        held: panel.look === "press"
                        ringed: panel.look === "focus"
                        onClicked: panel.submit()
                    }
                }
            }
        }
        Item {
            width: parent.width
            height: Math.max(0, unfold.value)
            visible: height > 0
            clip: true
            Rectangle {
                anchors.fill: parent
                anchors.topMargin: Theme.s3
                color: Theme.wash(1)
                radius: Theme.r2
                Flickable {
                    id: scroll
                    anchors.fill: parent
                    anchors.margins: Theme.s2
                    contentWidth: width
                    contentHeight: command.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Controls.ScrollBar.vertical: Controls.ScrollBar { policy: scroll.contentHeight > scroll.height ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff }
                    TextEdit {
                        id: command
                        width: scroll.width - Theme.s3
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sp(Theme.tFootnote)
                        color: Theme.textSecondary
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        readOnly: true
                        selectByMouse: true
                        activeFocusOnTab: panel.details
                        text: panel.details ? Request.details(panel.actionId, panel.message) : ""
                        Accessible.name: "Request details"
                        function move(to) {
                            scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, to));
                        }
                        Shortcut { sequence: "Home"; enabled: command.activeFocus; onActivated: command.move(0) }
                        Shortcut { sequence: "End"; enabled: command.activeFocus; onActivated: command.move(scroll.contentHeight) }
                        Shortcut { sequence: "PgDown"; enabled: command.activeFocus; onActivated: command.move(scroll.contentY + scroll.height) }
                        Shortcut { sequence: "PgUp"; enabled: command.activeFocus; onActivated: command.move(scroll.contentY - scroll.height) }
                        Shortcut { sequence: "Down"; enabled: command.activeFocus; onActivated: command.move(scroll.contentY + Theme.sp(Theme.tTitle3)) }
                        Shortcut { sequence: "Up"; enabled: command.activeFocus; onActivated: command.move(scroll.contentY - Theme.sp(Theme.tTitle3)) }
                    }
                }
                FocusRing { focusOf: command; gap: -Theme.s1 }
            }
        }
    }
}
