# Something broke

Start with this. It finds most problems and prints the line that fixes each one:

```sh
kuwai doctor
```

If you can't see a terminal, press `Super+T`. It opens one even when kuwai fails to load.

## The island is gone or stuck

Press `Super+Ctrl+Alt+Backspace`. It starts the island again and your windows stay open. `kuwai restart` does the same from a terminal.

If the island fails five times in a row, a small window opens by itself. It can start the island again, go back to the version before, or show what went wrong.

## The computer is slow

Type `slow` in the launcher and pick **Why is my computer slow?**, or open it from the bottom of the System panel. `kuwai slow` gives the same answer in a terminal.

kuwai looks four times in about five seconds, so one short peak is never blamed on a program. Then it says the likeliest cause:

| What it finds | What the button does |
| --- | --- |
| Memory is nearly full, and who holds the most | Shows that app in Activity, where you can stop it |
| One program, several programs or many builds keep the processor busy | Shows them in Activity |
| Many agents work at once | Opens your agents |
| The processor slows itself down because of heat | Shows what is working, or leaves the performance mode for Balanced |
| The power mode saves energy | Switches to Balanced, then looks again |
| The disk is nearly full | Opens Cleanup |
| An update or indexing runs in the background | Shows it. It passes by itself |
| A screen is plugged into the other graphics card | Opens the graphics settings |

Under it are the last slow moments, with their cause. They come from the times you asked, from long memory shortages and from half a minute of heat. kuwai notices the last two with readings it takes anyway, so nothing extra runs in the background. The list stays on this computer and keeps the newest 20.

## Too much memory is in use after logging in

Open **Settings → Power** and scroll to **Starts when you log in**, or type `kuwai startup`. It lists the services you added, what each uses now, and a switch. A switch counts from your next login: nothing is stopped now, and you can turn it back on the same way.

In the System panel, **Kept ready** is memory nothing uses. Linux holds it back for sudden needs, and most tools, `free` and btop included, count it as in use.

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
