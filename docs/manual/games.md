# Games

When a game is in front, kuwai hides the island and its hover strip on that
screen. The other screen keeps its controls. The desktop holds idle sleep,
keeps ordinary notices in the center and requests Performance on AC while
the game is active. Leaving the game releases the request. Your existing
Do Not Disturb, screen sharing and lock rules still apply.

- **Super+G** opens the game bar during play. Elsewhere it still groups windows.
  **Super+Ctrl+Alt+G** opens the bar anywhere. Press again to dismiss.
- **Super+Alt+G** or the System tile changes the choice for the foreground game.
  Select **Use automatic** in the bar to forget that override. For an unknown
  game, enter fullscreen first. Choices follow the app ID. Games sharing a
  generic ID such as gamescope share the same preference.
- **Screenshot** saves this screen to Pictures/Screenshots. **Clip 30 s** records
  the next 30 seconds of this screen without sound to Videos/Recordings.
  Switching away ends the clip. It includes anything visible on that screen.
  No recording buffer runs in the background. **Quit** asks again and sends
  a close request only to the same active game. Save progress first.
- Click the output name to cycle through available audio outputs. The volume
  buttons adjust the default output. The bar takes clicks inside its controls
  and leaves keyboard focus with the game. A game locking the pointer may
  require its own pause menu before you can click.
- Calls marked as incoming by their app can interrupt play. Add a sender by its
  exact notification name with `kuwai game allow "Mail"` and remove the
  exception with `kuwai game mute "Mail"`. This affects desktop notifications.
  Steam's own overlay has separate preferences.

## Steam launch options

For a Steam game, put this in Properties → General → Launch Options, with
`kuwai` accessible on Steam's PATH.

```sh
kuwai game run -- %command%
```

MangoHud shows frame rate, frame times and CPU/GPU statistics when it can
hook the game. The bar saves a limit and stats visibility for the next launch
with this wrapper. Steam's numeric App ID maps to `steam_app_<number>`. If
the game's actual app ID differs, pass the ID shown in the bar explicitly.

```sh
kuwai game run --app cs2 --gpu nvidia -- %command%
```

Use `--no-hud` for games that prohibit overlays. Use `--gpu default` to leave
GPU selection to the app. Auto requests NVIDIA when it renders this session.
The wrapper starts a weighted user scope when systemd is available. Run builds
in `kuwai batch -- COMMAND` to keep them in the low-priority slice. Existing
processes keep their own limits. No running game or compositor migrates GPUs.

For this laptop, launch from the Acer's workspace on AC. Check the active
output and scanout with `kuwai display report`. Use the game's own monitor
selector if it opens elsewhere. The internal panel crosses GPUs when NVIDIA
composes the desktop.

## Compatibility

The automatic path uses game content and known app IDs. A fullscreen page,
a video, the Steam library, a launcher or a filename ending in .exe is
insufficient. **Steam Big Picture** in the empty bar launches the installed
Steam client with its controller interface. Steam Input keeps its guide
button and bindings. A controller mapping to Super+G can show the bar.
The bar itself has no controller navigation.

Use `kuwai feature auto_game off` to stop automatic recognition. Explicit
choices still work. The older desktop-wide Gaming look and Display → Game
are manual presets. They can reload the desktop and pause dictation.
Foreground game mode never selects either of them.

See [Display](display.md) for HDR and [the hardware checklist](../research/2026-12-23-games-hdr.md)
for the real-panel test.
