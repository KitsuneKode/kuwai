import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Polkit
import qs.config
import qs.components

ShellRoot {
    id: root
    readonly property string runtime: (Quickshell.env("XDG_RUNTIME_DIR") || (Quickshell.env("HOME") + "/.cache/kuwai/runtime")).replace(/\/+$/, "")

    PolkitAgent {
        id: agent
        onAuthenticationRequestStarted: root.begin()
        onIsActiveChanged: if (!isActive && !root.succeeded) root.finish()
        onFlowChanged: if (flow && !root.open && !hold.running) root.begin()
    }
    readonly property var flow: agent.flow

    property bool open: false
    property bool tucked: false
    property string screenName: ""
    property string message: ""
    property string actionId: ""
    property string who: ""
    property string promptText: ""
    property bool echo: false
    property bool busy: false
    property bool wrong: false
    property bool succeeded: false
    property bool switching: false
    property bool caps: false
    property bool sessionLocked: false
    property real openedAt: 0
    property real lastSummonTs: 0
    readonly property string me: Quickshell.env("USER") || ""
    readonly property bool meValid: /^[a-z_][a-z0-9_-]*[$]?$/i.test(me)
    readonly property string hyprSig: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || ""

    FileView {
        id: lockFlag
        path: root.hyprSig ? root.runtime + "/kuwai/locked-" + root.hyprSig : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.sessionLocked = true
        onLoadFailed: root.sessionLocked = false
    }

    function begin() {
        const f = agent.flow;
        used = true;
        tucked = false;
        openedAt = Date.now();
        succeeded = false; wrong = false; busy = false;
        message = f ? (f.message || "") : "";
        actionId = f ? (f.actionId || "") : "";
        Theme.reloadColors();
        selectMe();
        syncPrompt();
        if (root.meValid) faillock.running = true;
        capsProbe.running = true;
        where.running = true;
    }
    function syncPending() {
        if (!authCtl.running) return;
        const payload = open
            ? { pending: describe(actionId), screen: screenName, pid: myPid, state: tucked ? "tucked" : "open" }
            : { pending: "", screen: "", pid: myPid, state: "" };
        authCtl.write(JSON.stringify(payload) + "\n");
    }
    function tuck() {
        if (!open || tucked || succeeded || busy) return;
        tucked = true;
        syncPending();
    }
    function finish() {
        open = false;
        tucked = false;
        busy = false;
        syncPending();
        Qt.callLater(() => { if (agent.flow && !agent.flow.isCompleted && !root.open) root.begin(); });
    }
    readonly property string ctlBin: Theme.pinnedRoot
        ? "/usr/local/share/kuwai/shell-auth/kuwai-auth-ctl"
        : Quickshell.shellDir + "/../bin/kuwai-auth-ctl"
    property string myPid: ""
    property int ctlBackoffMs: 1000
    Timer {
        id: authCtlRestart
        interval: root.ctlBackoffMs
        onTriggered: authCtl.running = root.uiWarm
    }
    Process {
        id: authCtl
        stdinEnabled: true
        command: ["setpriv", "--pdeathsig", "TERM", "--", root.ctlBin, "serve"]
        onStarted: { root.ctlBackoffMs = 1000; root.syncPending(); }
        onExited: {
            if (!root.uiWarm) return;
            authCtlRestart.interval = root.ctlBackoffMs;
            root.ctlBackoffMs = Math.min(15000, root.ctlBackoffMs * 2);
            authCtlRestart.restart();
        }
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                let ev;
                try { ev = JSON.parse(line); } catch (e) { return; }
                if (!ev || typeof ev !== "object") return;
                if (ev.event === "ready" && ev.pid) {
                    root.myPid = String(ev.pid);
                    root.syncPending();
                    return;
                }
                if (ev.event === "summon") {
                    const n = String(ev.screen || "").trim();
                    const ts = Number(ev.ts || 0);
                    const fresh = Number.isFinite(ts) && ts > 0 && ts >= root.openedAt && ts > root.lastSummonTs;
                    if (root.open && !root.sessionLocked && fresh && n && Quickshell.screens.some(s => s.name === n) && (root.tucked || n !== root.screenName)) {
                        root.lastSummonTs = ts;
                        root.screenName = n;
                        root.tucked = false;
                        Theme.reloadColors();
                        root.syncPending();
                    }
                }
            }
        }
    }
    property bool uiWarm: false
    onUiWarmChanged: authCtl.running = uiWarm
    property bool used: false
    Timer {
        interval: 20000
        running: root.used && root.sessionLocked && !root.flow && !root.uiWarm
        onTriggered: Qt.exit(9)
    }
    Timer { id: uiCool; interval: 600; onTriggered: root.uiWarm = root.open || root.tucked }
    onOpenChanged: {
        if (open) { uiWarm = true; uiCool.stop(); } else uiCool.restart();
        syncPending();
    }
    onTuckedChanged: {
        if (tucked) { uiWarm = true; uiCool.stop(); } else if (!open) uiCool.restart();
    }
    function syncPrompt() {
        const f = agent.flow;
        if (!f) return;
        const id = f.selectedIdentity;
        who = id && id.string ? id.string : me;
        promptText = (f.inputPrompt || "").replace(/[\s:]+$/, "");
        echo = !!f.responseVisible;
    }
    function selectMe() {
        const f = agent.flow;
        if (!f || !f.identities || f.identities.length < 2 || !me) return;
        for (let i = 0; i < f.identities.length; i++) {
            const id = f.identities[i];
            if (id && !id.isGroup && id.string === me) {
                if (id !== f.selectedIdentity) { switching = true; f.selectedIdentity = id; switching = false; }
                return;
            }
        }
    }
    function submit(value) {
        const f = agent.flow;
        if (!f || !f.isResponseRequired || !value || busy || lockLeft > 0 || lockedPermanent) return false;
        busy = true;
        wrong = false;
        f.submit(value);
        return true;
    }
    function cancel() {
        const f = agent.flow;
        if (f && !f.isCompleted) f.cancelAuthenticationRequest();
        finish();
    }
    Connections {
        target: root.flow
        ignoreUnknownSignals: true
        function onAuthenticationFailed() {
            if (root.switching) return;
            root.wrong = true;
            root.busy = false;
            if (root.meValid) faillock.running = true;
        }
        function onAuthenticationSucceeded() {
            root.succeeded = true;
            root.busy = false;
            hold.restart();
        }
        function onAuthenticationRequestCancelled() { root.finish(); }
        function onIsResponseRequiredChanged() { root.syncPrompt(); if (root.flow && root.flow.isResponseRequired) root.busy = false; }
        function onInputPromptChanged() { root.syncPrompt(); }
        function onResponseVisibleChanged() { root.syncPrompt(); }
        function onSelectedIdentityChanged() { root.syncPrompt(); }
    }
    Timer { id: hold; interval: 520; onTriggered: root.finish() }

    Timer {
        interval: 6000; running: true
        onTriggered: if (!agent.isRegistered) { console.warn("kuwai-auth: another polkit agent owns this session"); Qt.exit(3); }
    }

    Process {
        id: where
        command: ["hyprctl", "repl", "return kuwai.where()"]
        stdout: StdioCollector {
            onStreamFinished: {
                let name = "";
                try { const w = JSON.parse(text.trim().split("\n").pop()); name = w.looking || w.focused || ""; } catch (e) {}
                if (!Quickshell.screens.some(s => s.name === name))
                    name = Quickshell.screens.length ? Quickshell.screens[0].name : "";
                root.screenName = name;
                root.open = !!agent.flow;
            }
        }
    }
    Process {
        id: capsProbe
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.caps = JSON.parse(text).keyboards.some(k => k.main && k.capsLock); } catch (e) {}
            }
        }
    }

    property int deny: 3
    property int failInterval: 900
    property int unlockTime: 600
    property int fails: 0
    property real lockedUntil: 0
    property bool lockedPermanent: false
    property real now: Date.now()
    readonly property int left: Math.max(0, deny - fails)
    readonly property int lockLeft: Math.max(0, Math.ceil((lockedUntil - now) / 1000))
    Timer { interval: 1000; repeat: true; running: root.open && root.lockedUntil > root.now; onTriggered: root.now = Date.now() }
    FileView {
        path: "/etc/security/faillock.conf"
        printErrors: false
        onLoaded: {
            const get = k => { const m = text().match(new RegExp("^\\s*" + k + "\\s*=\\s*(\\d+)", "m")); return m ? parseInt(m[1]) : -1; };
            if (get("deny") > 0) root.deny = get("deny");
            if (get("fail_interval") > 0) root.failInterval = get("fail_interval");
            if (get("unlock_time") >= 0) root.unlockTime = get("unlock_time");
        }
    }
    Process {
        id: faillock
        command: ["faillock", "--user", root.me]
        stdout: StdioCollector {
            onStreamFinished: {
                const t = Date.now();
                let n = 0, last = 0;
                for (const l of text.split("\n")) {
                    const m = l.match(/^\s*(\d{4})-(\d\d)-(\d\d)\s+(\d\d):(\d\d):(\d\d)\s+\S+(?:\s+\S+)?\s+V\s*$/);
                    if (!m) continue;
                    const at = new Date(parseInt(m[1]), parseInt(m[2]) - 1, parseInt(m[3]), parseInt(m[4]), parseInt(m[5]), parseInt(m[6])).getTime();
                    if (t - at <= root.failInterval * 1000) { n++; last = Math.max(last, at); }
                }
                root.now = t;
                root.fails = n;
                root.lockedPermanent = n >= root.deny && root.unlockTime === 0;
                root.lockedUntil = n >= root.deny && root.unlockTime > 0 ? last + root.unlockTime * 1000 : 0;
            }
        }
    }

    property var shapes: ({})
    FileView {
        path: root.runtime + "/kuwai/island.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.shapes = JSON.parse(text()).screens || {}; } catch (e) {} }
    }

    function describe(id) {
        const m = {
            "org.kuwai.update.upgrade": "Install updates",
            "org.kuwai.update.pacnew": "Replace config files",
            "org.kuwai.update.repo": "Add a package repository",
            "org.kuwai.update.cache": "Clean the package cache",
            "org.kuwai.update.undo": "Undo the last update",
            "org.freedesktop.policykit.exec": "Run as administrator",
            "org.freedesktop.packagekit.package-install": "Install software",
            "org.freedesktop.packagekit.system-update": "Update the system",
            "org.freedesktop.udisks2.filesystem-mount-system": "Mount a drive",
            "org.freedesktop.udisks2.encrypted-unlock-system": "Unlock an encrypted drive",
            "org.freedesktop.NetworkManager.settings.modify.system": "Change network settings",
            "org.freedesktop.login1.reboot-multiple-sessions": "Restart while others are signed in",
            "org.freedesktop.login1.power-off-multiple-sessions": "Shut down while others are signed in",
            "org.freedesktop.systemd1.manage-units": "Manage a system service",
            "org.freedesktop.timedate1.set-time": "Change the date and time",
            "org.freedesktop.hostname1.set-hostname": "Rename this computer"
        };
        if (id === "org.freedesktop.policykit.exec") {
            const m = /^Authentication is needed to run `\/usr\/local\/lib\/kuwai\/kuwai-update-root ((?:[^\s'`";|&<>\\]+(?:\s+[^\s'`";|&<>\\]+)*))' as the super user$/.exec(root.message);
            if (!m) return "Run a command as administrator";
            const tokens = m[1].trim().split(/\s+/);
            const okToken = tok => /^(?:upgrade(?:=\d{1,4}:[0-9a-f]{64})?|steady=\d{4}\/\d{2}\/\d{2}|(?:hold|security|deps|install|aurdeps|add|remove)(?:=[a-z0-9@._+,-]+)?|repo=[a-z0-9][a-z0-9_-]{0,39}|server=https:\/\/[A-Za-z0-9.-]+(?::[0-9]{1,5})?(?:\/(?:[A-Za-z0-9._~%+-]|\$repo|\$arch)*)*|key=[0-9A-F]{40}|clean-cache(?:=[0-5])?|pacnew|undo=\d{1,4}:[0-9a-f]{64}|fetch=\d{1,4})$/.test(tok);
            if (!tokens.length || !tokens.every(okToken)) return "Run a command as administrator";
            const kinds = tokens.map(tok => tok.split("=")[0]);
            return kinds.some(o => o === "upgrade" || o === "install" || o === "deps" || o === "aurdeps" || o === "add" || o === "remove" || o === "repo") ? "Install updates"
                : kinds.indexOf("undo") >= 0 ? "Undo the last update" : kinds.indexOf("pacnew") >= 0 ? "Replace config files" : "Clean the package cache";
        }
        return m[id] || "Administrator access";
    }
    property string facePng: ""
    readonly property string faceOut: root.runtime + "/kuwai/face.png"
    Process {
        running: true
        command: ["sh", "-c", 'f="$HOME/.face"; o="$1"; [ -r "$f" ] || exit 1; [ "$o" -nt "$f" ] && { echo ok; exit; }; m="$o.mask.png"; magick -size 132x132 xc:none -fill white -draw "circle 66,66 66,0" "png:$m" && magick "$f[0]" -resize 132x132^ -gravity center -extent 132x132 "$m" -compose DstIn -composite "png:$o"; rm -f "$m"; [ -s "$o" ] && echo ok', "face", root.faceOut]
        stdout: StdioCollector { onStreamFinished: if (text.trim() === "ok") root.facePng = root.faceOut }
    }
    function mmss(s) { return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0"); }
    function onAccent(c) { return Theme.contrastInk(c); }

    LazyLoader {
        active: root.uiWarm
        Variants {
            model: Quickshell.screens
            PanelWindow {
            id: win
            required property ShellScreen modelData
            screen: modelData
            readonly property bool here: root.open && !root.tucked && !root.sessionLocked && root.screenName === modelData.name
            readonly property var rest: root.shapes[modelData.name] || ({ w: 210, h: 34, top: 6, notch: false })
            visible: here || g.value > 0.002
            color: "transparent"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "kuwai-auth"
            WlrLayershell.keyboardFocus: here ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            mask: Region { item: win.here ? backdrop : null }

            property real pullY: 0
            property bool swiping: false
            property real wheelSum: 0
            Behavior on pullY { enabled: !win.swiping && !wheelSnap.running; NumberAnimation { duration: Theme.settleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Timer {
                id: wheelSnap
                interval: 80
                onTriggered: {
                    if (win.pullY >= Theme.swipeThreshold) root.tuck();
                    win.pullY = 0;
                    win.wheelSum = 0;
                }
            }
            onHereChanged: {
                field.text = "";
                pullY = 0;
                swiping = false;
                wheelSum = 0;
                wheelSnap.stop();
                if (here) field.forceActiveFocus();
            }

            Spring {
                id: g
                tier: win.here ? (Theme.reduceMotion ? Theme.springFast : ({ stiffness: 300, damping: 34.6 }))
                               : (Theme.reduceMotion ? Theme.springFast : ({ stiffness: 380, damping: 39 }))
                epsilon: 0.001
                target: win.here ? 1 : 0
            }
            readonly property real p: Math.max(0, Math.min(1.08, g.value))
            readonly property real dragK: Math.max(0, Math.min(1, win.pullY / Math.max(1, card.fullH - win.rest.h)))

            Rectangle {
                id: backdrop
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.36 * Math.min(1, win.p) * (1 - win.dragK * 0.7))
                MouseArea {
                    anchors.fill: parent
                    enabled: win.here
                    onClicked: root.tuck()
                }
                Accessible.role: Accessible.Button
                Accessible.name: "Hide password prompt to notch"
                Accessible.onPressAction: root.tuck()
            }

            Repeater {
                model: 8
                Rectangle {
                    required property int index
                    readonly property real spread: 2 + index * index * 0.9
                    x: card.x - spread + shake.x; y: card.y - spread + 3 + index * 2.2
                    width: card.width + spread * 2; height: card.height + spread * 2
                    radius: card.radius + spread
                    color: Qt.rgba(0, 0, 0, 0.085 * Math.exp(-index * 0.42) * Math.min(1, win.p) * card.opacity)
                }
            }

            NotchShape {
                visible: win.rest.notch && card.opacity > 0.01
                x: card.x - ear + shake.x
                y: card.y
                w: card.width; h: card.height
                ear: 9 + 5 * Math.min(1, win.p)
                radius: Theme.rNotch + 16 * Math.min(1, win.p)
                fill: Theme.notchFill
                expand: Math.min(1, win.p)
                capH: win.rest.h
                opacity: card.opacity
            }

            Item {
                id: card
                readonly property real fullW: Math.min(win.width - Theme.s6 * 2, Theme.sp(432))
                readonly property real fullH: content.implicitHeight + Theme.s5 * 2 + Theme.s2
                width: win.rest.w + (fullW - win.rest.w) * win.p
                height: Math.max(win.rest.h, win.rest.h + (fullH - win.rest.h) * win.p - win.pullY)
                x: Math.round((win.width - width) / 2)
                y: win.rest.top
                readonly property real radius: Math.min(height / 2, win.rest.h / 2 + (30 - win.rest.h / 2) * Math.min(1, win.p))
                opacity: Math.min(1, win.p * 5)
                transform: Translate { id: shake; x: 0 }
                clip: win.p < 0.98 || win.pullY > 0.5

                GlassCard {
                    visible: !win.rest.notch
                    anchors.fill: parent
                    radius: card.radius
                    tint: Theme.glassIsland
                }

                MouseArea {
                    id: authWheel
                    anchors.fill: parent
                    z: 40
                    enabled: win.here
                    acceptedButtons: Qt.NoButton
                    hoverEnabled: false
                    onWheel: wheel => {
                        const devType = wheel.device ? wheel.device.type : 0;
                        const phased = wheel.phase !== Qt.NoScrollPhase;
                        const touch = devType === PointerDevice.TouchPad || phased || ((wheel.pixelDelta.y !== 0 || wheel.pixelDelta.x !== 0) && wheel.angleDelta.y === 0 && wheel.angleDelta.x === 0);
                        if (!touch) { wheel.accepted = false; return; }
                        const raw = phased ? (wheel.pixelDelta.y || 0) : (wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y : (wheel.angleDelta.y || 0) / 3);
                        const up = (wheel.inverted || Theme.trackpadNatural ? -1 : 1) * raw;
                        if (up === 0) { wheel.accepted = win.wheelSum > 0; return; }
                        if (win.wheelSum === 0 && msgFlick.contentHeight > msgFlick.height + 1 && !msgFlick.atYEnd) {
                            const mp = msgFlick.mapFromItem(authWheel, wheel.x, wheel.y);
                            if (mp.x >= 0 && mp.y >= 0 && mp.x <= msgFlick.width && mp.y <= msgFlick.height) { wheel.accepted = false; return; }
                        }
                        if (up > 0 || win.wheelSum > 0) {
                            const next = Math.max(0, win.wheelSum + up);
                            win.wheelSum = next;
                            if (next > 0) {
                                wheel.accepted = true;
                                win.pullY = Math.min(next, Math.max(0, card.fullH - win.rest.h));
                                wheelSnap.restart();
                            } else {
                                wheel.accepted = false;
                                wheelSnap.stop();
                                win.pullY = 0;
                            }
                        } else {
                            wheel.accepted = false;
                        }
                    }
                }
                Item {
                    anchors.fill: parent
                    z: -1
                    DragHandler {
                        enabled: win.here
                        target: null
                        xAxis.enabled: false
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen
                        onActiveChanged: {
                            win.swiping = active;
                            if (!active) {
                                if (win.pullY >= Theme.swipeThreshold) root.tuck();
                                win.pullY = 0;
                            }
                        }
                        onTranslationChanged: if (active) {
                            const up = -translation.y;
                            win.pullY = up > 0 ? Math.min(up, Math.max(0, card.fullH - win.rest.h)) : 0;
                        }
                    }
                }
                Item {
                    id: tuckGrabber
                    z: 50
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height - height
                    width: 112; height: 18
                    visible: win.here && win.p > 0.7
                    DragHandler {
                        enabled: win.here
                        target: null
                        xAxis.enabled: false
                        dragThreshold: 4
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen
                        onActiveChanged: {
                            win.swiping = active;
                            if (!active) {
                                if (win.pullY >= Theme.swipeThreshold) root.tuck();
                                win.pullY = 0;
                            }
                        }
                        onTranslationChanged: if (active) {
                            const up = -translation.y;
                            win.pullY = up > 0 ? Math.min(up, Math.max(0, card.fullH - win.rest.h)) : 0;
                        }
                    }
                    HoverHandler { id: grabHover }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height - height - Theme.s1 - 2
                        width: Theme.sp(32); height: Theme.s1 - 1; radius: height / 2
                        color: grabHover.hovered ? Theme.edge(4) : Theme.edge(2)
                        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    }
                }

                SequentialAnimation {
                    id: shaker
                    NumberAnimation { target: shake; property: "x"; to: -10; duration: Theme.shakeStepMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                    NumberAnimation { target: shake; property: "x"; to: 9; duration: Theme.shakeStepMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                    NumberAnimation { target: shake; property: "x"; to: -6; duration: Theme.shakeStepMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                    NumberAnimation { target: shake; property: "x"; to: 3; duration: Theme.shakeStepMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                    NumberAnimation { target: shake; property: "x"; to: 0; duration: Theme.shakeStepMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                }
                Connections {
                    target: root
                    function onWrongChanged() {
                        if (!root.wrong || !win.here) return;
                        field.text = "";
                        if (!Theme.reduceMotion) shaker.restart();
                        field.forceActiveFocus();
                    }
                }

                Column {
                    id: content
                    Keys.onEscapePressed: root.cancel()
                    x: Theme.s5; y: Theme.s5
                    width: card.fullW - Theme.s5 * 2
                    spacing: 0
                    opacity: (win.here ? Math.max(0, Math.min(1, (win.p - 0.55) / 0.4))
                                       : Math.max(0, Math.min(1, (win.p - 0.7) / 0.3))) * (1 - win.dragK * 0.75)
                    transform: Translate { y: (1 - content.opacity) * 6 - Math.min(10, win.pullY * 0.14) }

                    Row {
                        width: parent.width
                        spacing: Theme.s3 + Theme.s1 / 2
                        Item {
                            id: avatarSlot
                            width: Theme.sp(44); height: width
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: Theme.wash(2)
                                Image {
                                    id: face
                                    anchors.fill: parent
                                    source: root.facePng ? "file://" + root.facePng : ""
                                    sourceSize: Qt.size(88, 88)
                                    asynchronous: true
                                    cache: false
                                }
                                Text {
                                    textFormat: Text.PlainText
                                    visible: face.status !== Image.Ready
                                    anchors.centerIn: parent
                                    text: (root.who || "?").charAt(0).toUpperCase()
                                    font.family: Theme.fontRounded; font.pixelSize: Theme.sp(Theme.tTitle3); font.weight: Theme.wSemibold
                                    color: Theme.textPrimary
                                }
                            }
                            Rectangle {
                                anchors { right: parent.right; bottom: parent.bottom; rightMargin: -3; bottomMargin: -3 }
                                width: Theme.sp(20); height: width; radius: width / 2
                                color: Theme.surfaceDark
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: Theme.sp(16); height: width; radius: width / 2
                                    color: root.succeeded ? Theme.green : Theme.accent
                                    Behavior on color { ColorAnimation { duration: Theme.uiMs } }
                                    Text {
                                        textFormat: Text.PlainText
                                        anchors.centerIn: parent
                                        text: root.succeeded ? "\u{f012c}" : "\u{f033e}"
                                        font.family: Theme.fontGlyph; font.pixelSize: Theme.sp(Theme.tCaption)
                                        color: root.succeeded ? Theme.surfaceDark : root.onAccent(Theme.accent)
                                    }
                                }
                            }
                        }
                        Column {
                            width: parent.width - avatarSlot.width - (tuckBtn.visible ? tuckBtn.width + (Theme.s3 + Theme.s1 / 2) * 2 : (Theme.s3 + Theme.s1 / 2))
                            spacing: 3
                            anchors.verticalCenter: parent.verticalCenter
                            Label {
                                width: parent.width
                                elide: Text.ElideRight
                                text: root.succeeded ? "Done" : root.describe(root.actionId)
                                size: Theme.tHeadline; weight: Theme.wSemibold
                            }
                            Flickable {
                                id: msgFlick
                                width: parent.width
                                height: Math.min(contentHeight, Theme.sp(120))
                                contentHeight: whole.implicitHeight
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                Label {
                                    id: whole
                                    width: parent.width
                                    wrapMode: Text.WrapAnywhere
                                    text: root.message.replace(/[\u202A-\u202E\u2066-\u2069\u200E\u200F]/g, "")
                                    size: Theme.tFootnote; color: Theme.textSecondary
                                }
                            }
                        }
                        Rectangle {
                            id: tuckBtn
                            width: Theme.sp(28); height: width; radius: width / 2
                            anchors.top: parent.top
                            visible: !root.succeeded && !root.busy
                            activeFocusOnTab: visible
                            color: tuckArea.containsMouse ? Theme.pillHover : Theme.wash(2)
                            border.width: 1; border.color: Theme.edge(1)
                            scale: tuckArea.pressed ? Theme.pressScaleSmall : 1
                            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                            Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
                            Behavior on scale { NumberAnimation { duration: tuckArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                            Keys.onReturnPressed: root.tuck()
                            Keys.onEnterPressed: root.tuck()
                            Keys.onSpacePressed: root.tuck()
                            Text {
                                textFormat: Text.PlainText
                                anchors.centerIn: parent
                                text: "\u{f0143}"
                                font.family: Theme.fontGlyph; font.pixelSize: Theme.sp(Theme.tBody)
                                color: Theme.textSecondary
                            }
                            MouseArea {
                                id: tuckArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.tuck()
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: "Hide to notch"
                            Accessible.description: "Keeps the password request waiting in the island so you can pull it back later"
                            Accessible.onPressAction: root.tuck()
                            FocusRing {}
                        }
                    }

                    Item { width: 1; height: Theme.s4 + Theme.s1 / 2 }

                    Rectangle {
                        id: box
                        width: parent.width; height: Theme.sp(44); radius: height / 2
                        color: field.activeFocus ? Theme.wash(2) : Theme.wash(1)
                        border.width: 1
                        border.color: root.wrong ? Qt.alpha(Theme.red, 0.7)
                                    : field.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.75)
                                    : Theme.edge(1)
                        Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
                        opacity: root.lockLeft > 0 ? 0.5 : 1

                        Text {
                            id: keyGlyph
                            anchors { left: parent.left; leftMargin: Theme.s4; verticalCenter: parent.verticalCenter }
                            text: "\u{f0306}"
                            font.family: Theme.fontGlyph; font.pixelSize: Theme.sp(Theme.tCallout)
                            color: Theme.textTertiary
                        }
                        TextInput {
                            id: field
                            anchors { left: keyGlyph.right; leftMargin: Theme.s2 + Theme.s1 / 2; right: capsTag.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                            height: parent.height
                            verticalAlignment: TextInput.AlignVCenter
                            readOnly: root.busy || root.succeeded || root.lockLeft > 0 || root.lockedPermanent
                            echoMode: root.echo ? TextInput.Normal : TextInput.NoEcho
                            Accessible.role: Accessible.EditableText
                            Accessible.passwordEdit: !root.echo
                            Accessible.name: root.promptText || "Password"
                            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhHiddenText | Qt.ImhNoAutoUppercase
                            font.family: Theme.fontText
                            font.pixelSize: Theme.sp(Theme.tCallout)
                            onTextChanged: if (!root.echo && text.length) keyPulse.hit()
                            color: Theme.textPrimary
                            selectByMouse: false
                            focus: true
                            Keys.onReturnPressed: win.submit()
                            Keys.onEnterPressed: win.submit()
                            Keys.onEscapePressed: root.cancel()
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_CapsLock) { root.caps = !root.caps; capsProbe.running = true; }
                            }
                            Row {
                                visible: !root.echo && !!field.text
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.s1 + Theme.s1 / 2
                                Repeater {
                                    model: 5
                                    Rectangle {
                                        id: dot
                                        required property int index
                                        width: Theme.sp(7); height: width; radius: width / 2
                                        color: Theme.textPrimary
                                        opacity: 0.55
                                        SequentialAnimation {
                                            id: wave
                                            PauseAnimation { duration: dot.index * Theme.dotWaveMs }
                                            ParallelAnimation {
                                                NumberAnimation { target: dot; property: "opacity"; to: 1; duration: Theme.pulseFastMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                                                NumberAnimation { target: dot; property: "scale"; to: 1.25; duration: Theme.pulseFastMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                                            }
                                            ParallelAnimation {
                                                NumberAnimation { target: dot; property: "opacity"; to: 0.55; duration: Theme.pulseFadeMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                                                NumberAnimation { target: dot; property: "scale"; to: 1; duration: Theme.pulseFadeMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                                            }
                                        }
                                        Connections { target: keyPulse; function onHit() { if (!Theme.reduceMotion) wave.restart(); } }
                                    }
                                }
                            }
                            QtObject { id: keyPulse; signal hit() }
                            Label {
                                visible: !field.text
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.lockLeft > 0 ? "Locked" : (root.promptText && !/^password$/i.test(root.promptText) ? root.promptText : "Password for " + root.who)
                                size: Theme.tBody; color: Theme.textTertiary
                            }
                        }
                        Rectangle {
                            id: capsTag
                            anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                            width: root.caps ? capsRow.implicitWidth + Theme.s4 : 0
                            height: Theme.sp(28); radius: height / 2
                            visible: width > 0
                            color: Qt.alpha(Theme.orange, 0.16)
                            clip: true
                            Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.uiMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                            Row {
                                id: capsRow
                                anchors.centerIn: parent
                                spacing: Theme.s1
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "\u{f0632}"; font.family: Theme.fontGlyph; font.pixelSize: Theme.sp(Theme.tFootnote); color: Theme.orange }
                                Label { anchors.verticalCenter: parent.verticalCenter; text: "Caps Lock"; size: Theme.tCaption; weight: Theme.wMedium; color: Theme.orange }
                            }
                        }
                        Rectangle {
                            visible: root.busy
                            anchors { bottom: parent.bottom; bottomMargin: 1 }
                            height: 2; radius: 1
                            width: parent.width * 0.28
                            color: Theme.accent
                            SequentialAnimation on x {
                                running: root.busy && !Theme.reduceMotion
                                loops: Animation.Infinite
                                NumberAnimation { from: 22; to: box.width * 0.72 - 22; duration: Theme.sweepMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                                NumberAnimation { from: box.width * 0.72 - 22; to: 22; duration: Theme.sweepMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                            }
                        }
                    }

                    Item { width: 1; height: Theme.s2 + Theme.s1 / 2 }

                    AuthFoot {
                        id: foot
                        width: parent.width
                        readonly property string pam: root.flow && root.flow.supplementaryMessage ? root.flow.supplementaryMessage : ""
                        note: {
                            if (root.lockedPermanent) return "Too many tries. Account locked until reset by an administrator.";
                            if (root.lockLeft > 0) return `Too many tries. Locked for ${root.mmss(root.lockLeft)}.`;
                            if (pam && root.flow.supplementaryIsError) return pam;
                            const n = root.left;
                            const tries = n === 1 ? "1 try left" : `${n} tries left`;
                            if (root.wrong) return n === 1 ? `Wrong password · last try before a ${Math.round(root.unlockTime / 60)}-minute lock` : `Wrong password · ${tries}`;
                            if (n === 1) return `Last try before a ${Math.round(root.unlockTime / 60)}-minute lock · cancelling counts too`;
                            return pam || `${tries} · cancelling counts as one`;
                        }
                        tone: root.lockLeft > 0 || root.wrong ? "error" : root.left === 1 ? "warn" : ""
                        actionId: root.actionId
                        message: root.message
                        busy: root.busy
                        canSubmit: !!field.text && !root.busy && root.lockLeft === 0 && !root.lockedPermanent
                        onCancelled: root.cancel()
                        onSubmitted: win.submit()
                    }
                }
            }

            readonly property string news: {
                if (!here) return "";
                if (root.succeeded) return "Allowed";
                if (root.busy) return "Checking";
                if (root.lockedPermanent) return foot.note;
                if (root.lockLeft > 0) return "Too many tries. Locked for about " + Math.ceil(root.unlockTime / 60) + " minutes.";
                if (root.wrong) return foot.note;
                return [root.describe(root.actionId), foot.explain(root.actionId, root.message), "Password for " + root.who, foot.pam || (root.left === 1 ? foot.note : ""), root.caps ? "Caps Lock is on" : "", "Escape cancels"].filter(Boolean).join(". ").replace(/\.\. /g, ". ");
            }
            onNewsChanged: if (news) tell.restart(); else tell.stop()
            Timer { id: tell; interval: Theme.settleMs; onTriggered: field.Accessible.announce(win.news, Accessible.Assertive) }

            function submit() {
                const v = field.text;
                field.text = "";
                if (!root.submit(v)) field.forceActiveFocus();
            }
        }
    }
    }
}
