# Input: Trackpad, Mouse, and Keyboard

This document maps every trackpad gesture, mouse action, island pointer/wheel
handler, and shortcut group in kuwai against macOS, Windows 11, and GNOME/niri,
marks conflicts, duplicates, gaps, and undiscoverable actions, and proves which
trackpad and mouse capabilities Hyprland 0.57.2 supports from its shipped Lua
stubs (`/usr/share/hypr/stubs/hl.meta.lua`) and headers (`/usr/include/hyprland/src/`).

## 1. Complete input map

Status tags:
- **Covered** — works out of the box and matches user expectation.
- **Duplicate** — two or more bindings trigger the same action (intentional aliases or redundant chords).
- **Conflict** — competes with an app or platform convention.
- **Gap** — missing compared to macOS / Windows 11 / GNOME / niri.
- **Undiscoverable** — implemented in code, not shown in `Super+/` or Settings.

### A. Trackpad gestures

| Action | kuwai (`hypr/kuwai/input.lua`, `swipe.lua`) | macOS | Windows 11 | GNOME / niri | Status |
| --- | --- | --- | --- | --- | --- |
| Switch workspace | 3-finger horizontal (`workspace`, live) | 3/4-finger swipe left/right | 4-finger swipe left/right | 3-finger horizontal (GNOME/niri) | **Undiscoverable** (not in `Super+/`) |
| Mission Control / Overview | 3-finger vertical up (`swipe.pull`, live-following) + 4-finger pinch-in (toggle) | 3/4-finger swipe up | 3-finger swipe up | 3-finger swipe up | **Duplicate** (3fg up + 4fg pinch-in) · **Undiscoverable** |
| Show desktop / expose | None (pinch-out floats window) | Thumb + 3 fingers spread | 3-finger swipe down | None (niri overview) | **Gap** (no dedicated show-desktop; Mission Control covers window overview) |
| Volume adjust | `Alt` + 3-finger vertical (`swipe.slider`, reversible); 3-finger vertical when `overview` off | — (keys / Control Center) | Optional 3/4-finger custom | — | **Undiscoverable** |
| Brightness adjust | 4-finger vertical (`swipe.slider`, reversible) | — | Optional custom | — | **Undiscoverable** |
| Scroll column tape | 4-finger horizontal (`scroll_move`, live) | — | — | 3-finger horizontal (niri) | **Undiscoverable** |
| Float / tile active window | 3-finger pinch-out (float) / pinch-in (tile) | — | — | — | **Undiscoverable** |
| Fullscreen / maximize | `Super` + 4-finger up (fullscreen) / down (maximize) | — | — | — | **Undiscoverable** |
| Toggle scratchpad | `Alt` + 4-finger pinch (`special`) | — | — | — | **Undiscoverable** |
| Live cursor zoom | `Super` + 4-finger pinch (`cursor_zoom`, live) | Accessibility zoom | — | — | **Undiscoverable** |
| Two-finger back / forward | Native Wayland 2fg horizontal scroll (`wl_pointer::axis`); Firefox/Zen via `MOZ_ENABLE_WAYLAND=1`, Chromium needs `TouchpadOverscrollHistoryNavigation` | 2-finger swipe left/right | 2-finger swipe in Edge/browsers | Native Wayland in Firefox/Epiphany | **Gap** (Chromium flag not documented/verified, no user visibility) |
| Three-finger drag (move window / select) | `input.touchpad.drag_3fg` exists in Hyprland 0.57, unset (0) | Accessibility → 3-finger drag | — | — | **Gap** (conflicts with 3fg swipe if enabled; expose as opt-in with note) |
| Tap-and-drag / drag lock | libinput defaults; not exposed in Settings | Trackpad → Dragging | Touchpad → Tap twice and drag | Settings → Tap and Drag | **Gap** (not configurable) |
| Palm rejection / typing guard | `disable_while_typing = true` hardcoded; custom Lua gestures lack typing-cooldown guard | Always on | Touchpad sensitivity | Always on | **Gap** (no Lua gesture typing cooldown, no toggle) |
| Per-device speed & scroll | Global `sensitivity` + `accel_profile` shared by mouse and touchpad; only `touchpad.scroll_factor` split | Separate Trackpad & Mouse panes | Separate Touchpad & Mouse panes | Separate Touchpad & Mouse panes | **Conflict / Gap** (mouse `-0.5` flat slows trackpad; external trackpad gets mouse speed) |

