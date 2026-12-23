pragma Singleton

// Is HyDE here, and where its pieces are: the one place the shell asks.
// kuwai grew on HyDE (another Hyprland dotfiles project) and still uses its
// wallpaper, theme colours, emoji lists and a few of its scripts when it is
// installed; without it every one of those has a defined fallback
// (docs/design/WITHOUT-HYDE.md has the table):
//   present    HyDE's scripts are installed (~/.local/lib/hyde/globalcontrol.sh,
//              the same test Hyprland's side makes: hypr/kuwai/core.lua K.hyde)
//   hasShell   its `hyde-shell` command is on PATH
//   wallpaper  the current wallpaper's file, or "" when there is none (views
//              then show black, a shade off Hyprland's own background)
//   run(args, what)  hyde-shell ARGS; without it, says once what needs HyDE
//                    and returns false (the caller may do something else)
// Theme's colours come from HyDE's files too (config/Theme.qml, which can't
// use a service): without them Theme keeps its own defaults.
// (This header has no braces: Quickshell's scanner stops at the first one.)
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import "screenWalls.mjs" as ScreenWalls

Singleton {
    id: root
    readonly property string home: Quickshell.env("HOME")
    readonly property string lib: home + "/.local/lib/hyde"
    readonly property string cache: (Quickshell.env("XDG_CACHE_HOME") || home + "/.cache") + "/hyde"
    readonly property string config: (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/hyde"
    readonly property string state: Paths.stateHome + "/hyde"
    readonly property string data: (Quickshell.env("XDG_DATA_HOME") || home + "/.local/share") + "/hyde"
    readonly property string wallSet: cache + "/wall.set"
    readonly property string kuwaiWall: Paths.stateHome + "/kuwai/wallpaper"
    readonly property string kuwaiLockWall: Paths.stateHome + "/kuwai/lock-wallpaper"
    readonly property string kuwaiLoginWall: Paths.stateHome + "/kuwai/login-wallpaper"

    // A small text file, read now: present from the first frame, no process.
    FileView { id: marker; path: root.lib + "/globalcontrol.sh"; blockLoading: true; printErrors: false }
    readonly property bool present: marker.loaded
    readonly property string absentTitle: "Themes and wallpapers come from HyDE, which isn't installed"
    function sourced(info) { return info.hyde !== false; }

    property bool hasShell: false
    property string wallpaper: ""
    property string lockWallpaper: ""
    property string loginWallpaper: ""
    property string wallpaperFile: ""
    property string lockWallpaperFile: ""
    readonly property string screenWallsPath: Paths.stateHome + "/kuwai/wallpapers.json"
    property var screenWalls: ({})
    FileView {
        path: root.screenWallsPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { root.screenWalls = ScreenWalls.parseScreens(text()); root.refresh(); }
        onLoadFailed: root.screenWalls = ({})
    }
    function monitorList() {
        try { return Hyprland.monitors ? Hyprland.monitors.values : []; } catch (e) { return []; }
    }
    function wallpaperFor(screenName) {
        return ScreenWalls.wallFor(root.screenWalls, root.monitorList(), screenName, root.wallpaperFile || root.wallpaper);
    }
    // What's there, once at start; refresh() after something may have changed it
    // (the Themes panel calls it when it opens).
    property bool probeAgain: false
    function refresh() {
        if (probe.running) probeAgain = true;
        else probe.running = true;
    }
    Process {
        id: probe
        running: true
        // Arguments, not pasted into the script: the path is the user's.
        command: ["sh", "-c", 'command -v hyde-shell >/dev/null && echo shell; see() { [ -e "$2" ] || return 0; echo "$1"; printf "%s=%s\\n" "$1" "$(readlink -f -- "$2")"; }; see wall "$1"; see kuwai "$2"; see lock "$3"; see login "$4"', "sh", root.wallSet, root.kuwaiWall, root.kuwaiLockWall, root.kuwaiLoginWall]
        stdout: StdioCollector {
            onStreamFinished: {
                const got = ScreenWalls.readProbe(text, { wallSet: root.wallSet, kuwai: root.kuwaiWall, lock: root.kuwaiLockWall, login: root.kuwaiLoginWall });
                root.hasShell = got.hasShell;
                root.wallpaper = got.wallpaper;
                root.lockWallpaper = got.lockWallpaper;
                root.loginWallpaper = got.loginWallpaper;
                root.wallpaperFile = got.wallpaperFile;
                root.lockWallpaperFile = got.lockWallpaperFile;
            }
        }
        onExited: if (root.probeAgain) { root.probeAgain = false; Qt.callLater(root.refresh); }
    }

    property var said: ({})
    function run(args, what) {
        if (hasShell) { Quickshell.execDetached(["hyde-shell"].concat(args)); return true; }
        missing(what);
        return false;
    }
    function toggleWaybar() {
        Quickshell.execDetached(["sh", "-c", "pkill -x waybar || exec " + (hasShell ? "hyde-shell waybar" : "waybar")]);
    }
    // Once a session per feature: what needed HyDE, in a notification.
    function missing(what) {
        if (said[what]) return;
        said = Object.assign({}, said, { [what]: true });
        Quickshell.execDetached(["notify-send", "-a", "kuwai", "-i", "dialog-information", what + " needs HyDE",
                                 "HyDE (hyde-shell) isn't installed, so this does nothing here. kuwai works without it."]);
    }
}
