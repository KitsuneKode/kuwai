# Something broke

Start with this. It finds most problems and prints the line that fixes each one:

```sh
kuwai doctor
```

If you can't see a terminal, press `Super+T`. It opens one even when kuwai fails to load.

## The island is gone or stuck

Press `Super+Ctrl+Alt+Backspace`. It starts the island again and your windows stay open. `kuwai restart` does the same from a terminal.

If the island fails five times in a row, a small window opens by itself. It can start the island again, go back to the version before, or show what went wrong.

## The password prompt, clipboard and island all misbehave

```sh
kuwai rescue
```

It restarts each of them. Your windows stay open.

## It broke after a kuwai update

```sh
kuwai rollback
```

That returns to the version you had before. See [Update or go back](update-or-go-back.md).

## It broke after a system update

Restart first. A new kernel or graphics driver needs it. If that doesn't help, open Software Update with `Super+Ctrl+Shift+U` and choose **Show log**.

## The screen is black after login

1. Press `Ctrl+Alt+F3` and log in with your name and password.
2. Run `kuwai rollback`.
3. Go back with `Ctrl+Alt+F1` or `Ctrl+Alt+F2`, and log in again.

You can also choose your old session at login. kuwai didn't change it.

## No notifications appear

Do Not Disturb may be on. `kuwai notifs dnd-off` clears it, and the mute that starts when you share your screen. If one app is still silent, restart that app.

## The internet is down

```sh
kuwai doctor --network
```

It checks Wi-Fi, router, DNS, internet and GitHub in that order. The first one that fails is the problem.

## The laptop won't sleep

```sh
kuwai sleep check
```

It names what is keeping it awake.

## A shortcut does nothing

`kuwai binds screenshot` lists the shortcuts with that word. If yours has changed, set it again in Settings → **Shortcuts**.

## Ask for help

```sh
kuwai report
```

It saves a report with private details removed. Read it, then attach it to [an issue](https://github.com/KitsuneKode/kuwai/issues).
