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

## Go back

```sh
kuwai rollback
```

This returns kuwai to the version before the last update. Your settings and notes stay. It does not change Arch packages.

To take back the last Arch update instead, choose **Undo the last update** in Software Update, or run `kuwai update undo`. You see every package and what to expect before anything changes.

## What each command touches

| Command | kuwai | Arch packages | Your settings |
| --- | --- | --- | --- |
| Software Update | No | Yes | No |
| `kuwai update undo` | No | Back to the versions before the last update | No |
| `kuwai update-self` | Yes | No | Converted if the new version needs it |
| `kuwai rollback` | Yes | No | Converted back |

The details are in [Updates](updates.md).
