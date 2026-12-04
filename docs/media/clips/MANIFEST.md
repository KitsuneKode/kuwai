# Clips

Each clip shows one thing happening, with its cause on screen, cropped to where it happens. Every clip comes in three files:

- `NAME.mp4`: the whole story, for the website. A copy is in `site/public/media/clips/`.
- `NAME.webp`: a loop of at most 2.5 s, for the README.
- `NAME.png`: the payoff frame, as a poster for both. A copy is in `site/public/media/clips/`, and the website's own posters are WebP copies (`NAME-poster.webp`).

None of them comes from the owner's session. Every clip was made on 4 December 2026 in `bin/kuwai-sandbox-session`: its own headless Hyprland 0.57 running this branch's `shell/` and `hypr/`, driven by the sandbox's virtual pointer and keyboard.

## The third pass: 60 fps over the koi pond

`island-opens`, `charger`, `meeting-mark`, `notification-pull`, `clipboard-shelf` and the new `lock-unlock` were recorded again in this pass.

### How they were recorded

- **Recorder.** `gpu-screen-recorder` 6.2.1 ran inside the sandbox. It captured through the sandbox's own PipeWire and `xdg-desktop-portal-hyprland`, and encoded on the Intel GPU (VAAPI, iHD). It used region capture, a constant 60 fps, and drew the pointer itself.
- **Masters.** HEVC 4:2:0, full range, tagged BT.709.
  - A 4:4:4 master kept only every other frame on this GPU. In those takes the open changed on even frames only, a steady 30 fps.
- **Scale 1.** All six clips are at scale 1, 60 fps:
  - `island-opens`, `charger`: a 1280×400 output.
  - The others: a 1280×720 output.

### Measured frame rates

These counts come from comparing each frame with the one before it, over the island's open:

| Setup | Island open | Koi pond |
| --- | --- | --- |
| Scale 1, 1280 wide | 0 of 14 frames repeated: 60 fps | 30 fps, as the shell plays it |
| Scale 1.5, 1920×600 | 6 to 12 of 14 repeated (30 to 45 fps). One take in nine had 1 repeat. | 30 fps |
| Scale 2, 3840×2160 or 2560×1440 | 10 fps | 2 to 6.5 fps |

The 1.5× and 2× rows are why every clip is at scale 1:

- At 1.5× the island's blurred glass is 1680×564 pixels. Re-blurring it over a moving pond kept the sandbox's Hyprland at 68 to 111 % of the Intel render engine. With the pond still, it used 13 %; at 1×, 30 %.
- The NVIDIA GPU couldn't be used: its driver doesn't match the running kernel until a reboot.

### The wallpaper

The koi pond is kuwai's live wallpaper, rendered from koipond (© 2026 koipond contributors, MIT, `shell/assets/screensaver/koipond.LICENSE`, credited in `NOTICE.md`).

- **How it was played.** The clips step through the loop's frames at 30 fps. That is the shell's default pond rate (Settings → `pondFps`).
  - The player is a small layer at the wallpaper's level (`kuwai.wallpaper`). It is used only for recording.
  - kuwai's own player (`mpvpaper`) showed only every other frame in the sandbox, whatever its settings.
- **Colour.** The frames were cut from the loop with matching colour: within about one level of the source.
- **`lock-unlock`.** The wallpaper is the loop's first frame, as the lock's still. At the press of Enter the moving pond starts from that same frame, so it begins to swim once the lock has cleared.

### The look and the data

- **The owner's colours.** The owner's current look was copied, read-only, into the sandbox's own home (`palette.json`, `kitty.conf`, `gtk.css`, `qtct.conf`). It brings the salmon accent on the workspace dot, the rings and the lock clock. So were their island settings.
  - **Hover shows** was set to the full island.
  - **Rest weather** was off.
  - **`test quiet on`** kept the host's memory and disk warnings out of the notch.
- **Sample machine figures.** The glance shows sample figures (CPU 18 %, memory 41 %, GPU 6 %, 52 °C), not the host's. The recorded tree fed `SystemStats` a fixed sample frame from a file in the sandbox's runtime folder.
- **Sample content.**
  - The notification ("Alex: Pushed the fix for the date test…").
  - The clipboard copies. The image is a pond frame.
  - The meeting: the shell's staged "Release sync".
  - Nothing real appears in any of them.
- **State the sandbox can't produce.** It was set through the shell's test hooks:
  - `test power` and `test plug` for the charger.
  - `test meeting recording` for the meeting.
- **Everything else** the viewer sees change is the shell's own response to a real pointer move, click, drag or key in the sandbox.

