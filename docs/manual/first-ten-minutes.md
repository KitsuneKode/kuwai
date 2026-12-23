# Your first ten minutes

You have installed kuwai, logged out and chosen **kuwai** at login. A small black shape sits at the top of the screen with the time in it. That is the island. Almost everything starts there.

## Open something

Press `Super+A` and type. The launcher finds apps, open windows, files and settings. Press `Enter` to open the first result.

It also does sums. Type `=1440*1.25` and press `Enter` to copy the answer.

`Super+T` opens a terminal. `Super+Q` closes the window you are in.

## Move around

| To do this | Press |
| --- | --- |
| Go to the window on the left | `Super+←` |
| Go back to the last window | `Alt+Tab` |
| Go to workspace 3 | `Super+3` |
| Take the window with you | `Super+Shift+3` |
| See every workspace at once | `Super+Tab` |

## Find any shortcut

Hold `Super` for a moment, or press `Super+/`. Type what you want to do, such as `screenshot`, and press `Enter` to run it. You don't have to remember anything else on this page.

To change a shortcut, press `Super+Ctrl+I` for Settings and choose **Shortcuts**.

## Make it yours

- **Wallpaper and colours:** `Super+Shift+T`, pick a theme, press `Enter`.
- **Dark or light:** Settings → **Appearance**.
- **Text too small:** Settings → **Accessibility & Motion** → **Text Size**.
- **Keyboard layout:** `kuwai keyboard us,de` sets two. `kuwai keyboard --switch alt-shift` picks the keys that switch between them.
- **Wi-Fi, Bluetooth and sound:** `Super+Ctrl+Space`.

## Meet your agents

Run `kuwai demo` for a 45-second tour with pretend agents. Nothing real is touched. When you're ready to connect your own, read [Your coding agents](agents.md).

## Check that all is well

```sh
kuwai doctor
```

It checks the session, notifications, services and hardware. Each problem comes with the line that fixes it. If something looks wrong and the doctor is happy, see [Something broke](something-broke.md).
