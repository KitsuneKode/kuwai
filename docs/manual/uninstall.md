# Remove kuwai

```sh
~/.local/share/kuwai/install.sh --uninstall
```

This puts back the files and services kuwai replaced. Add `--dry-run` to see what it would do first.

Log out and choose your old session.

## What stays

Your settings in `~/.config/kuwai`, your notes, and kuwai itself in `~/.local/share/kuwai`, in case you come back.

## Remove every last file

Run only the lines for the parts you installed. The last two delete things for good.

```sh
sudo /usr/local/lib/kuwai/current/system/session --undo    # the entry on the login screen
kuwai auth unpin                                           # the password prompt
sudo /usr/local/lib/kuwai/current/greeter/install --undo   # kuwai's login screen, if you installed it
sudo /usr/local/lib/kuwai/current/system/tune/install --undo       # the system tuning, if you installed it
sudo /usr/local/lib/kuwai/current/system/install --undo    # alarms that wake the machine, if you installed them
sudo /usr/local/lib/kuwai/current/system/plymouth/install --undo   # the start-up picture, if you installed it
sudo rm -rf /usr/local/lib/kuwai
rm -rf ~/.local/share/kuwai ~/.config/kuwai
```

The packages stay too. Your other programs may use them.
