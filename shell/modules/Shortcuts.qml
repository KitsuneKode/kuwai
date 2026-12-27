// Global shortcuts, registered with Hyprland by the shell itself
// (hyprland-global-shortcuts). A bind like
//   bind = SUPER, N, global, kuwai:center
// calls straight into this process: nothing is spawned per keypress, so the
// center answers on the same frame instead of after a shell + IPC round trip.
// The binds live in hypr/kuwai/binds.lua; `hyprctl globalshortcuts` lists these.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services
import "../services/notchKeys.mjs" as NK

Scope {
    id: root
    readonly property string fKeys: Settings.loaded ? Settings.fKeys : ""
    onFKeysChanged: if (fKeys) Hyprland.dispatch(fKeys === "plain" ? "kuwai.fkeys(true)" : "kuwai.fkeys(false)")
    readonly property string windowFeel: Settings.loaded ? [Settings.motionFeel, Settings.dimWindows, Settings.windowCorners].join(" ") : ""
    property bool windowFeelSynced: false
    onWindowFeelChanged: {
        if (!windowFeel) return;
        if (windowFeelSynced) Hyprland.dispatch("kuwai.window_feel(" + JSON.stringify(Settings.motionFeel) + ", " + Settings.dimWindows + ", " + JSON.stringify(Settings.windowCorners) + ")");
        windowFeelSynced = true;
    }
    readonly property bool macKeys: Settings.loaded && Settings.macKeys
    property bool macKeysSynced: false
    onMacKeysChanged: {
        if (!Settings.loaded) return;
        if (!macKeysSynced && !macKeys) { macKeysSynced = true; return; }
        macKeysSynced = true;
        Hyprland.dispatch(macKeys ? "kuwai.mac_keys(true)" : "kuwai.mac_keys(false)");
    }
    // The island's card from the keyboard (Island.cardKeys): only while one
    // shows; held (its timer paused) while the keyboard is on it.
    readonly property bool cardUp: Island.visibleCards.length > 0
    onCardUpChanged: if (!cardUp) Island.cardKeys = false
    Connections {
        target: Island
        function onCardHostChanged() {
            Notifs.peekHeld = Notifs.peekShowing && Island.cardHost === Notifs.peekOn;
            Moments.cardHeld = !!Moments.card && !Moments.cardObscured && Island.cardHost === Moments.cardOn;
            Alerts.held = Alerts.showing && Island.cardHost === Alerts.bannerOn;
        }
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "island-card"
        description: "Focus the island prompt, notifications or status"
        onPressed: {
            if (ActConfirm.prompt) {
                ActConfirm.keyboard = !ActConfirm.keyboard;
                return;
            }
            const m = Moments.now;
            if (!Island.cardKeys && Notifs.peek === null && Moments.card === null && m && m.kind === "command" && m.go) {
                Moments.dismissNow();
                m.go();
                return;
            }
            const held = Island.cardKeys ? "card" : Notifs.toastsPinned ? "toasts" : Live.showing && Live.byKey ? "rail" : Island.notchMenu ? "menu" : Island.peekKeys ? "peek" : "";
            const step = NK.smartGrab({ held: held, card: root.cardUp, toasts: Notifs.popups.filter(i => !i.leaving).length });
            if (step === "release") {
                Island.cardKeys = false;
                Notifs.toastsPinned = false;
                Live.cancel();
                Island.closeNotchMenu();
                Island.closePeek();
            } else if (step === "card") Island.cardKeys = true;
            else if (step === "toasts") Notifs.toastsPinned = true;
            else if (!Live.show("", Screens.focusedName)) Island.openNotchMenu(Screens.focusedName);
        }
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "live-next"
        description: "What's live: open it, or the next one"
        onPressed: Live.press(1)
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "live-prev"
        description: "What's live: open it at the end, or the one before"
        onPressed: Live.press(-1)
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "live-left"
        description: "What's live: the one before, while its key is held"
        onPressed: if (Live.up) Live.move(-1, false); else Hyprland.dispatch('hl.dsp.focus({ direction = "left" })')
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "live-right"
        description: "What's live: the next one, while its key is held"
        onPressed: if (Live.up) Live.move(1, false); else Hyprland.dispatch('hl.dsp.focus({ direction = "right" })')
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "live-cancel"
        description: "What's live: close it, while its key is held"
        onPressed: if (Live.up) Live.cancel(); else Hyprland.dispatch("hl.dsp.focus({ urgent_or_last = true })")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "live-release"
        description: "What's live: its key was let go"
        onPressed: Live.letGo()
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "dismiss-latest"
        description: "Dismiss the newest notification, toast or card, without taking the keyboard"
        onPressed: {
            const top = Notifs.popups.find(i => !i.leaving) || null;
            const card = Moments.card;
            const t = NK.dismissTarget({ peek: Notifs.peekShowing, toasts: top ? 1 : 0, card: card !== null && !Moments.cardObscured,
                                         alarm: card !== null && ["alarm", "reminder", "timer"].indexOf(card.kind || card.key || "") >= 0,
                                         banner: Alerts.showing, moment: Moments.now !== null });
            if (t === "peek") Notifs.dismissPeekItem(Notifs.peek);
            else if (t === "toast") Notifs.putAway(top);
            else if (t === "card") Moments.dropCard();
            else if (t === "banner") Alerts.dismiss();
            else if (t === "moment") Moments.dismissNow();
        }
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "dismiss"
        description: "Close what holds the keyboard (a panel, the notch menu, the center, the shelf, the assistant), as Esc does"
        onPressed: {
            if (Island.panel !== "" && !Island.keyless) Island.close();
            Island.closePeek();
            Island.closeNotchMenu();
            if (Notifs.centerOpen) Notifs.setCenter(false, "key");
            if (Clipboard.open || Clipboard.recordSetup) { Clipboard.open = false; Clipboard.recordSetup = false; }
            if (Notes.shown) Notes.hide();
            if (Assistant.open && !Assistant.yielded) Assistant.hide();
            Island.cardKeys = false;
            Notifs.toastsPinned = false;
            Live.cancel();
            Island.dismissed();
        }
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "center"
        description: "Notifications: open or close the center"
        onPressed: Notifs.toggleCenter("notifications", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "agents"
        description: "Agents: open kitty panes and T3 threads"
        onPressed: Island.toggle("agents", "", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "agents-go"
        description: "Agents: jump to waiting session"
        onPressed: Agents.goNeeds()
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "assistant"
        description: "AI Assistant: local LLM chat and multimodal vision"
        onPressed: {
            if (!Settings.assistantOptIn) {
                Island.openSettings("agents");
                return;
            }
            Assistant.toggle();
        }
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "bluetooth"
        description: "Bluetooth: devices, connect, battery"
        onPressed: Island.open("bluetooth", "", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "wifi"
        description: "Wi-Fi: the networks, in Controls"
        onPressed: Notifs.openControls("wifi", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "controls"
        description: "Controls: Wi-Fi, Bluetooth, sound, Do Not Disturb"
        onPressed: Notifs.toggleCenter("controls", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "dnd"
        description: "Do Not Disturb on/off"
        onPressed: Notifs.toggleUserDnd()
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "attend"
        description: "Go to what needs you: the notification on screen, else the agent waiting longest"
        onPressed: {
            if (Notifs.activateLatest()) return;
            if (Agents.next) Agents.goNeeds();
            else if (Island.panel !== "notifications") Island.open("notifications", "", "key");
        }
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "clipboard"
        description: "Clipboard history"
        onPressed: Clipboard.toggle("all")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "clipboard-pins"
        description: "Clipboard: pinned entries"
        onPressed: Clipboard.toggle("pinned")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "record"
        description: "Screen recording: set up, or stop"
        onPressed: Clipboard.recordKey()
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "record-pause"
        description: "Screen recording: pause or resume"
        onPressed: Clipboard.togglePause()
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "power"
        description: "Power menu: lock, sleep, log out, restart, shut down"
        onPressed: Island.toggle("power", "", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "logout"
        description: "Power menu, on Log Out"
        onPressed: Island.requestPower("logout")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "launcher"
        description: "Launcher: apps, windows, actions, a calculator"
        onPressed: Island.toggle("launcher", "", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "settings"
        description: "Settings"
        onPressed: Island.toggle("settings", "", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "themes"
        description: "Themes"
        onPressed: Island.themes("themes")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "wallpapers"
        description: "Wallpapers"
        onPressed: Island.themes("wallpapers")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "kura"
        description: "Find a file (Shiori)"
        onPressed: Island.toggle("kura", "", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "system"
        description: "System: CPU, memory, GPU, updates"
        onPressed: Island.toggle("system", "", "key")
    }
    GlobalShortcut { appid: "kuwai"; name: "island-peek"; description: "Open or close the expanded island for keyboard access"; onPressed: Island.togglePeekKeys() }
    GlobalShortcut { appid: "kuwai"; name: "island-unhide"; description: "Show hidden island capsules"; onPressed: Island.unhide() }
    // Super+Ctrl+Alt+I: the mini notch ⇄ everything (workspaces, time, status).
    GlobalShortcut { appid: "kuwai"; name: "island-style"; description: "Island: minimal ⇄ everything"; onPressed: {
            if (Quickshell.screens.length > 1 && Screens.focusedName) {
                const cur = Settings.islandFor(Screens.focusedName);
                Settings.setIslandScreen(Screens.focusedName, "look", cur.rest === "full" ? "minimal" : "full");
            } else {
                Settings.set("islandTucked", false);
                Settings.set("islandRest", Settings.islandRest === "full" ? "minimal" : "full");
            }
        } }
    GlobalShortcut { appid: "kuwai"; name: "island-tuck"; description: "Tuck the island away / bring it back"
        onPressed: {
            if (Settings.bar === "island") {
                if (Quickshell.screens.length > 1 && Screens.focusedName) {
                    const cur = Settings.islandFor(Screens.focusedName);
                    Settings.setIslandScreen(Screens.focusedName, "look", cur.tucked ? (Settings.islandRest === "full" ? "full" : "minimal") : "hidden");
                } else Settings.set("islandTucked", !Settings.islandTucked);
            }
            else Hyde.toggleWaybar();
        }
    }
    GlobalShortcut { appid: "kuwai"; name: "caffeine"; description: "Caffeine: prevent sleep"; onPressed: Caffeine.toggle() }
    GlobalShortcut { appid: "kuwai"; name: "kuu"; description: "Kuu: start listening, or stop everything"; onPressed: KuuLive.toggle() }
    GlobalShortcut { appid: "kuwai"; name: "caffeine-stay"; description: "Stay awake: keep the screen on and unlocked"; onPressed: Caffeine.toggleStay() }
    GlobalShortcut {
        appid: "kuwai"
        name: "updates"
        description: "Software Update: review and install"
        onPressed: Island.toggle("updates", "", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "keys"
        description: "Keyboard shortcuts"
        onPressed: Island.toggle("keys", "", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "modes"
        description: "Desktop modes, in the launcher"
        onPressed: Island.openWith("mode ")
    }
    // Hold Super (kuwai.automation): open and keep it, never toggle; close on
    // a tap of Super, or as Super comes up after a shortcut held with it.
    // The switcher (services/Switcher): kuwai sends these from Alt+Tab,
    // Alt+`, Super+Alt+` (Shift: back) and the moment Alt comes back up.
    GlobalShortcut { appid: "kuwai"; name: "emoji"; description: "Emoji (the launcher's : mode)"; onPressed: Island.openWith(":") }
    GlobalShortcut { appid: "kuwai"; name: "glyphs"; description: "Nerd Font glyphs (the launcher's ; mode)"; onPressed: Island.openWith(";") }
    GlobalShortcut { appid: "kuwai"; name: "note"; description: "Quick note (a line in ~/Notes/inbox.md)"; onPressed: Island.openWith("note ") }
    GlobalShortcut { appid: "kuwai"; name: "notes"; description: "Notes: the scratchpad (~/Notes, Ctrl+E hands it to Neovim)"; onPressed: Notes.toggle("") }
    GlobalShortcut { appid: "kuwai"; name: "remind"; description: "Remind me (\"in 20m tea\", \"at 5 call mum\")"; onPressed: Island.openWith("remind me ") }
    GlobalShortcut { appid: "kuwai"; name: "switch-next"; description: "Windows: next (hold Alt)"; onPressed: Switcher.press("next") }
    GlobalShortcut { appid: "kuwai"; name: "switch-prev"; description: "Windows: previous"; onPressed: Switcher.press("prev") }
    GlobalShortcut { appid: "kuwai"; name: "switch-ws"; description: "Windows on this workspace (hold Alt)"; onPressed: Switcher.press("ws") }
    GlobalShortcut { appid: "kuwai"; name: "switch-ws-prev"; description: "Windows on this workspace: previous"; onPressed: Switcher.press("ws-prev") }
    GlobalShortcut { appid: "kuwai"; name: "switch-app"; description: "Windows of this app"; onPressed: Switcher.press("app") }
    GlobalShortcut { appid: "kuwai"; name: "switch-app-prev"; description: "Windows of this app: previous"; onPressed: Switcher.press("app-prev") }
    GlobalShortcut { appid: "kuwai"; name: "switch-minimized"; description: "Pick a minimized window to restore"; onPressed: Switcher.beginMinimized() }
    GlobalShortcut { appid: "kuwai"; name: "switch-commit"; description: "Windows: switch (Alt released)"; onPressed: Switcher.commit() }
    GlobalShortcut { appid: "kuwai"; name: "switch-cancel"; description: "Windows: cancel"; onPressed: Switcher.cancel() }
    GlobalShortcut {
        appid: "kuwai"
        name: "keys-open"
        description: "Shortcuts palette: open and keep (hold Super)"
        onPressed: {
            if (!Island.panel && !Island.notchMenu && !Island.peekKeys && !Island.authShowing && !Notifs.centerOpen
                    && !Assistant.open && !Saver.showing && !Saver.locked && !Saver.screensOff)
                Island.open("keys", Screens.focusedName, "key");
        }
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "keys-close"
        description: "Shortcuts palette: close"
        onPressed: if (Island.panel === "keys") Island.close()
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "calendar"
        description: "Calendar"
        onPressed: Island.toggle("calendar", "", "key")
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "meeting"
        description: "Meeting: now and past meetings"
        onPressed: Meeting.toggleByKey()
    }
}
