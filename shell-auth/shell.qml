import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Polkit
import qs.config
import qs.components
import "components/request.mjs" as Request

ShellRoot {
    id: root
    readonly property string runtime: (Quickshell.env("XDG_RUNTIME_DIR") || (Quickshell.env("HOME") + "/.cache/kuwai/runtime")).replace(/\/+$/, "")

    PolkitAgent {
        id: agent
        onAuthenticationRequestStarted: root.begin()
        onIsActiveChanged: if (!isActive && !root.succeeded) root.ended()
        onFlowChanged: if (flow) root.begin()
    }
    readonly property var flow: agent.flow

    property var currentFlow: null
    property int generation: 0
    property string layoutName: ""
    property bool replaced: false
    Timer { id: recent; interval: Theme.sweepMs }
    Timer { id: pauseInput; interval: Theme.sweepMs }
    Timer { id: changeNotice; interval: Theme.sweepMs * 3 }
    function guardReplacement() {
        if (!replaced || !open) return;
        replaced = false;
        pauseInput.restart();
        changeNotice.restart();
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
        const f = agent.flow;
        if (!f || f.isCompleted || f === currentFlow) return;
        replaced = open || recent.running;
        currentFlow = f;
        hold.stop();
        generation++;
        guardReplacement();
        used = true;
        lost = open && lost;
        tucked = lost;
        openedAt = Date.now();
        succeeded = false; wrong = false; busy = false;
        message = (f.message || "").slice(0, 2049);
        actionId = (f.actionId || "").slice(0, 257);
        fails = 0;
        lockedUntil = 0;
        lockedPermanent = false;
        Theme.reloadColors();
        selectMe();
        syncPrompt();
        refreshFailures();
        if (!where.running) where.at = generation;
        where.running = true;
        if (open) { refreshKeys.restart(); syncPending(); }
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
    function ended() {
        if (wrong && (faillock.running || lockLeft > 0 || lockedPermanent)) return;
        finish();
    }
    function finish() {
        if (open) recent.restart();
        currentFlow = null;
        pauseInput.stop();
        changeNotice.stop();
        message = "";
        open = false;
        tucked = false;
        busy = false;
        syncPending();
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
                    if (root.open && !root.sessionLocked && fresh && n && root.usable.includes(n) && (root.tucked || n !== root.screenName)) {
                        root.lastSummonTs = ts;
                        root.screenName = n;
                        root.lost = false;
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
        if (open) { guardReplacement(); uiWarm = true; uiCool.stop(); } else uiCool.restart();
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
        promptText = (f.inputPrompt || "").slice(0, 256).replace(/[\s:]+$/, "");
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
        if (!open || tucked || sessionLocked || succeeded || pauseInput.running || f !== currentFlow) return false;
        if (!f || f.isCompleted || !f.isResponseRequired || !value || busy || lockLeft > 0 || lockedPermanent) return false;
        busy = true;
        wrong = false;
        f.submit(value);
        return true;
    }
    function cancel() {
        const f = agent.flow;
        if (f && f === currentFlow && !f.isCompleted) f.cancelAuthenticationRequest();
        if (!f || !currentFlow || currentFlow === f) finish();
    }
    Connections {
        target: root.flow
        ignoreUnknownSignals: true
        function onAuthenticationFailed() {
            if (root.switching) return;
            root.wrong = true;
            root.busy = false;
            root.refreshFailures();
        }
        function onAuthenticationSucceeded() {
            root.succeeded = true;
            root.busy = false;
            hold.restart();
        }
        function onAuthenticationRequestCancelled() { root.ended(); }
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

    property bool lost: false
    Process {
        running: !!root.currentFlow && !!Quickshell.env("WAYLAND_DISPLAY")
        command: ["setpriv", "--pdeathsig", "TERM", "--", "/usr/bin/python3", "-ISB", Quickshell.shellDir + "/output-power.py"]
        stdout: SplitParser {
            onRead: line => {
                const [name, on] = JSON.parse(line);
                if (on === root.dark.includes(name))
                    root.dark = on ? root.dark.filter(n => n !== name) : root.dark.concat([name]);
            }
        }
    }
    property var dark: []
    property var blanked: []
    readonly property var usable: Quickshell.screens.map(s => s.name).filter(n => n && !dark.includes(n) && !blanked.includes(n))
    onUsableChanged: recover()
    function recover() {
        if (!open || succeeded || usable.includes(screenName)) return;
        tucked = true;
        lastSummonTs = Math.max(lastSummonTs, Date.now());
        lost = true;
        screenName = usable[0] || "";
        syncPending();
    }
    function resume(name) {
        if (!open || !lost || sessionLocked || name !== screenName || !usable.includes(name)) return;
        lost = false;
        tucked = false;
        syncPending();
    }
    Connections {
        target: root.currentFlow ? Hyprland : null
        function onRawEvent(event) {
            if (event.name === "dpms" || event.name === "dpmsv2") {
                const [name, on] = String(event.data || "").split(",");
                if (name && (on === "0" || on === "false") && !root.dark.includes(name))
                    root.dark = root.dark.concat([name]);
            }
            if (/^(dpms|monitoradded|monitorremoved|configreloaded)/.test(event.name)) {
                if (where.running) where.again = true;
                else where.running = true;
            }
        }
    }
    Process {
        id: where
        property int at: 0
        property bool again: false
        command: ["timeout", "0.15", "hyprctl", "monitors", "-j"]
        stdout: StdioCollector { id: monitors }
        onExited: {
            if (!root.currentFlow || root.currentFlow !== agent.flow) return;
            if (again || at !== root.generation) {
                again = false;
                at = root.generation;
                running = true;
                return;
            }
            let name = "";
            try {
                const rows = JSON.parse(monitors.text);
                root.dark = rows.filter(m => m.disabled || m.dpmsStatus === false).map(m => m.name);
                name = (rows.find(m => m.focused) || {}).name || "";
            } catch (e) {}
            if (!root.open) {
                root.screenName = root.usable.includes(name) ? name : root.usable[0] || "";
                root.open = true;
            }
            root.recover();
        }
    }
    Connections {
        target: root.open && !root.tucked && !root.sessionLocked ? Hyprland : null
        function onRawEvent(event) {
            if (event.name === "activelayout" || event.name === "configreloaded") refreshKeys.restart();
        }
    }
    Timer { id: refreshKeys; interval: Theme.hoverMs; onTriggered: capsProbe.running = true }
    Process {
        id: capsProbe
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const cue = Request.keyboard(JSON.parse(text));
                    root.caps = cue.caps;
                    root.layoutName = cue.layout;
                } catch (e) {}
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
    Timer {
        interval: 1000
        repeat: true
        running: root.open && root.lockedUntil > root.now
        onTriggered: {
            root.now = Date.now();
            if (!root.lockLeft) {
                root.wrong = false;
                root.fails = 0;
                if (!agent.isActive) root.finish();
            }
        }
    }
    FileView {
        path: "/etc/security/faillock.conf"
        printErrors: false
        onLoaded: {
            const get = k => { const m = text().match(new RegExp("^\\s*" + k + "\\s*=\\s*(\\d+)", "m")); return m ? parseInt(m[1]) : -1; };
            if (get("deny") >= 0) root.deny = get("deny");
            if (get("fail_interval") > 0) root.failInterval = get("fail_interval");
            if (get("unlock_time") >= 0) root.unlockTime = get("unlock_time");
        }
    }
    function refreshFailures() {
        if (!meValid || who !== me) return;
        if (faillock.running) { faillock.again = true; return; }
        faillock.at = generation;
        faillock.running = true;
    }
    function applyFailures(text, t) {
        const valid = [];
        for (const line of text.split("\n")) {
            const m = line.match(/^\s*(\d{4}-\d\d-\d\d)\s+(\d\d:\d\d:\d\d)\s+\S+(?:\s+\S+)?\s+V\s*$/);
            if (m) valid.push(new Date(m[1] + "T" + m[2]).getTime());
        }
        now = t;
        const last = valid.reduce((a, b) => b > a ? b : a, 0);
        const reached = deny > 0 && valid.filter(at => last - at <= failInterval * 1000).length >= deny;
        lockedPermanent = reached && unlockTime === 0;
        lockedUntil = reached && unlockTime > 0 ? last + unlockTime * 1000 : 0;
        fails = reached && !lockedPermanent && lockedUntil <= now ? 0 : valid.filter(at => t - at <= failInterval * 1000).length;
    }
    Process {
        id: faillock
        property int at: 0
        property bool again: false
        command: ["faillock", "--user", root.me]
        stdout: StdioCollector { id: records }
        onExited: code => {
            if (again) { again = false; root.refreshFailures(); return; }
            if (!code && root.who === root.me && at === root.generation)
                root.applyFailures(records.text, Date.now());
            if (root.wrong && !agent.isActive) root.ended();
        }
    }

    property var shapes: ({})
    FileView {
        path: root.runtime + "/kuwai/island.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { const d = JSON.parse(text()); root.shapes = d.screens || {}; root.blanked = d.blanked || []; } catch (e) {} }
    }

    function describe(id) {
        const m = {
            "org.kuwai.update.upgrade": "Install updates",
            "org.kuwai.update.pacnew": "Replace config files",
            "org.kuwai.update.repo": "Add a package repository",
            "org.kuwai.update.cache": "Clean the package cache",
            "org.kuwai.update.undo": "Undo the last update",
            "org.freedesktop.policykit.exec": "Run a command as administrator",
            "org.freedesktop.packagekit.package-remove": "Remove software",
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
        const key = Request.action(id, root.message);
        return Object.prototype.hasOwnProperty.call(m, key) ? m[key] : "Administrator access";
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
            readonly property bool offering: root.open && root.lost && root.tucked && !root.sessionLocked && root.screenName === modelData.name
            visible: offering || here || g.value > 0.002
            color: "transparent"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "kuwai-auth"
            WlrLayershell.keyboardFocus: here ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            mask: Region { item: win.here ? backdrop : win.offering ? offer : null }

            ResumePrompt {
                id: offer
                visible: win.offering
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.rest.top + win.rest.h + Theme.s2
                onResume: root.resume(win.modelData.name)
                onCancel: if (win.offering) root.cancel()
            }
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
                if (here) { content.forceActiveFocus(); refreshKeys.restart(); }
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
                    x: card.x - spread; y: card.y - spread + 3 + index * 2.2
                    width: card.width + spread * 2; height: card.height + spread * 2
                    radius: card.radius + spread
                    color: Qt.rgba(0, 0, 0, 0.085 * Math.exp(-index * 0.42) * Math.min(1, win.p) * card.opacity)
                }
            }

            NotchShape {
                visible: win.rest.notch && card.opacity > 0.01
                x: card.x - ear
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

                AuthCard {
                    id: content
                    width: card.fullW
                    room: Math.min(Theme.panelMaxH, win.height - win.rest.top - Theme.s6)
                    showing: win.here
                    actionId: root.actionId
                    message: root.message
                    who: root.who
                    prompt: root.promptText
                    echo: root.echo
                    busy: root.busy
                    done: root.succeeded
                    wrong: root.wrong
                    caps: root.caps
                    sharing: Theme.sharing
                    layoutName: root.layoutName
                    changing: pauseInput.running
                    changedRequest: changeNotice.running
                    ready: !!root.flow && root.flow === root.currentFlow && root.flow.isResponseRequired
                    locked: root.lockedPermanent
                    seconds: root.lockLeft
                    tries: root.who === root.me ? root.left : -1
                    notice: root.flow ? (root.flow.supplementaryMessage || "").slice(0, 256) : ""
                    opacity: (win.here ? Math.max(0, Math.min(1, (win.p - 0.55) / 0.4))
                                       : Math.max(0, Math.min(1, (win.p - 0.7) / 0.3))) * (1 - win.dragK * 0.75)
                    transform: Translate { y: (1 - content.opacity) * Theme.s1 - Math.min(Theme.s3, win.pullY * 0.14) }
                    onSubmitted: value => root.submit(value)
                    onCancelled: root.cancel()
                    onTucked: root.tuck()
                    onCapsPressed: { root.caps = !root.caps; refreshKeys.restart(); }
                    Connections {
                        target: root
                        function onGenerationChanged() { content.reset(); }
                    }
                }
            }
        }
    }
    }
}
