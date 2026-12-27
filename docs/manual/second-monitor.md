# Use a second monitor

Plug it in. kuwai uses its best mode and puts it beside the first one. The first time, the notch asks whether this screen should sit on the left, on the right, or show the same picture. What you choose goes back by itself after 16 seconds unless you keep it, and it is remembered for the next time you plug that screen in.

## Text is too big or too small

Open Settings with `Super+Ctrl+I`, choose **Displays**, and change **Scale**. If the screen goes wrong, wait: the old setting comes back after 16 seconds unless you keep the new one.

The same from a terminal:

```sh
kuwai screen list              # the name of each screen, such as DP-3
kuwai screen DP-3 scale 1.5
kuwai screen DP-3 confirm      # keep it; without this it goes back after 16 seconds
kuwai screen DP-3 rate 144
kuwai screen DP-3 reset        # undo your changes to this screen
```

## The screens are the wrong way round

Move this screen to the other side, or make it show the same picture as the first:

```sh
kuwai screen DP-3 left         # or right
kuwai screen DP-3 above        # or below, centered on the other screens
kuwai screen DP-3 mirror       # the same picture
kuwai screen DP-3 extend       # a screen of its own again
kuwai screen DP-3 confirm      # keep it
```

For more than two screens, say where each one sits in `~/.config/kuwai/hypr/monitors.lua`. Use the names from `kuwai screen list`. This puts the laptop to the right of a 2560-wide monitor:

```lua
hl.monitor({ output = "DP-3", mode = "preferred", position = "0x0", scale = "auto" })
hl.monitor({ output = "eDP-1", mode = "preferred", position = "2560x0", scale = "auto" })
```

Save the file, then run `kuwai reload`. Updates never overwrite it.

Run `kuwai display report` to find stretches of an edge with no screen opposite. Distances are in logical pixels after rotation and scaling. Settings → Displays → Arrangement offers Above and Below for a stack.

## Move between screens

| To do this | Press |
| --- | --- |
| Go to the next screen | `Super+Alt+.` |
| Send this window there | `Super+Shift+.` |
| Send every window of this workspace there | `Super+Ctrl+.` |

Use `,` instead of `.` for the previous screen.

If an edge stops the pointer, keep pushing toward the other screen. A touch alone leaves it where it is. This works across a step in height or width. The middle of the top edge stays free for the notch. Turn it off in **Settings → Mouse & Trackpad → Slide onto the next screen**.

When you drag a window, pause at the uneven edge for a moment to carry it across. A quick release still snaps a floating window. Selections, resizes, a pointer captured by an app, full-screen games and films, and the lock screen keep their usual edges. The switch has no effect at login.

The shortcuts keep a floating window’s size in desktop units. If it cannot fit, kuwai shrinks it and remembers its size for the trip back, until you resize it. Panels you open by keyboard follow focus. Hyprland lays out the tiles and tells apps which scale to draw at. It can stretch the old frame during the move. If text stays blurry, check whether the app supports fractional scaling or is running through XWayland.

## Pictures and recordings

On one screen, a screenshot keeps that screen’s pixels. Across two, the sharper screen sets the scale. A window screenshot can include the part beyond the edge. A region or window recording keeps the screen showing the largest part of your selection and trims the right or bottom edge when the encoder needs an even size. Select within one screen to keep the whole scene. Reaper’s follow-screen mode is separate.

## What macOS still offers, in rough order of everyday use

1. [Drag the display rectangles](https://support.apple.com/guide/mac-help/mh40768/mac) to set the exact offset in Settings.
2. [Choose the main display](https://support.apple.com/guide/mac-help/mh40768/mac) separately from its position.
3. [Extend the desktop onto an iPad](https://support.apple.com/en-us/102597) with Sidecar.
4. [Use one keyboard and pointer](https://support.apple.com/en-us/102459) across nearby computers and tablets.

## Brightness doesn't work

External monitors need the `ddcutil` package and a monitor with DDC/CI turned on in its own menu. Then open Controls with `Super+Ctrl+Space` and choose **Scan again** under Brightness.

Refresh rate, HDR and colour are in [Display](display.md).