### B. Mouse actions (compositor + island)

| Action | kuwai (`binds.lua`, `IslandRest.qml`, `IslandSurface.qml`, `Capsules.qml`, `DropShelf.qml`, `Overview.qml`) | macOS | Windows 11 | GNOME / niri | Status |
| --- | --- | --- | --- | --- | --- |
| Drag window to move | `Super + Left drag` (`mouse:272`), `Super + Z` | Titlebar drag | Titlebar drag | `Super + Left drag` | **Covered** · **Undiscoverable** |
| Drag window to resize | `Super + Right drag` (`mouse:273`), `Super + X`, border grab (`resize_on_border`, 15 px) | Window edges | Window edges | `Super + Middle/Right drag` | **Covered** |
| Maximize / restore window | `Super + Middle click` (`mouse:274`) | Double-click titlebar | Double-click titlebar | Double-click titlebar | **Undiscoverable** |
| Fit all columns | `Super + Alt + Middle click` (`mouse:274`) | — | — | — | **Undiscoverable** |
| Switch busy workspace | `Super + Scroll` (`mouse_up`/`mouse_down`) | — | — | — | **Undiscoverable** |
| Scroll column tape | `Ctrl + Alt + Scroll` | — | — | `Mod + Scroll` (niri) | **Undiscoverable** |
| Resize window width | `Super + Alt + Scroll` | — | — | — | **Undiscoverable** |
| Zoom at cursor / reset | `Alt + Shift + Scroll` / `Alt + Shift + Middle click` | `Ctrl + Scroll` (Accessibility) | Magnifier | — | **Undiscoverable** |
| Middle-click paste / close | `misc.middle_click_paste = true`; groupbar `middle_click_close = true`; Overview card middle-click closes | Middle-click tab close | Middle-click tab/taskbar close | Primary paste + tab close | **Covered** |
| Thumb buttons (Back / Forward) | Unbound (passed straight to apps) | Back/Forward or Mission Control (via Logi/BTT) | Back/Forward in apps | Back/Forward in apps | **Gap** (no option for workspace/overview or per-app remap) |
| Wheel tilt (horizontal scroll) | Unbound (`mouse_left` / `mouse_right` passed to apps) | Horizontal scroll | Horizontal scroll | Horizontal scroll | **Gap** (no optional column/workspace tilt mode) |
| Wheel on the notch | Turns through what’s live; Settings can make it the volume instead | — | Wheel on taskbar volume (EarTrumpet / tray) | Wheel on top bar volume indicator | **Gap** (physical wheel on notch does nothing) |
| Wheel on workspace pills | `Capsules.qml` steps workspaces (1 notch = 1 workspace; touchpad 1 flick = 1 step) | — | — | Wheel on top bar / workspace indicator | **Covered** · **Undiscoverable** |
| Notch drag / click / right-click | Click opens hover/activity; drag down opens panel; drag left/right detaches music or restores hidden pills; right-click opens notch menu; card drag-up or right-click dismisses | Click menu bar items | Click/right-click taskbar | Click top bar | **Covered** · **Undiscoverable** |
| Drag file onto the notch | `IslandSurface.qml` (`notchDrop`) + `DropShelf.qml` (`Keep`, `Copy text`, `Send to phone`, `Annotate`) | Dropover / NotchNook | — | — | **Covered** (keep unblocked) |
| Drag floating window to edge to tile | Sides fill half, corners a quarter, the top all of it; an outline shows where it will land, and pulling the window away gives it its own size back (`hypr/kuwai/mouse.lua`, `shell/modules/osd/SnapPreview.qml`) | macOS Sequoia edge tile | Snap Layouts (left/right/top edge) | Edge tiling (left/right/top) | **Covered** |
| Double-click title / gap | Groupbar has titles only in tabbed groups; no double-click on gap or title | Double-click titlebar zooms | Double-click titlebar maximizes | Double-click titlebar maximizes | **Gap** (no double-click on empty gap / `Super` double-click) |
| Hot corners | None | System Settings → Hot Corners (4 corners) | — | Top-left Activities corner | **Gap** (add opt-in, off by default) |

