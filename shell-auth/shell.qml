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

    property bool fallback: false
    property bool registered: false
    property bool asking: false
    property bool requested: false
    property int serial: 0
    property int current: 0
    property int generation: 0
    property int queued: 0
    property var facts: ({})
    property string notice: ""
    readonly property var agent: fallback ? nativeAgent.item : null
    readonly property var flow: agent ? agent.flow : asking ? listener : null
    readonly property string listenerPath: Theme.pinnedRoot ? "/usr/local/share/kuwai/shell-auth/listener.py" : Quickshell.shellDir + "/listener.py"
    LazyLoader {
        id: nativeAgent
        active: root.fallback
        PolkitAgent {
            onAuthenticationRequestStarted: if (!hold.running) root.begin()
            onIsActiveChanged: if (!isActive && !root.succeeded) root.finish()
            onFlowChanged: if (flow && !root.open && !hold.running) root.begin()
        }
    }
    Process {
        id: listener
        stdinEnabled: true
        running: true
        command: ["/usr/bin/setpriv", "--pdeathsig", "KILL", "--", "/usr/bin/python3", "-I", "-B", "-u", root.listenerPath]
        onExited: {
            if (root.registered) { root.finish(); Qt.exit(1); }
            else root.fallback = true;
        }
        stdout: SplitParser {
            onRead: line => {
                let e;
                try { e = JSON.parse(line); } catch (_) { Qt.exit(1); return; }
                root.receive(e);
            }
        }
    }
    function receive(e) {
        if (e.event === "ready") { registered = true; return; }
        if (e.event === "begin") {
            hold.stop();
            open = false;
            asking = true;
            requested = false;
            current = serial = e.serial;
            queued = e.count;
            actionId = e.action;
            message = e.message;
            facts = e.facts;
            who = e.who;
            notice = promptText = "";
            echo = false;
            begin();
        } else if (e.event === "queue") queued = e.count;
        else if (e.event === "prompt") {
            serial = e.serial;
            promptText = e.prompt.replace(/[\s:]+$/, "");
            echo = e.echo;
            requested = true;
            busy = false;
        } else if (e.event === "notice") notice = e.text;
        else if (e.event === "wrong") failed();
        else if (e.event === "success") { asking = false; approved(); }
        else if (e.event === "cancel") { asking = false; finish(); }
    }
    function failed() {
        wrong = true;
        busy = false;
        if (meValid && who === me) faillock.running = true;
    }
    function approved() {
        succeeded = true;
        busy = false;
        hold.restart();
    }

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
        const f = agent ? agent.flow : null;
        generation++;
        used = true;
        tucked = false;
        openedAt = Date.now();
        succeeded = false; wrong = false; busy = false;
        if (f) {
            message = (f.message || "").slice(0, 513);
            actionId = f.actionId || "";
            facts = {};
        }
        fails = 0;
        lockedPermanent = false;
        lockedUntil = 0;
        Theme.reloadColors();
        selectMe();
        syncPrompt();
        if (root.meValid && who === me) faillock.running = true;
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
        requested = false;
        facts = {};
        message = notice = "";
        tucked = false;
        busy = false;
        syncPending();
        Qt.callLater(() => { if (agent && agent.flow && !agent.flow.isCompleted && !root.open) root.begin(); });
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
        const f = agent ? agent.flow : null;
        if (!f) return;
        const id = f.selectedIdentity;
        who = id && id.string ? id.string : me;
        promptText = (f.inputPrompt || "").replace(/[\s:]+$/, "");
        echo = !!f.responseVisible;
    }
    function selectMe() {
        const f = agent ? agent.flow : null;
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
        const f = agent ? agent.flow : null;
        if (!open || tucked || sessionLocked || succeeded || !value || busy || lockLeft > 0 || lockedPermanent) return false;
        if (f ? !f.isResponseRequired : !asking || !requested) return false;
        busy = true;
        wrong = false;
        if (f) f.submit(value);
        else {
            requested = false;
            listener.write(JSON.stringify({serial, reply: value}) + "\n");
        }
        return true;
    }
    function cancel() {
        const f = agent ? agent.flow : null;
        if (asking) {
            listener.write(JSON.stringify({cancel: current}) + "\n");
            asking = false;
        }
        if (f && !f.isCompleted) f.cancelAuthenticationRequest();
        finish();
    }
    Connections {
        target: root.agent ? root.agent.flow : null
        ignoreUnknownSignals: true
        function onAuthenticationFailed() {
            if (root.switching) return;
            root.failed();
        }
        function onAuthenticationSucceeded() { root.approved(); }
        function onAuthenticationRequestCancelled() { root.finish(); }
        function onIsResponseRequiredChanged() { root.syncPrompt(); if (root.flow && root.flow.isResponseRequired) root.busy = false; }
        function onInputPromptChanged() { root.syncPrompt(); }
        function onResponseVisibleChanged() { root.syncPrompt(); }
        function onSelectedIdentityChanged() { root.syncPrompt(); }
    }
    Timer { id: hold; interval: 520; onTriggered: root.finish() }

    function claim() {
        if (registered || (agent && agent.isRegistered)) return;
        if (!fallback) {
            fallback = true;
            listener.running = false;
        }
        settle.restart();
    }
    Timer {
        interval: 6000; running: true
        onTriggered: root.claim()
    }
    Timer {
        id: settle
        interval: 6000
        onTriggered: if (!root.registered && (!agent || !agent.isRegistered)) { console.warn("kuwai-auth: another polkit agent owns this session"); Qt.exit(3); }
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
                root.open = !!root.flow;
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
                if (root.who !== root.me) return;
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
            "org.freedesktop.policykit.exec": "Run a command as administrator",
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
        return Object.prototype.hasOwnProperty.call(m, id) ? m[id] : "Administrator access";
    }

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
                content.reset();
                pullY = 0;
                swiping = false;
                wheelSum = 0;
                wheelSnap.stop();
                if (here) content.forceActiveFocus();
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
                Accessible.ignored: true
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
                readonly property real fullW: Math.min(win.width - Theme.s6 * 2, content.implicitWidth)
                readonly property real fullH: content.implicitHeight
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
                        if (content.overDetails(authWheel, wheel.x, wheel.y)) { wheel.accepted = false; return; }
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
                AuthCard {
                    id: content
                    width: card.fullW
                    room: Math.min(Theme.panelMaxH, win.height - win.rest.top - Theme.s6)
                    showing: win.here
                    actionId: root.actionId
                    facts: root.facts
                    message: root.message
                    who: root.who
                    prompt: root.promptText
                    echo: root.echo
                    busy: root.busy
                    done: root.succeeded
                    wrong: root.wrong
                    caps: root.caps
                    sharing: Theme.sharing
                    queued: root.queued
                    ready: root.agent ? !!root.flow && root.flow.isResponseRequired : root.requested
                    locked: root.lockedPermanent
                    seconds: root.lockLeft
                    tries: root.who === root.me ? root.left : -1
                    notice: root.agent && root.flow ? root.flow.supplementaryMessage || "" : root.notice
                    opacity: (win.here ? Math.max(0, Math.min(1, (win.p - 0.55) / 0.4))
                                       : Math.max(0, Math.min(1, (win.p - 0.7) / 0.3))) * (1 - win.dragK * 0.75)
                    transform: Translate { y: (1 - content.opacity) * Theme.s1 - Math.min(Theme.s3, win.pullY * 0.14) }
                    onSubmitted: value => root.submit(value)
                    onCancelled: root.cancel()
                    onTucked: root.tuck()
                    onCapsPressed: { root.caps = !root.caps; capsProbe.running = true; }
                    Connections {
                        target: root
                        function onGenerationChanged() { content.reset(); }
                        function onWrongChanged() { if (root.wrong && win.here && !Theme.reduceMotion) shaker.restart(); }
                    }
                }
            }
        }
    }
    }
}
