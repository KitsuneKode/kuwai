# Rendering and display checks

## Choose text for each density

**Settings → Appearance → Text rendering** defaults to Adaptive. An existing
explicit preference wins. In **Settings → Displays → Screen text**, choose a
mode for a particular output or select **Global** to follow Appearance again.
Overrides use connector names, so a different cable or GPU route can change
which override applies. Adaptive itself follows the window scale across ports.

| Mode | What changes |
| --- | --- |
| Standard | Native text with vertical hinting and the font's usual weight |
| Adaptive (default) | Medium weight for regular labels at or below 12 physical pixels after text scaling. Other sizes and weights keep Standard settings |
| Smooth | Requests unhinted outlines. The visible difference depends on the font and rasterizer |

All three keep the chosen typeface, tracking and optical size. The renderer
uses each window's device pixel ratio. The modes leave display resolution,
refresh rate and desktop layout alone. Changing scale changes how much fits
on screen. It cannot increase the panel's physical pixel density.

## Two QHD panels

Use `kuwai display report` for a read-only summary of the current modes,
dimensions, output formats and playback options. In a worktree with a
different shell running, use `env -u KUWAI_ROOT bin/kuwai display report`.
The JSON version accepts `--json`. The reported format describes the output
signal. The physical panel and its calibration need separate verification.

| Panel | Everyday | Adaptive captions at normal text size | Movie or SDR video |
| --- | --- | --- | --- |
| Acer XV272U X1 | 2560 × 1440 at 1× and 200 Hz, 5 ms per refresh | 11 and 12 px captions use medium weight | 120 Hz |
| Laptop beside the Acer | 2560 × 1440 at 1⅓× and 165 Hz, 6.06 ms per refresh | The same captions span about 15 and 16 physical pixels and keep regular weight | 165 Hz |
| Laptop alone | Same scale and 165 Hz | Same as docked | 60 Hz |

The Scale control offers 1⅓× even after switching away from it. This maps a
QHD panel to a 1920 × 1080 workspace. Displayed refresh intervals are budgets,
not observed frame delivery times. On the Acer, 120 Hz gives 5, 4 and 2 refreshes
per frame at exactly 24, 30 and 60 fps. The laptop lacks an exact multiple of
24 Hz. At 60 Hz its 24 fps playback alternates two and three refreshes per frame.
Fractional rates such as 23.976 fps can still drift.

The presets use supported modes at the configured resolution. The playback
choice moves to the external display when docking. Returning to the desktop
restores the configured rates, including custom choices. Existing bit depth,
layout and VRR policy come from the display rules. Test the same short clip
windowed and fullscreen before changing the monitor's own settings. Check
for a brightness or color jump on the physical panel.

## Match compatible apps

Enable **Apps use kuwai’s fonts** to synchronize generic interface and
monospace fonts. **App font smoothing** separately requests grayscale
antialiasing with light hinting. Existing apps may need reopening.
Turn smoothing off to restore the saved rendering preferences while keeping
font sync. Turn font sync off to restore the managed settings.

Run `bin/kuwai-fonts status` to inspect resolved families, rendering flags
and conflicting rules. Explicit document font requests stay outside kuwai's
generic aliases. A separate user rule may still redirect them. See the
[font sync details](../research/2026-12-19-cross-app-typography.md).

### Terminal contrast

For Kitty, copy `home/.config/kitty/kuwai-rendering.conf` alongside your
`kitty.conf` and add `include kuwai-rendering.conf` after existing rendering
options. This uses 1.7 gamma adjustment and 30 percent additional contrast,
and synchronizes redraws to the monitor. It leaves font, size, ligatures
and symbol maps alone. Compare light and dark text in a fresh terminal.
Remove the include to revert. Set `sync_to_monitor no` after the include
if scrolling latency matters more to you than tearing.

If an app requests a particular installed typeface, check its resolution
with `fc-match ':family=Inter'`. A rule substituting SF Pro for named fonts
can change client layouts. Keep such rules outside the active Fontconfig
directory if you want documents to use their requested faces. The generic
interface aliases and explicit document families can coexist.

## Edit color in SDR

In **Control Center → Display**, select **Accurate**, then a workflow.
All four choices suspend Night Shift, software dimming and HDR and request
the color-managed compositor path. By default the desktop
also suppresses fullscreen content-type hints that a monitor could use to
switch picture modes. Game mode retains those hints. Leaving the group restores the scheduled
warmth and saved dim level. A manual warmth override can revert to the schedule.