### The unlock was staged

The sandbox has no PAM configuration of its own. So a sandbox-only stack (`pam_permit`) was written into the jail's `/etc/pam.d`. It accepts any password, and the password typed was "kuwai".

What the clip shows is the real lock and unlock:

- the wake;
- the password field filling with dots;
- the blur clearing as the wallpaper settles;
- "Unlocked" in the notch.

Only the password check was staged. It ran nowhere but the sandbox's own `/etc`.

### Colour

- **MP4.** H.264 High, yuv420p, limited range, tagged BT.709 (matrix, primaries and transfer), 60 fps, `+faststart`, no audio. CRF 18; `lock-unlock` is CRF 20.
- **PNG and WebP.** Converted from the master with the BT.709 matrix.
- **Checked.** A master frame was compared with a lossless screenshot of the same sandbox state. The mean channel levels agree within 0.7 of 255, and black and white reach 0 and 255.

### One line changed in the recorded tree

`hypr/kuwai/features.lua` turned `screenshare_privacy` off. Otherwise the recorder counts as screen sharing, and the island hides itself from the recording.

## The second pass

`agent-ask-allow`, `agent-jump`, `dictation`, `launcher-math` and `wallpaper-change` are from the second pass, at 1920×1080, scale 1, 60 fps.

- **Recorder.** A screencopy client recorded the sandbox's Wayland socket into constant-rate masters.
- **Colour.** Those masters were converted from BGRA with the BT.601 matrix in limited range, and the MP4s were left untagged.
  - In this pass their tags were set to what they hold, without re-encoding (`h264_metadata`): BT.601 matrix, BT.709 primaries and transfer, limited range.
