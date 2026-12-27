# Update or go back

kuwai and Arch Linux update separately.

## Update your system

Press `Super+Ctrl+Shift+U`. **Software Update** lists what is new, shows you what changed in AUR packages, and asks for your password once you start. It tells you if you need to restart.

## Update kuwai

```sh
kuwai version        # what you have
kuwai update-self    # get the newest release
```

It checks the release's signature, tests it, then restarts the island. If the new version doesn't start, the old one comes back by itself.

After the desktop updates, open **Software Update** and choose **Sync** if the login screen or password prompt is behind. You can also run `kuwai system sync`. This takes one authorization.

### Updating from 0.5.0

An interruption can leave 0.5.0 unable to finish the download. When upgrading to a release with the recovery fix, first run `kuwai setup --verify-only`. Open a terminal in the checked folder it prints and run `./bin/kuwai update-self` there as yourself. Keep that folder until the update finishes. If the power goes out, repeat that command from the same checked folder.

## Go back

```sh
kuwai rollback
```

This returns the desktop to the version before the last update. Your settings, notes, Arch packages and the signed system copy stay in place.

If the first boot stays black for 30 seconds, press `Ctrl+Alt+F3` and sign in. Run `~/.local/bin/kuwai greeter locked off`, then `~/.local/bin/kuwai rollback` once. Restart with `systemctl reboot` and sign in at the login screen.

To take back the last Arch update instead, choose **Undo the last update** in Software Update, or run `kuwai update undo`. You see every package and what to expect before anything changes.

## Put a saved machine back

```sh
kuwai export machine.json    # write this machine down
kuwai import machine.json    # on a new computer, or later on this one
```

`kuwai import` shows what differs in four groups: apps, screens, settings and shortcuts. Type the groups you want, or press Enter to leave everything alone. `kuwai import machine.json --dry-run` only shows the list.

- **You can go back.** kuwai first writes the machine as it is now beside the file, as `machine-before-….json`. Importing that one returns your screens, settings and shortcuts. Apps stay installed.
- **Screens** change only if you confirm within 15 seconds. What was saved for a screen that isn't connected waits until you connect it.
- **Some settings** start at the next sign-in. The list says which.
- **AUR packages, drivers and kernels are named, not installed.** Read how an AUR package is built first, with `kuwai pkg install NAME`. Drivers belong to the other computer.
- **A file somebody sent you** can't run anything or add a repository. Still, read the list before you say yes. Settings that would lock your computer later or show more of your messages come first.

The file names your apps and screens, including a screen's serial number when it reports one. It leaves out anything that looks like a password or a token. A file from a newer kuwai is refused until you update.

## What each command touches

| Command | kuwai | Arch packages | Your settings |
| --- | --- | --- | --- |
| Software Update | System files with **Sync** | Yes | No |
| `kuwai update undo` | No | Back to the versions before the last update | No |
| `kuwai update-self` | Yes | No | Converted if the new version needs it |
| `kuwai rollback` | Yes | No | Converted back |
| `kuwai import FILE` | No | Installs the saved ones, if you pick apps | The groups you pick |

The details are in [Updates](updates.md).
