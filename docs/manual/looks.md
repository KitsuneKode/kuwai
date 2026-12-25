# Looks: themes, wallpapers, live wallpapers, and screensavers

Open the picker with **`Super+Shift+T`** (Themes) or **`Super+Shift+W`** (Wallpapers), then press **`Ctrl+Tab`** to switch between *Themes · Wallpapers · Lock · Live · Screensaver*. Arrows choose, **`Space`** previews, **`Enter`** applies, **`Ctrl+D`** favourites a theme and **`Ctrl+R`** picks one at random. Typing filters. Everything here lives in your home directory and requires no root privileges.

## Standalone look engine (`kuwai look`)

kuwai includes its own palette and wallpaper engine, so HyDE is optional:

```sh
kuwai look list                          # list available themes
kuwai look theme kuwai-night             # apply a theme atomically
kuwai look set-wallpaper ~/Pictures/w.jpg # set wallpaper and extract palette
kuwai look mode theme|auto|dark|light    # switch colour derivation mode
kuwai look install <git-url> [slug]      # validate and install a user theme repo
kuwai look undo                          # revert to the previous look generation
```

Palette switches run WCAG 4.5:1 contrast checks and update the shell, Hyprland borders, and terminal colours together. Custom templates can be placed in `~/.config/kuwai/custom/templates/` and post-switch hooks in `~/.config/kuwai/custom/hooks/look-changed.d/`.

If HyDE is installed, kuwai continues to read HyDE themes and wallpapers alongside its own.

## Light and dark

*Settings › Appearance* has **Dark**, **Light** and **Time of day** (light between sunrise and sunset). The launcher has *Light appearance* and *Appearance by time of day*, and the command is `kuwai appearance dark|light|auto`. Apps that follow the desktop's colour scheme change with it, and so do the ones under [Apps that follow](#apps-that-follow); your theme and wallpaper stay as they are. The lock and login screens are always dark.

## Apps that follow

Terminals, editors, GTK and Qt apps, chat apps and command-line tools take their colours from the same theme. *Settings › Appearance › Apps that follow* lists the ones you have installed, each with a switch.

Most only get a theme file of their own. Some need to be told to read it, so kuwai adds **one line** to that app's settings file and tells you the first time it does. Turning the app off takes the line and the file away again. A settings file that is a link (a dotfiles manager, for example) is never changed; its row says so.

```sh
kuwai look app kitty off      # one app stops following
kuwai look undo-apps          # take back every line and file
```

## Pictures that come with kuwai

Seventeen pictures are there from the start, with nothing to download. They are in *Themes › Wallpapers*, in every theme.

| Picture | For | By | Licence |
| --- | --- | --- | --- |
| **Water eaves**, **Moon reeds**, **Paper fold** | day and night | kuwai | GPL-3.0-or-later |
| **Mountain** | day and night | Andy Betts, for KDE | CC BY-SA 4.0 |
| **Curves** | day and night | Jakub Steiner, for GNOME | CC BY-SA 3.0 |
| **Kanazawa** | day and night | Utagawa Hiroshige, 1857 | CC0 |
| **Mount Fuji**, **Susuki grass**, **Small waves** | day | Kamisaka Sekka, 1909–10 | CC0 |
| **Chikugo evening** | night | Yoshida Hiroshi, 1927 | CC0 |
| **Steppe night** | night | Arkhip Kuindzhi, 1905–08 | public domain |

To change between the two halves of a pair at sunrise and sunset, turn on **Day/night**, choose one with **Set day** and the other with **Set night**. The prints and the painting were cropped, and some were retouched or made darker for a desktop; [the credits](../../shell/assets/wallpapers/CREDITS.txt) say what was changed and link to each original.

## Shipped themes

kuwai offers 3 verified, digest-pinned dark themes by default under `themes/`. Their pictures are downloaded, not shipped. Each default theme lists SHA-pinned Wikimedia Commons URLs, licences, authors and source pages in `themes/<slug>/wallpapers.tsv` with full attributions in `themes/<slug>/CREDITS.txt`. Applying a theme downloads its first wallpaper on first use (verifying its digest before writing it), and **Get more** in Themes → Wallpapers downloads the full set.

| Slug | Accent | Mood | Licence |
| --- | --- | --- | --- |
| `kuwai-night` | `#66c7ff` | Night skies and mountains (default look) | Public domain (NPS), CC BY 4.0 (ESO), CC0 |
| `deep-field` | `#a48bff` | Deep-sky photography (Webb, Hubble, Euclid) | Public domain (NASA), CC BY 4.0 / CC BY-SA 3.0 / CC0 |
| `earthlight` | `#ffad4a` | Earth and orbital photography (ISS crew) | Public domain (NASA) |

