# Display: presets, HDR, 10-bit, and calibration

Display presets control refresh rate, colour pipeline, and HDR separately from desktop look modes (`kuwai mode`). Source: `hypr/kuwai/display.lua`, `shell/services/Display.qml`, and `Controls → Display`.

## Presets

| Preset | What it changes |
| --- | --- |
| **Everyday** | Each screen runs at the refresh rate configured in `monitors.lua` |
| **Accurate** | Holds Night Shift off, disables direct scanout so colour runs through the shader pipeline, and loads a measured ICC profile if present |
| **Movie** | Prefers a supported rate such as 120 Hz for even 24/30/60 fps cadence (video keeps VRR off) |
| **Gaming** | Applies the gaming look mode (no blur, shadows, or animations; tearing allowed) and restores your previous look on exit |
| **Battery** | Drops the built-in panel to its lowest refresh rate (60 Hz) |

Switch presets from `Controls → Display`, the island quick shelf, or the CLI (`kuwai display everyday|accurate|movie|gaming|battery`, `kuwai display list`).

### Automatic switching

This happens only while you are on **Everyday**. Pick any other preset to stop it.


- An open colour-critical app (Krita, GIMP, Inkscape, Darktable, Kdenlive, Blender, Figma; extend `K.colour_apps` in `user.lua`) switches to **Accurate** until the last one closes.
- Running on battery switches to **Battery** unless a colour app is open.
- A film never changes a screen's refresh rate, VRR or HDR: pick **Movie** yourself for 120 Hz ([ADR-013](../decisions/ADR-013-fullscreen-without-modesets.md)).

## HDR

In Controls → Display, find the screen by connector name. The row separates
reported HDR support, a requested mode and PQ or HLG metadata actually read
from the connector. A 10-bit format alone says nothing about HDR. The island
badge needs positive output metadata. An unreadable signal stays unknown.

Set the monitor's own HDR mode to Auto. Try HDR on one screen at a time.
Keep it within 16 seconds if the picture and ordinary text look right.
The button waits for HDR metadata. Otherwise let it return to SDR, even
if the shell has stopped responding. A compositor reload abandons a trial.
To switch screens, turn the current choice off first.

```sh
kuwai display hdr on DP-3
kuwai display hdr keep ID
kuwai display hdr off
```

Replace ID with the number printed by the first command. The CLI relies on
your visual confirmation. It can keep a preview even if the signal cannot
be read. Confirmed choices persist for the matching connector and screen.
Leave HDR off for ordinary SDR work. Turn it on before starting a game or
mpv, or reload a browser page after switching. Check the game's HDR option
separately. Turn HDR off again when finished. Color work holds it off.

The preview uses the screen's EDID primaries, pauses its SDR ICC transform
and retains its configured SDR white level and brightness multiplier. The
Acer configuration uses 140 nits for SDR white. This is a requested value.
Use a meter to verify it. Disable dimming and warmth for the comparison.

Automatic HDR remains disabled under [ADR-013](../decisions/ADR-013-fullscreen-without-modesets.md).
This system has retrained the external link on switches, and fullscreen
alone cannot identify an HDR frame. Without HDR, mpv can tone-map to SDR.

The notch shows an `HDR` indicator when the screen is really receiving HDR (PQ or HLG) or when an HDR preset is active.

## 10-bit output

To enable 10-bit colour on a monitor without shifting the desktop out of sRGB, set `bitdepth = 10` together with `cm = "srgb"` in `~/.config/kuwai/hypr/monitors.lua`. If a fullscreen game or video renders black on your GPU/panel combination, switch back to `bitdepth = 8`.

## Calibration

- **By eye:** `kuwai display calibrate [SCREEN]` displays eight full-screen test patterns at native resolution (black level, white level, gamma, gradients, sharpness, uniformity, glow, white point) under **Accurate** and restores your preset when you press `q`.
- **Measured (colorimeter):** `kuwai display profile` prints each monitor's ICC path (`~/.local/share/kuwai-data/icc/<screen>.icc`) and the ArgyllCMS commands (`dispcal`, `targen`, `dispread`, `colprof`) to generate one. Profiles load automatically when **Accurate** is active.

## Night Shift

Night Shift is manual by default (`Controls → Night Shift` starts `hyprsunset` automatically). Enable scheduled sunset-to-sunrise warmth with `kuwai feature night_light on` (optionally set `K.night` latitude/longitude in `user.lua`). **Accurate** holds Night Shift off automatically.