### C. Keyboard shortcuts (~290+ binds across `binds.lua`, `extras.lua`, `voxtype.lua`, `automation.lua`, `keys.lua`)

| Group | Count | kuwai highlights | macOS | Windows 11 | GNOME / niri | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Essentials / Starter | 8 pinned in `ESSENTIALS` (out of ~290 binds) | `Super+A` Launcher, `Super+N` Notifs, `Super+/` Keys, `Super+Ctrl+Return` Notch focus, `Super+Shift+BackSpace` Dismiss | Spotlight `Cmd+Space`, `Cmd+Tab`, `Cmd+Q/W/C/V` | `Win`, `Alt+Tab`, `Win+V`, `Win+Arrows` | `Super`, `Alt+Tab`, `Super+PgUp/Dn` | **Gap** (newcomers see ~290 binds; need a curated < 40 Starter set first) |
| Windows | ~28 | `Super+Q` / `Alt+F4` close, `Super+W` float, `Super+F`/`Super+F11` fullscreen, `Super+Shift+F` maximize, `Super+Arrows` focus, `Super+Shift+Arrows` move, `Super+Alt+Arrows` resize, `Super+Ctrl+S` resize mode, `Super+O` minimize | `Cmd+Q`, `Cmd+W`, `Cmd+M`, `Ctrl+Cmd+F` | `Alt+F4`, `Win+Arrows`, `Win+D` | `Alt+F4`/`Super+Q`, `Super+Up`, `Super+H` | **Duplicate** (`Super+Q` & `Alt+F4`; `Super+F` & `Super+F11`) · **Conflict** for Mac switchers (`Super+C/V/W/T/A/S/F/Z` are kuwai binds, not edit keys) |
| Switchers & Overview | ~12 | `Alt+Tab` all windows, `Alt+\`` & `Super+Ctrl+Tab` this workspace, `Super+Alt+\`` this app, `Super+Tab` / `Super+Ctrl+Up` Mission Control | `Cmd+Tab` apps, `Cmd+\`` app windows, `Ctrl+Up` Mission Control | `Alt+Tab`, `Win+Tab` | `Super+Tab` apps, `Super+\`` app windows, `Super` overview | **Duplicate** (`Alt+\`` & `Super+Ctrl+Tab`; `Super+Tab` & `Super+Ctrl+Up`) |
| Workspaces & Columns | ~60 | `Super+1..0` (+Shift/Alt), `Super+Ctrl+Left/Right` step, `Ctrl+Alt+Arrows` column nav, `Super+S` scratchpad, `Super+\`` drop-down console | `Ctrl+Left/Right`, `Ctrl+1..9` | `Win+Ctrl+Left/Right` | `Super+PgUp/Dn`, niri `Mod+H/L` | **Covered** (numbered 4–10 folded in `Super+/`) |
| Screens | ~18 | `Super+Alt+,/.` & `Super+Alt+Tab` screen focus, `Super+Ctrl+Alt+Arrows` move window/ws | — | `Win+Shift+Left/Right` | `Super+Shift+Arrows` | **Duplicate** (`Super+Alt+,/.` & `Super+Alt+Tab`) |
| Shell & Island | ~45 | `Super+A`, `Super+N` (+Shift/Ctrl/Alt), `Super+V`, `Super+Ctrl+I` Settings, `Super+/` Keys (or hold `Super` 0.9 s), `Super+Ctrl+Space` Controls, `Super+L` Lock, `Ctrl+Shift+Esc` System | `Cmd+Space`, `Ctrl+Cmd+Q` lock | `Win+N`, `Win+A`, `Win+V`, `Win+L`, `Ctrl+Shift+Esc` | `Super`, `Super+V`, `Super+L` | **Covered** (keyboard contract in `docs/KEYBOARD.md`) |
| Launch | ~14 | `Super+T` / `Super+Return` terminal, `Super+E` files, `Super+C` editor, `Super+Shift+B` browser | Spotlight | `Win+E` files | Custom | **Duplicate** (`Super+T` & `Super+Return`) |
| Capture & Hardware | ~35 | `Super+P` (+Alt/Ctrl/Shift) shots, `Print`, `XF86*` audio/media/brightness, `F7`/`F8` brightness, `Super+F6/F7/F8` media, `Super+Alt+=/−` zoom | `Cmd+Shift+3/4/5`, F-row media | `Win+Shift+S`, `PrtSc` | `PrtSc` | **Duplicate** (`XF86Audio*` & `Super+F6/F7/F8`; `XF86MonBrightness*` & `F7/F8`; `XF86AudioMicMute` & `Ctrl+Alt+M`) · **Conflict** (`F7`–`F10` override app F-keys unless `fKeys = plain`) |
| Dictation | ~12 | `F9` hold talk, `F10` tap send / hold command, `Super+Ctrl+D` toggle | Dictation key | `Win+H` | — | **Covered** (only when `voxtype` installed; `F9`/`F10` freed by `fKeys = plain`) |
| Mac Command-style editing | None | Not available | `Cmd+C/V/X/Z/A/S/F/T/W/R/Q`, `Cmd+Tab`, `Cmd+Space` | `Ctrl+C/V/...` | `Ctrl+C/V/...` | **Gap** (add one-switch terminal-safe `macKeys` preset on `keys.lua`) |

