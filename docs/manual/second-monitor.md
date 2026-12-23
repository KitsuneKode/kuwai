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

## Move between screens

| To do this | Press |
| --- | --- |
| Go to the next screen | `Super+Alt+.` |
| Send this window there | `Super+Shift+.` |
| Send every window of this workspace there | `Super+Ctrl+.` |

Use `,` instead of `.` for the previous screen.

## Brightness doesn't work

External monitors need the `ddcutil` package and a monitor with DDC/CI turned on in its own menu. Then open Controls with `Super+Ctrl+Space` and choose **Scan again** under Brightness.

Refresh rate, HDR and colour are in [Display](display.md).