Fourteen additional personal-use palettes (`aurora`, `chrome-sunset`, `comet-dusk`, `crimson-noir`, `garage`, `gilt-nocturne`, `lantern-rain`, `matcha`, `monarch-ink`, `neon-district`, `pixel-dusk`, `sakura-night`, `violet-hour`, `void`) carry `personal = true` in `theme.toml` because their `wallpapers.tsv` links point to Wallhaven images without a verifiable redistributable licence. They are not offered by default in `kuwai look list` or the Themes panel; pass `--all` to `kuwai look list` or apply a palette explicitly by slug if you use your own wallpapers.

Every theme keeps kuwai's shared window geometry and motion curves (`hypr/kuwai/look.lua`, `hypr/kuwai/motion.lua`); only colour and imagery change.

## Wallpapers

- Open **Themes → Wallpapers**, click a picture to look at it, then choose **Apply** (or double-click it, or press `↵`). With more than one display, **Apply to** picks **All screens** or any one display, wherever the panel opened. kuwai remembers a display by its hardware description when you reconnect it and puts every display's picture back at login, HyDE or not. Wallpaper-based colours follow the focused display.
- Choose **Get more** to download Deep Field or Earthlight. The pictures appear in the wallpaper gallery once the full pack verifies. Each downloaded pack includes image credits and source links.
- Turn on **Day/night** in the Wallpapers tab (or **Settings → Screensaver → Day/night**) to change wallpapers at sunrise and sunset. A theme with paired pictures brings its own; **Set day** and **Set night** under the preview pick your own pair for all screens or for the display chosen in **Apply to** (press again to clear it). A display with a picture of its own keeps it unless it has a pair of its own. kuwai waits until the screens are awake and unlocked. From a terminal: `kuwai look set-day-night day|night IMAGE|--clear [--output DISPLAY]`.

- Step through still wallpapers with **`Super+Alt+]`** (next) and **`Super+Alt+[`** (previous).
- Set any image directly without HyDE: `kuwai wall set ~/Pictures/image.jpg` (restored at login by `kuwai-wallpaper.service`).
- Pictures with a dark, calm strip along the top keep the island and the lock clock easy to read.
- Wallpaper changes spread out from the notch using a shader transition (`WallFx`). Settings → *Wallpaper change* picks one: Shards, Contour, Glass, Sweep (a frosted band of light that follows the sun), Fluted (reeded glass opening from the notch), or Auto, which plays Fluted for a theme and Sweep for a single picture (its subject first, for pictures that come with a map).

## Live wallpapers

```sh
kuwai wall add ~/Videos/rain.mp4 rain   # re-encode to ≤1440p 30 fps seamless loop
kuwai wall import                       # add your Wallpaper Engine videos from Steam
kuwai wall list                         # list live wallpapers in play order
kuwai wall play NAME|FILE               # play one now
```