---

## 2. Hyprland 0.57.2 Capability Proofs

Every claim below is verified directly against Hyprland 0.57.2 (`v0.57.2`, commit `11cbc6c5`) shipped on this system.

| Capability | Possible on Hyprland 0.57.2? | Proof (exact source / stub) | Notes & limits |
| --- | --- | --- | --- |
| Per-device speed, acceleration, natural scroll, scroll factor (mouse vs touchpad vs external trackpad) | **Yes** | `/usr/share/hypr/stubs/hl.meta.lua:576-620` (`HL.DeviceSpec`: `name`, `sensitivity`, `accel_profile`, `natural_scroll`, `scroll_factor`, `left_handed`, `disable_while_typing`, `clickfinger_behavior`, `tap_to_click`, `tap_and_drag`, `drag_lock`, `drag_3fg`, `middle_button_emulation`, `tap_button_map`); `hl.meta.lua:692-710` (`HL.Device`) and `:918,928` (`hl.device`, `hl.get_devices()`). | Hyprland applies `hl.device({ name = dev.name, ... })` per named libinput device. External trackpads (e.g. Apple Magic Trackpad, USB/BT touchpads) are identified by name matching `touchpad\|trackpad\|magic.*trackpad` in `hl.get_devices()` and receive trackpad settings instead of mouse settings. |
| Libinput palm rejection & tap settings | **Yes** | `/usr/share/hypr/stubs/hl.meta.lua:1691-1703` (`HL.ConfigOpt.Input.Touchpad`: `disable_while_typing`, `natural_scroll`, `scroll_factor`, `middle_button_emulation`, `tap_button_map`, `clickfinger_behavior`, `tap_to_click`, `drag_lock`, `tap_and_drag`, `flip_x`, `flip_y`, `drag_3fg`); `/usr/include/hyprland/src/config/values/ConfigValues.hpp:187` (`input:touchpad:drag_3fg`). | `drag_3fg` (`0`=off, `1`=3-finger drag, `2`=4-finger drag) uses libinput's 3-finger drag; when `drag_3fg = 1`, 3-finger swipes are consumed by drag, so kuwai warns in Settings. |
| Scroll that never jumps (discrete vs high-res wheel & touchpad) | **Yes** | `/usr/share/hypr/stubs/hl.meta.lua:292,316,347` (`input.emulate_discrete_scroll`, `input.scroll_factor`, `input.touchpad.scroll_factor`), `hl.meta.lua:58` (`binds.scroll_event_delay`). | `emulate_discrete_scroll = 1` (default) smooths high-res wheels for standard apps while keeping discrete notches clean; `0` disables emulation for native high-res apps; `2` forces discrete for all. Separate `input.scroll_factor` (mouse) and `input.touchpad.scroll_factor` (touchpad) prevent one device from jumping when tuning the other. |
| Two-finger horizontal swipe back/forward in apps | **Yes (app-handled; compositor stays out of the way)** | `/usr/include/hyprland/src/managers/input/trackpad/TrackpadGestures.hpp:15-25` only handles libinput `SSwipeBeginEvent`/`SPinchBeginEvent` (3+ fingers); 2-finger scroll is delivered natively via `wl_pointer::axis` to the focused surface when `input.off_window_axis_events` does not drop it. `hypr/kuwai/env.lua:14-15` sets `MOZ_ENABLE_WAYLAND=1` and `ELECTRON_OZONE_PLATFORM_HINT=auto`. | Firefox/Zen support 2-finger swipe back/forward natively under Wayland. Chromium/Chrome/Brave support it when launched with `--enable-features=TouchpadOverscrollHistoryNavigation`. Hyprland itself cannot force 2-finger history swipe into apps that do not implement horizontal-axis overscroll, nor intercept 2-finger swipes without breaking horizontal scrolling. |
| Mid-way reversible gestures | **Yes** | `/usr/include/hyprland/src/managers/input/trackpad/gestures/ITrackpadGesture.hpp:10-37` (`begin`/`update`/`end`), `LuaFunctionGesture.hpp:8-13` (3-callback `{ start, update, finish }` with live delta and `cancelled`), plus built-in continuous gestures `WorkspaceSwipeGesture.hpp`, `ScrollMoveGesture.hpp`, `FloatGesture.hpp`, `FullscreenGesture.hpp`, `CursorZoomGesture.hpp`, `SpecialWorkspaceGesture.hpp`. | All built-in Hyprland gestures and kuwai's `swipe.pull` (Mission Control) and `swipe.slider` (Volume, Brightness) track every frame and reverse cleanly mid-gesture; `workspace_swipe_cancel_ratio = 0.2` lets horizontal workspace swipes cancel cleanly if pulled back. |
| No accidental gesture while typing | **Partial natively + Full for Lua gestures** | Libinput `input.touchpad.disable_while_typing = true` (`hl.meta.lua:340`) suppresses touchpad input during internal keyboard typing. For custom Lua gestures (`swipe.pull`, `swipe.slider`), `hl.on("input.keyboard.key", ...)` (`hl.meta.lua:11`) records the last key timestamp so gestures reject starts within a configurable cooldown (default 350 ms) after non-modifier typing, including on external keyboards where libinput DWT does not pair with the laptop touchpad. | Built-in C++ gestures (`workspace`, `scroll_move`, `float`) rely on libinput DWT (which pairs internal keyboard + touchpad automatically via udev quirks) and cannot be gated per-event in Lua without replacing them with custom handlers. |
| Mouse thumb buttons (`mouse:275`, `mouse:276`) & wheel tilt (`mouse_left`, `mouse_right`) | **Yes** | `hl.bind` accepts `mouse:275` (BTN_SIDE / Back), `mouse:276` (BTN_EXTRA / Forward), `mouse_left`, `mouse_right`, and `HL.BindOptions` (`hl.meta.lua:501-517`: `non_consuming`, `transparent`, `click`, `drag`, `device`). `hl.dsp.send_shortcut` (`hl.meta.lua:974`) forwards `Alt+Left`/`Alt+Right` to apps when needed for cheap per-app thumb routing. | Binding `mouse:275`/`mouse:276` globally consumes them unless forwarded; per-app mode forwards Back/Forward (`Alt+Left`/`Alt+Right`) to browsers, file managers, and editors while mapping other windows to workspace switching or Mission Control. |
| Drag floating window to edge to tile | **Yes (via `mouse:272` release / cursor-edge check + `general.snap`)** | `general.snap` (`hl.meta.lua:1513-1519`) snaps floating window edges live; `hl.get_cursor_pos()` + `hl.get_active_window()` + `hl.dsp.window.float` / `resize` / `move` / `fullscreen` (`hl.meta.lua:999-1021`) allow an opt-in edge-drop tile check when a floating window drag ends within the left/right/top screen edge margin. | Works cleanly for `Super+Left drag` (and CSD drags when `mouse:272` release fires). Left edge → left half, right edge → right half, top edge → maximize (bar and gaps stay). |
| Double-click on gap / title | **Partial (gap + `Super` double-click yes; CSD titlebar no)** | Hyprland has no server-side titlebars (except tabbed `groupbar`), so double-clicking a client-side titlebar is handled by the app itself. A non-consuming `mouse:272` bind (`hl.meta.lua:505-507`) can detect double-clicks on empty workspace gaps (no window under cursor) without stealing clicks from apps. | Opt-in (`gap-double-click`), off by default or configurable (Overview / Launcher / Off). |
| Hot corners | **Yes (off by default)** | `hl.get_cursor_pos()` + `hl.get_monitors()` + `hl.timer` (`hl.meta.lua:927,933,944`). Zero timer created when all four corners are `"off"` (0 % idle CPU). | Dwell delay (180 ms) + leave-margin hysteresis (32 px) prevents accidental retriggers. |
| Mac Command-style key set without breaking terminals | **Yes** | `hypr/kuwai/keys.lua` live bind-table layer + `hl.dsp.send_shortcut` (`hl.meta.lua:974`). | `Super+C/V/X/Z/Shift+Z/A/S/F/T/W/R` translate to `Ctrl+...` in normal apps and `Ctrl+Shift+C/V/T/W/F` in terminals (while `Ctrl+C/Z/D/R/A/E/W/U/K` remain untouched for shells/editors). `Super+Tab` switches windows; `Super+Space` opens Launcher; `Super+Ctrl+Q` locks. Single switch (`macKeys`), zero edits to `keys.tsv`, instant clean undo. |

