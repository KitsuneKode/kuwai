# ADR-013: Films and Fullscreen Without Modesets

- **Status:** Accepted
- **Date:** 2026-11-30
- **Supersedes:** the automatic Movie and automatic HDR parts of [ADR-003](ADR-003-display-presets-and-hdr-detection.md) §2.

## Context

The owner reported the Acer going black when a film started and again when it stopped, and the desktop not feeling smooth around fullscreen.

What the Hyprland log of the session showed:

- DP-3 was modeset 60 times in one session, alternating `2560x1440@120` and `@200`. That was automatic Movie: a focused player on an external screen took the 120 Hz preset after 1.2 s, and the screen went back to 200 Hz 2.5 s after the player lost focus or closed.
- Every DP-3 modeset is followed by a DRM hotplug event (the USB-C DP link retrains), and every config reload modesets DP-3 again even at the same rate: the 10-bit swapchain (`XR30`) fails to allocate on the primary backend each time, so the output is reconfigured. So on this screen any `reload_config` is a blackout of a second or more. Automatic Movie reloaded, and leaving a fullscreen game reloaded (`auto_game`).
- NVIDIA users report short blackouts when VRR engages or disengages on fullscreen. Under `vrr = 3`, an mpv window (content type `video`) turned VRR on at fullscreen and off at leaving it.
- Automatic HDR (`cm_auto_hdr = 2` armed on fullscreen video) switches the monitor in and out of HDR, another blank on most monitors. mpv already tone-maps HDR to SDR (`tone-mapping` in its config).

## Decision

1. **No automatic refresh-rate changes for playback.** `auto_display` keeps only the colour-app → Accurate and battery rules. Movie (120 Hz on external screens) stays as a preset the owner picks. A stored automatic Movie from before is cleared at load.
2. **VRR never toggles for video.** The monitors keep their own `vrr = 3`. The window rules turn VRR off for every window (`vrr-off`) and back on only for games (`vrr-games`, the `games` rule). There is no rule for video any more. A 24 fps film at 200 Hz shows 8 or 9 refreshes per frame, a 5 ms unevenness. Holding refresh still is worth that.
3. **No automatic HDR.** HDR is the explicit `kuwai display hdr` toggle (or a monitor rule). It is not armed by fullscreen.
4. **Leaving a fullscreen game reloads nothing.** Game effects go off through a window rule that matches `content = game, fullscreen = true`. It ends with the fullscreen state, with no global config change and no reload.
5. **The island hides with its own motion.** While it shrinks over a film, the notch stays on the overlay layer, and it drops under the window once the spring settles. A peek or an agent's question shows over a film only when `Settings.notifFullscreen` allows its rank on that screen.
6. **Nothing the shell opens dies with it.** The clipboard's "Open in mpv" (and Cider, YouTube Music, Vesktop, Zoom) goes through `Apps.run`, so it no longer runs inside `kuwai-shell.service`. The live wallpaper stops only processes whose pid file, start time, command line and `MPV_HOME` are its own (`lib/livewall_process.py`).

## Consequences

- Starting, pausing, seeking and leaving a film on DP-3 changes no output mode, VRR state or HDR state.
- Films at 200 Hz have a small, steady cadence error; picking Movie removes it, with one modeset when chosen and one when left.
- Any `reload_config` still blacks DP-3 out while the 10-bit format fails to allocate. That is the screen's `bitdepth = 10` trial, which is the owner's choice. Accurate (colour apps) and mode changes still reload.
- Tests: `tests/hypr/test_fullscreen_vrr.lua`, `tests/hypr/test_display_movie.lua`, `tests/hypr/test_shutdown_guard.lua`, `tests/test_livewall_mpv.py`, `tests/session/test_shell_unit.py`, rehearsal scenes `fullscreen/*`.
