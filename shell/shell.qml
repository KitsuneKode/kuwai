//@ pragma UseQApplication
//@ pragma Env QML_IMPORT_PATH=/proc/self/fd/8
//@ pragma Env QML_DISK_CACHE_PATH=/proc/self/fd/9
// kuwai: one Quickshell process for every desktop surface.
//
//   bin/kuwai-shell        start it (takes over notifications from dunst)
//   bin/kuwai …            control it (notifs …, center, reload, logs)
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.config
import qs.modules.osd
import qs.modules.notifications
import qs.modules.clipboard
import qs.modules.notes
import qs.modules.island
import qs.modules.island.launcher
import qs.modules.lock
import qs.modules.overview
import qs.modules.voxtype
import qs.modules.assistant
import qs.modules.wallpaper
import qs.modules.screensaver
import qs.modules
import qs.services
import "services/memoryHygiene.mjs" as Hygiene

ShellRoot {
    id: shellRoot
    GameOverlay {}
    // Idle (dim, lock, screens off, sleep) lives in services/Idle: wake it up.
    readonly property bool idleOwned: Idle.enabled
    // Reminders fire from the shell, so they load with it (not on first use).
    readonly property int remindersKept: Reminders.items.length
    readonly property int alarmsKept: Alarms.items.length
    readonly property int drivesKept: Drives.list.length
    readonly property int sleepsKept: SleepHistory.sleeps.length
    // Usage limits too: connected from the start (push-based, cheap).
    readonly property bool limitsAlive: Limits.alive
    readonly property var crashWatcher: Crashes
    readonly property var wellbeing: Wellbeing   // breaks and bedtime (services/Wellbeing)
    readonly property var memDiary: MemLog       // ~/.local/state/kuwai/memlog/ every 10 min
    readonly property var keyOwner: KeyOwner
    readonly property var daylight: Daylight
    readonly property var controls: Controls
    readonly property var welcome: Welcome
    readonly property var dimmer: Dim
    readonly property var screenDimmer: Settings.screenDim ? Display : null
    readonly property int trayItems: Tray.items.length
    readonly property var powerMode: PowerMode
    readonly property var gpuTrip: GpuTrip
    readonly property var audioGuard: AudioGuard
    readonly property var commandDone: CommandDone
    readonly property var greeterSync: GreeterSync
    readonly property var wallFx: WallFx         // wallpaper changes out of the island (its IPC: wallfx play PATH)
    // The stable copy (~/.local/share/kuwai) doesn't hot-reload: each reload
    // left ~25–30 MB behind, and `kuwai promote` restarts it cleanly anyway.
    // The dev tree keeps live reload for editing.
    // And after a crash Quickshell re-execs in place (same PID): the run
    // before it left its helpers running as our children. Stop those once.
    readonly property string dataHome: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share").replace(/\/+$/, "")
    readonly property bool devWatch: !Quickshell.shellDir.includes("/.local/share/kuwai/") && !Quickshell.shellDir.startsWith(dataHome + "/kuwai/")
    Process {
        id: components
        command: [Paths.bin + "/kuwai-qmldir", "--write"]
        onExited: code => { if (code === 3) Quickshell.reload(false); }
    }
    Connections {
        target: Quickshell
        enabled: shellRoot.devWatch
        function onReloadCompleted() { components.running = true; }
        function onReloadFailed() { components.running = true; }
    }
    function syncWatchFiles() { Quickshell.watchFiles = devWatch && !lockMod.locked; }
    Component.onCompleted: {
        console.info("kuwai-handoff", Quickshell.env("KUWAI_HANDOFF_ID") || "unknown", "shell-config-loaded");
        syncWatchFiles();
        awaySince = sessionAway ? Date.now() : 0;
        reaper.running = true;
    }
    Connections {
        target: lockMod
        function onLockedChanged() { syncWatchFiles(); }
    }
    readonly property bool sessionAway: Saver.sessionAway
    property real awaySince: 0
    property real lastGcAt: 0
    onSessionAwayChanged: awaySince = sessionAway ? Date.now() : 0
    Timer {
        interval: Theme.panelForgetMs
        repeat: true
        running: shellRoot.sessionAway
        onTriggered: {
            const now = Date.now();
            if (!Hygiene.gcDue({ away: shellRoot.sessionAway, awaySince: shellRoot.awaySince, lastGcAt: shellRoot.lastGcAt, now: now })) return;
            shellRoot.lastGcAt = now;
            gc();
        }
    }
    IdleMonitor {
        timeout: Hygiene.ACTIVE_GC_IDLE_S
        respectInhibitors: false
        onIsIdleChanged: {
            const now = Date.now();
            if (!Hygiene.activeGcDue({ idle: isIdle && !shellRoot.sessionAway, busy: Island.panel !== "" || Clipboard.open || Notifs.centerOpen, lastGcAt: shellRoot.lastGcAt, now: now })) return;
            shellRoot.lastGcAt = now;
            gc();
        }
    }
    property string _fontSyncSig: ""
    readonly property string _wantFontSig: Settings.fontProfile + "|" + Settings.monoFont + "|" + Settings.appsFontRendering + "|" + (Settings.appsUseKuwaiFonts ? "1" : "0")
    readonly property bool _fontsSettled: Settings.loaded && !Settings.pending
    on_FontsSettledChanged: _maybeSyncAppFonts()
    on_WantFontSigChanged: _maybeSyncAppFonts()
    function _maybeSyncAppFonts() {
        if (!_fontsSettled) return;
        if (_fontSyncSig === "") { _fontSyncSig = _wantFontSig; return; }
        if (_fontSyncSig === _wantFontSig) return;
        _fontSyncSig = _wantFontSig;
        Apps.run([Paths.bin + "/kuwai-fonts", "apply"]);
    }
    property bool launcherMet: false
    Connections {
        target: Island
        function onPanelChanged() {
            if (Island.panel === "") return;
            launcherAhead.active = false;
            if (Island.panel === "launcher") shellRoot.launcherMet = true;
        }
    }
    Timer {
        interval: Hygiene.LAUNCHER_READY_MS
        repeat: true
        running: !shellRoot.launcherMet
        onTriggered: if (Hygiene.launcherDue({ panel: Island.panel, away: shellRoot.sessionAway, met: shellRoot.launcherMet })) launcherAhead.loading = true
    }
    LazyLoader {
        id: launcherAhead
        onItemChanged: {
            if (!item) return;
            shellRoot.launcherMet = true;
            Qt.callLater(() => { launcherAhead.active = false; });
        }
        LauncherPanel {}
    }
    Process {
        id: reaper
        command: [Paths.bin + "/kuwai-reap"]
        stdout: SplitParser { onRead: line => console.log(line) }
    }
    Osd {}
    Popups {}
    Announcer {}
    Center {}
    ClipboardPanel {}
    NotesPanel {}
    IslandBar {}
    Variants {
        model: ActConfirm.prompt ? Quickshell.screens.filter(s => s.name === ActConfirm.prompt.screen) : []
        PanelWindow {
            id: confirmationWindow
            required property ShellScreen modelData
            screen: modelData
            Component.onCompleted: ActConfirm.surface = confirmationWindow
            Component.onDestruction: if (ActConfirm.surface === confirmationWindow) ActConfirm.surface = null
            anchors.top: true
            margins.top: Theme.s5 * 2
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "kuwai-act-confirm"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: ActConfirm.keyboard ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            color: "transparent"
            implicitWidth: confirmation.implicitWidth
            implicitHeight: confirmation.implicitHeight
            ActConfirmCard {
                id: confirmation
                anchors.fill: parent
                prompt: ActConfirm.prompt
                keyboard: ActConfirm.keyboard
                revision: ActConfirm.revision
                onAnswer: (id, allow, press) => ActConfirm.answer(id, allow, press)
            }
        }
    }
    Lock { id: lockMod }
    LoginArrival {}
    readonly property var _look: Look
    Binding { target: MemLog; property: "locked"; value: lockMod.locked }
    GoodbyeOverlay {}
    LiveWallpaper { id: liveWallpaper }
    Binding { target: MemLog; property: "wallpaperState"; value: !liveWallpaper.selected ? "off" : liveWallpaper.obscured ? "hidden" : "eligible" }
    Screensaver { video: liveWallpaper.picked }
    Blank {}
    Overview {}
    VoxtypeHost { id: voxHost; kuu: companion.dock }
    VoxTarget { host: voxHost; kuu: companion.dock }
    VoiceCompanion { id: companion }
    KuuPoint {}
    SnapPreview {}
    LazyLoader {
        active: Settings.loaded && Settings.drawGestures
        readonly property bool disarmed: Settings.loaded && !Settings.drawGestures
        onDisarmedChanged: if (disarmed) Hyprland.dispatch("kuwai.draw_config(false,'',false)")
        DrawGestures {}
    }
    ScreenEdges {}
    AssistantOverlay {}
    Shortcuts {}
    LauncherRemote {}
    LazyLoader { active: devWatch; TestHook {} }
    IpcHandler {
        enabled: !devWatch
        target: "test"
        function compile(file: string): string {
            if (!/^(modules|components)\/([\w-]+\/)*[\w-]+\.qml$/.test(file)) return "invalid component";
            const c = Qt.createComponent(Quickshell.shellDir + "/" + file, Component.PreferSynchronous);
            const result = c.status === Component.Ready ? "ok" : c.errorString();
            c.destroy();
            return result;
        }
    }
}