## Draw gestures (opt-in)

In Settings → Mouse & Trackpad, enable Draw gestures. Hold right Ctrl alone
and move the pointer on one display. Pause for the guide. Go up for Clipboard,
left or right for the previous or next workspace, down then left for Launcher,
or down then right for Notifications. Release after the action appears. Return
to the ring or press Escape to cancel. Normal right-click and right-drag stay
with the application. This also works with one-finger pointer movement.

For one-handed use, enable Draw with Forward. Hold the mouse’s Forward
thumb button (BTN_EXTRA), move and release. This reserves Forward for drawing,
including short taps. Back and the right button keep their usual behavior.
Right Ctrl still works. Other Thumb buttons modes take precedence until you
choose Apps again. Switch Draw with Forward off to restore navigation. Both
drawing switches default to off.

Choose Change on a stroke to search keyboard actions or turn that stroke off.
An action that needs a held key cannot be assigned. Only the five original
palette entries run immediately. For other actions, release, then hold the
confirmation button. The prompt expires in six seconds. Changing focus, locking,
crossing displays or switching submaps cancels a stroke. Games detected by Kuwai
and fullscreen windows are excluded. Excluded windows matches comma-separated
parts of window classes without regard to case.

The settings are `drawGestures`, `drawForward`, `drawActions` (palette IDs
in ↑ ← → ↓← ↓→ order, empty string for off) and `drawIgnore`. The switch also
works with `kuwai set drawGestures true` and `kuwai set drawGestures false`.
No input device permissions are required. While drawing, global logical pointer
positions pass through Hyprland custom events and are visible to local socket
listeners. The recognizer retains up to 128 points in memory for this stroke.