- **Wallpapers.** Kuwai Night's public-domain photographs (PD-USGov-NPS, `themes/kuwai-night/CREDITS.txt`): `01-chisos-night-sky`, `03-glacier-aurora` and `04-rocky-mountain-milky-way`.
- **The agents.** They are `kuwai demo`'s pretend agents.
  - Their state and the permission request were written where the agent hooks write them (`test feed`, `kuwai-agent-hook`, kittymux's asks folder).
- **`dictation` is staged throughout.** There is no microphone in the sandbox.
  - The pill follows voxtype's state files, written by hand, and its waveform stays flat.
  - The words are typed the way voxtype types them.
- **`agent-jump` has one thing drawn over it.** The `Super` `Ctrl` `A` keycaps were added afterwards to show which key caused the jump.

## The clips

| Clip | Story | MP4 | WebP loop | Poster |
| --- | --- | --- | --- | --- |
| `island-opens` | The pointer comes to rest on the island and it grows into the full glance: the app, workspaces, time, date and machine. | 900×210, 60 fps, 4.9 s, 300 KB | 2.5 s, 654 KB | the open glance, 119 KB |
| `charger` | The charger goes in: the card shows the drawn battery charging, the time to full and the ring counting up, then leaves. | 640×200, 60 fps, 4.4 s, 190 KB | 2.5 s, 376 KB | 95 KB |
| `meeting-mark` | A meeting is recording: the red mark and its clock rest in the notch. A click opens the meeting with its live transcript. | 680×400, 60 fps, 5.4 s, 359 KB | 2.5 s, 700 KB | 134 KB |
| `notification-pull` | A message peeks out of the notch. Pulling it down opens it to read, with Open and Reply. | 620×250, 60 fps, 6.8 s, 247 KB | 2.5 s, 361 KB | the open message, 79 KB |
| `clipboard-shelf` | `Super+V` opens the clipboard shelf and the arrow keys walk through text, code, a colour and an image. | 1040×420, 60 fps, 7.6 s, 417 KB | 2.5 s, 449 KB | 171 KB |
| `lock-unlock` | The locked screen over the pond. A key wakes it, the password goes in, and the lock clears into the desktop as the koi start to swim. | 1280×720, 60 fps, 6.4 s, 625 KB | 800 wide, 2.5 s, 402 KB | the desktop after, 707 KB |
| `agent-ask-allow` | A pretend agent asks to run `rm -rf dist && bun run build`. Its capsule turns orange, a click opens Agents, "Hold to allow" is held, and the pane carries on with the build. | 760×480, 60 fps, 8.0 s, 186 KB | 2.5 s, 2.2 MB | Allowed in the panel and the pane, 203 KB |
| `agent-jump` | While you're in another window, an agent starts waiting for you and its capsule turns orange. `Super+Ctrl+A` goes straight to its pane, where the question is. | 780×470, 60 fps, 5.0 s, 135 KB | 2.5 s, 1.9 MB | the capsule, the keys and the question, 213 KB |
| `dictation` | A take is dictated: the words appear in the pill as they're spoken, then the take is transcribed and typed into the agent's prompt. | 810×346, 60 fps, 7.7 s, 108 KB | 2.5 s, 1.2 MB | the sentence in the prompt, 163 KB |
| `launcher-math` | In the launcher, `=` starts the calculator and `1440*1.25` is answered as it's typed: 1,800. | 722×480, 60 fps, 6.0 s, 64 KB | 2.5 s, 758 KB | the answer, 136 KB |
| `wallpaper-change` | In the wallpaper picker the glacier aurora is clicked. It arrives through a ring behind the panel, which stays still. | 1280×720 (from 1920×1080), 60 fps, 6.4 s, 654 KB | 800 wide, 2.5 s, 2.3 MB | the new wallpaper, 1.0 MB |
| `command-done` | `sleep 12; true` runs in the kitty pane on the left while you work in the one on the right. It ends, and a ✓ with "sleep 12" and "12 s" comes up in the notch. `Super+Ctrl+Enter` goes back to that pane. | 1280×260, 60 fps, 5.6 s, 40 KB | 900 wide, 2.5 s, 127 KB | the ✓ in the notch, 11 KB |

## Website stills

All the stills below are in `site/public/media/`.

### The hero

The hero stills were taken in a 3840×2160 sandbox at scale 2 over a still frame of the koi pond, with the owner's colours.

- **`hero/desktop.webp`**: 2560×1440, with 1600 and 800 wide copies.
  - Three panes with sample content: the waiting agent, a release checklist and a passing test run.
  - The panes are in Geist Mono at 78 % opacity, so the pond shows through the blur.
  - The island is at rest with the agents' capsule.
  - Dwindle tiling was chosen from the layout key.
- **`hero/island.webp`** (1442×289) and **`hero/centre.webp`** (920×1145), with half-size copies: the open glance and Notification Centre.
  - **How they were cut out.** Each was lifted out by two-background matting: the same frame over pure black and over pure white gives each pixel's own opacity. The shell's drop shadow was trimmed off, because the page draws its own.
  - **The notifications** in the Centre are made up.
- **`clips/island-glance.webp`** (1800×420), with a 900 wide copy: the open glance over the pond, at scale 2. It is used on the island card and on the `/island/` page.

The "Watch the island" pop-over plays `clips/island-opens.webp`.

### The lock

`surfaces/lock.webp` is from the second pass: the lock screen at 1920×1080 over `03-glacier-aurora`.

## The fourth pass: a command finishing

`command-done` was made on 5 December 2026 in `bin/kuwai-sandbox-session`, at 1280×720, scale 1, with nothing staged:

- **The panes.** Two real kitty windows with bash and kitty's own shell integration. The left one loads kuwai's watcher (`-o watcher=…/home/.config/kitty/kuwai_commands.py`) and remote control on a socket in the sandbox.
- **The command.** `sleep 12; true` was typed into the left pane with the sandbox's virtual keyboard, then focus moved to the right one, which scrolled the left one away.
- **The path.** kitty's watcher ran `bin/kuwai-command-done`. It called the sandbox shell's `command done`, and the shell put up the moment. `Super+Ctrl+Enter` was a real key press in the sandbox.
- **Recorder.** This clip wasn't recorded with `gpu-screen-recorder`: it needs PipeWire, `xdg-desktop-portal-hyprland` and a share picker running inside the sandbox, and the sandbox doesn't start them. It was filmed with the sandbox's own `record` (grim in a loop). That gave 311 frames in 7.0 s, about 44 fps, each with its time.
  - The MP4 is 60 fps at a constant rate, built from those frames at their real times, so about one frame in four is shown twice.
  - H.264 High, yuv420p, limited range, tagged BT.709, CRF 18, `+faststart`.
- **The look.** The sandbox's default: no wallpaper, kitty's own colours.

## Older clips

`island-hover.webp`, `island-timer.webp`, `launcher.webp`, `sound.webp`, `themes.webp` and `wallpaper.webp` were recorded earlier on a live 2560×1440 session.

- The README doesn't use them.
- The site no longer uses `island-hover`. Its copies in `site/` were removed.
- The site still uses `themes.webp` (and `surfaces/themes-still.webp`).
  - Their desktop wallpaper (a night dune) and the theme thumbnails in the picker come from that session, and their licences aren't recorded anywhere in this repository.