Live wallpapers are stored in `~/Pictures/live-wallpapers/` (or a theme's `wallpapers/live/`). Step through them with **`Super+Ctrl+]`** and **`Super+Ctrl+[`**. They pause automatically when windows cover them and stay off on battery unless enabled in Settings.

### Videos from Wallpaper Engine

Run `kuwai wall import`. It finds Steam by itself, also as a Flatpak or a Snap, looks in every Steam library it knows (another disk too), and adds the video wallpapers you subscribed to. Run it again after you subscribe to more: it adds only the new ones.

If it can't find them, name a folder. All of these work:

```sh
kuwai wall import ~/.local/share/Steam                                       # the Steam folder
kuwai wall import /mnt/games/SteamLibrary                                    # a Steam library on another disk
kuwai wall import /mnt/games/SteamLibrary/steamapps/workshop/content/431960  # the Workshop folder
```

It works with videos only. Scenes, web pages and programs are left out: they need another program to run. The videos are copied for your own use, so don't share a wallpaper that isn't yours.

### Rain and Tide

Two live wallpapers need no video. **Rain** runs down a window over your own picture, and **Tide** puts a dark, quiet sea under it. Choose one in **Themes → Live**; **Play on** picks one display or all of them. Your picture stays: choose another one and the rain falls over that.

```sh
kuwai wall draw rain                    # on every screen
kuwai wall draw tide --output DP-3      # on one
kuwai wall off                          # back to the still picture
```

They keep the graphics chip working for as long as you can see them, so they stop by themselves:

| Where | Intel graphics chip | Shell processor use |
| --- | --- | --- |
| Rain on an empty desktop | 15 % busy at 1080p, 22 % at 1440p | 7 % of a core |
| Tide on an empty desktop | 10 % at 1080p, 18 % at 1440p | 4 to 8 % of a core |
| Behind windows, from about 85 % covered | 3 % | 1 % |
| On battery (unless you allow it in Settings) | 0 % | 1 % |
| Locked: taken away completely | 6 %, for the lock itself | 4 % |
| Off | 0 % | 1 % |

Measured on 25 December 2026 in a test desktop at 60 Hz (1080p and 1440p) on an i5-13450HX that was busy with other work. The first two lines are the desktop and the wallpaper together, counted as if the chip ran at its full speed; with a see-through window floating over Rain it was 28 % at 1440p. Rain moves 20 times a second and Tide 15. "On battery" was simulated. They also pause while an island panel is open on that screen, and stay still under Reduce Motion.

Loops are encoded on the integrated GPU (HEVC, then H.264 over VA-API) before NVENC or the CPU. `kuwai wall add` does this for your own videos.

### Koi pond

Select **Live → Koi pond → Render loop**. You can close the picker while it renders and check progress on the card later. Each render makes a day loop for the wallpaper and a darker night loop for **Screensaver → Night · Koi pond**. On battery the pond screensaver shows a still.

```sh
kuwai wall koipond
kuwai wall koipond --profile balanced
kuwai wall koipond --profile laptop-165
kuwai wall koipond --look garden --seed 17
kuwai wall koipond --look lagoon --seed 31 --seconds 60 --res 3840x2160 --fps 30
```

The picker uses **balanced** for new renders, a 1080p, 30 fps H.264 loop. **laptop-165** uses the same resolution and codec at 33 fps, which fits a fixed 165 Hz refresh at five refreshes per video frame. If you already have a Koi pond loop, run the command with `--profile laptop-165` and then select **Koi pond** again in the Live picker. The picker uses the newest render. The command without a profile uses **quality**, a 1440p, 60 fps 10-bit HEVC loop. Garden, lagoon and ink have their own default seeds.

The default duration is 75 seconds, with the last 1.5 seconds blended into the opening. Rendering runs at idle CPU and I/O priority and needs hardware WebGL2 in Chromium or Google Chrome, Git, npm and FFmpeg. The first render downloads pinned source and dependencies into the user cache.

A render works in 10-second pieces. If the browser stops sending frames, only that piece is rendered again, up to twice. If it still fails, run the same command again: it continues from the last finished piece. The pond is the same, frame for frame, on every run, so the pieces join without a seam. A render won't start when free memory and swap together are short (about 4.5 GB at 2560×1440); it says how much is free.

The pond and the picker preview use the work of the koipond contributors, copyright 2026, under the MIT licence. [Pinned source and licence](https://github.com/Himanshu-Sangshetti/koipond/blob/c651e3f4b17ed8900469607b3fade7da2722fc3f/LICENSE)

#### What playing it costs

The original 60 fps profile was measured on an i5-13450HX laptop with an RTX 4050. Power is the change in CPU package power:

| Playing | Player CPU | Intel GPU | Power |
| --- | --- | --- | --- |
| Pond wallpaper, 60 fps | 59 % of a core | never idle | +5 W |
| Pond wallpaper, 60 fps, two screens | 169 % | never idle | +20 W |
| Pond wallpaper cut to 30 fps | 35 % | awake 59 % | — |
| A 1440p 30 fps H.264 clip, for comparison | 17 % | awake 58 % | — |
| Night pond screensaver, both screens | 23 % | never idle | +10 W, and it wakes the NVIDIA GPU (+8 W) |

The 60 fps profile moves more pixels and copies decoded frames back from the GPU. Use the balanced profile to reduce playback load and render time. The wallpaper freezes at roughly 85% window coverage and releases the player after 10 seconds. Kuwai stops playback on battery unless you allow it in Settings.

#### Live pond frame rate

The live pond (`kuwai wall pond OUTPUT`) paints at about 30 frames a second. It measures the screen's refresh and paints on every *k*-th refresh, the same *k* each time, so no frame is held longer than the others: 33 fps on a 165 Hz screen (every 5th refresh), 33.3 on 200 Hz, 36 on 144 Hz and 30 on 60 or 120 Hz. The fish swim at the same speed at any rate. **Settings → Screensaver → Live wallpaper → Koi pond frame rate → 60** paints on every *k*-th refresh at 60 or more instead: 82.5 fps on 165 Hz, 66.7 on 200 Hz. It changes the running pond at once.

#### Interaction

koipond's own Linux wallpaper reacts to the pointer: wakes, splashes and feeding. It is not part of kuwai. It would keep a browser engine and the water simulation running on every screen while the desktop shows, which costs more than the most expensive line above, and it needs pointer input on the wallpaper layer. The screensaver can't use a tap ripple, because any input ends it. A ripple drawn over the wallpaper where you click an empty desktop would cost nothing at rest, but the fish wouldn't react, so it would read as a sticker on the water. Neither is planned.

## Screensavers

Several styles are available in **`Themes → Screensaver`** or **`Settings → Screensaver`**:

- **Dusk** and **Borealis** — live shaders (Borealis follows your theme accent; no video decoding).
- **Flow** — one quiet shader: a slow drift of your theme accent on near-black, drawn about 15 times a second (not at your screen's rate) and only while the screensaver is showing. Reduced motion draws a single frame.
- **Night** — seamless half-speed looping films stored in `~/.local/share/kuwai-data/screensavers/`, played in a separate `shell-saver` process whose memory is reclaimed immediately on wake.
- **Live wallpaper** — plays the current live wallpaper full screen.
- **Still wallpaper** — displays the current still wallpaper with subtle drift.

Manage Night films and trigger the screensaver from the CLI:

```sh
kuwai saver add ~/Videos/loop.mp4 loop  # creates a seamless half-speed loop + thumbnail
kuwai saver list
kuwai saver remove loop
kuwai screensaver start                 # show now (or Super+Alt+Shift+S)
```

Step between screensavers with **`Super+Ctrl+Alt+]`** and **`Super+Ctrl+Alt+[`**. In Settings → Screensaver → When, choose `always`, `caffeine` for only while Caffeine is on, or `off`. The saver is not a lock. Caffeine still allows the screen to lock; use a timed presentation to pause automatic locking.

### Going dark after a long wait

After an hour on the screensaver (`Settings → Screensaver → Then go dark`: 30 min, 1 h, 2 h or never; `screensaverLongMins`) it fades over a few seconds to a dim clock and date on black, with nothing drawn or decoded behind them: kind to an OLED panel and to the battery. It only has work to do when nothing else ends the screensaver first. If the screen locks, or your own idle settings turn the screens off, within that hour, those do it and the setting says so. Any key or movement wakes it as before.

### Photos

The **Photos** look shows one picture at a time, fading slowly into the next every few minutes (`Settings → Screensaver → Change photo`: 1, 5, 15 or 30 min). By default the pictures are your current theme's wallpapers; to use a folder instead, `kuwai set screensaverFolder "~/Pictures/favourites"` (one level of the folder, `jpg`, `png` and `webp`; `kuwai set screensaverFolder ""` goes back). Each screen follows its own shuffle. Only the picture on screen and the next one are held in memory, decoded at screen size; between changes nothing moves. A folder with no pictures shows the still wallpaper.

### Next event

Under the clock, the screensaver shows your next calendar event in the coming 24 hours (calendars come from `~/.config/kuwai/calendars.txt`, as for the Calendar panel): "Design review · in 12 min", "Stand-up · 9:30", "Dentist · Tomorrow 9:30". A camera instead of the calendar mark means the event has a call link. All-day events are left out, and with no calendar or nothing in the next day the line isn't there. It reads what the Calendar already fetched and changes on the clock's own minute; it costs nothing more.

**Settings → Screensaver → Next event** (`screensaverEvent`): *Name* (the default), *Time only* ("Next event in 12 min"), or *Off*.

- On the screensaver before the lock the name follows the desktop's rule: shown, unless **Settings → Notifications → Message privacy** is *Always*. Your session is unlocked there; one touch shows the Calendar panel anyway, so hiding the name would cost the glance across the room and protect nothing. Choose *Time only* if the screen faces a room.
- Over the lock it follows the lock's rule: the time only, unless Message privacy is *Never* (messages in full everywhere). The lock is the barrier; what it shows should not say more than a notification would.
- An event marked private in its calendar, one whose name looks like a code or a password, a sender you keep private, and anything while you share your screen never show their name.

### Media keys

Play/pause, next, previous, volume up and down and mute work while the screensaver shows, and it stays: the volume card shows over it. Any other key, a click or moving the pointer still wakes it. On the lock screen the same keys work, and the saver over the lock stays too. The microphone key there only mutes: nobody at your locked machine can turn your microphone on in a call you left running. See [Idle](../IDLE.md#media-keys-on-the-saver) for how it is told apart.

### Music pulse

With **Settings → Screensaver → Music pulse** on (`screensaverPulse`, off by default), the track line becomes a small ring that breathes slowly beside the title and artist while music plays. It never shows cover art and never flashes; it is drawn at the same 15 frames a second as Flow, goes with the clock when the clock moves, and is a still ring with Reduce Motion on. It goes away when the screensaver goes dark after its long wait.