| Choice | Command | Use |
| --- | --- | --- |
| General | `kuwai display accurate` | Neutral desktop at configured rates |
| Design | `kuwai display design` | Same settings, with a reminder to preview web assets in sRGB |
| Photo | `kuwai display photo` | Same settings, with a reminder to respect embedded image profiles |
| SDR video | `kuwai display video` | Selects a supported rate for 24, 30 and 60 fps playback |
| Everyday | `kuwai display everyday` | Return to ordinary display automation |

Use `kuwai display profile` to find the expected ICC path for each screen.
Use a profile measured on that panel with the same display settings.
Run `kuwai display profile check panel.icc` to verify its RGB display
transform, then `kuwai display profile install DP-3 panel.icc` with the actual
connector name. The importer refuses ambiguous connected panels, saves an
existing unit profile alongside it with the suffix `.icc.previous` and
leaves model-wide fallbacks intact. Select Accurate again to request it.
`kuwai display calibrate DP-3` shows visual test patterns only.
**Settings → Displays** shows availability and selection. By default only
Accurate workflows select the profile. `kuwai screen DP-3 icc always` extends
selection to other SDR presets except Game. Use the name from
`kuwai screen list` and switch back with `kuwai screen DP-3 icc creator`.

Selection describes the requested configuration. Check actual output with
a colorimeter and a color-managed reference viewer. The presets cannot
certify a white point, gamut or transfer function. Choose the project and
export color spaces in the editor. Check the result in the target viewer.

## Video playback

For an existing mpv setup, check `bin/kuwai-video mpv --helpers-only --dry-run`.
With `--dry-run` removed this installs the profiles and selection script
without rewriting your main configuration. Check that your mpv configuration
includes `include=~~/kuwai-profiles.conf`. Open a new player after installation.
Kuwai reads the display preset at startup and when opening a file. An explicit
mpv profile takes priority. Use `KUWAI_VIDEO_PROFILE=off` to bypass selection.

Creator presets use neutral SDR settings without debanding or interpolation.
Movie uses display resampling without interpolation and has a lighter path
for integrated graphics. Game minimizes filtering. Match the screen with
`kuwai display movie` before opening the clip. Compare windowed and fullscreen
playback of the same known SDR material and inspect the player’s statistics.

## Compare hybrid graphics

Use `kuwai perf gpu` to identify which GPU renders the desktop and which
drives each output. A login started before sync tracking may show unknown.
Once the login build supports trials, `kuwai gpu sync stock` requests a
single login without the two Kuwai multi-GPU overrides. Use
`kuwai gpu sync workaround` to try the existing workaround or
`kuwai gpu sync cancel` to clear a pending trial. A preview alone cannot
change the login build. Neither command logs you out or switches the GPU.
A trial is consumed at the next login even if the second screen is disconnected.

Compare matched workloads with different case names in separate logins.
Keep the power source, outputs, applications and scaling fixed. The report
distinguishes frames with timestamps, completed timings with no presentation
timestamp and expired timing records. Untimed frames do not establish drops.

## Reproduce the rendering checks

From a development checkout, choose a new output directory.

```sh
out=$(mktemp -d)
bin/kuwai-render-check --wayland --compare-stems --out "$out/rendering"
```

The Xvfb run captures the same light and dark cards at 1×, 1.25×, 4/3×,
1.5× and 2× with software rendering. Open `sheet.png` at native size.
Inspect the stems and counters of small letters, the rounded corners,
icons, separators and both grayscale ramps. The 28 px clocks compare native
text on the left with curve rendering on the right. `measurements.json` records
the actual family, width, weight, dimensions and number of pixels that
differ from Standard at each scale. A larger difference is not a quality score.

With `--compare-stems`, separate processes try FreeType CFF stem darkening
alone and together with auto-hinter darkening. Each entry in `stems.json`
compares the same scale and text mode with its default FreeType run.
Zero means the setting made no visible difference in that sample.
The comparison leaves the session environment unchanged.

The optional Wayland step starts a private Hyprland session with three
outputs, reads each island window and stops the session. The two QHD outputs
request 200 Hz at 1× and 165 Hz at 1⅓×. The third exercises 2×. In `wayland.json`,
compare `windowScale` with `compositorScale`. The screen may report 2× at
4/3×. The `expectedPixels` field is calculated from the window geometry.
It does not measure the submitted Wayland buffer or the monitor's output.

For hardware testing in a dedicated session, `kuwai perf run editing --seconds 60`
attaches a small frame probe to each screen. Compare equal-length runs with
`kuwai perf compare`. A late callback exceeds 1.5 refresh intervals.
Presentation gaps use the subset of frames timed by the compositor.
Neither metric counts dropped frames in a video editor.
