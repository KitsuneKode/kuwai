# Clips

Each clip shows one thing happening, with its cause on screen. Every clip comes in three files:

- `NAME.mp4`: the whole story, for the website (H.264, CRF 20, `+faststart`, 60 fps, no audio). A copy is in `site/public/media/clips/`.
- `NAME.webp`: a loop of at most 2.5 s, for the README (60 fps).
- `NAME.png`: the payoff frame, as a poster for both. A copy is in `site/public/media/clips/`.

## How they were made

All of them were recorded on 4 December 2026 in `bin/kuwai-sandbox-session`: its own headless Hyprland 0.57 at 1920×1080, scale 1, 60 Hz, running this branch's `shell/` and `hypr/`, with a real virtual pointer and keyboard. None of them comes from the owner's session. A screencopy client recorded the sandbox's own Wayland socket at 60 frames a second and wrote constant-rate 60 fps masters, which were then cropped to the surface.

What was staged, and how:

- **One line changed in the recorded tree.** `hypr/init.lua` turned `screenshare_privacy` off, because the screencopy recorder counts as screen sharing and the island would have hidden itself from the recording.
- **Settings.** Settings → Bar → Hover shows was set to the full island (the default is the glance).
- **Sample data only.** The agents are `kuwai demo`'s three pretend agents (the hook state they write and a scripted pane). The notification, clipboard copies, meeting transcript ("Release sync" with Dana, the shell's own staged meeting), dictated words and wallpapers (blurred neutral gradients drawn for the recording) are made up. No real name, mail, notification, path or dictation appears.
- **State that a sandbox can't produce** was set from outside. The agents' state and the permission request were written where the agent hooks write them (`test feed` and kittymux's asks folder). The charger came from `test power` and `test plug`, the meeting from `test meeting recording`, and the wallpaper picker was opened with `test themes wallpapers`. The dictation clip is staged throughout: there is no microphone in the sandbox, so the pill follows voxtype's state files written by hand (its waveform stays flat), and the words are typed into the prompt the way voxtype types them. Everything else the viewer sees change is the shell's own response to a real click, hold, key or drag.

## The clips

| Clip | Story | MP4 | WebP loop | Poster |
| --- | --- | --- | --- | --- |
| `island-opens` | The pointer comes to rest on the island and it grows to show the app, workspaces, time and machine at a glance. | 760×180, 4.8 s, 57 KB | 2.5 s, 490 KB | 50 KB |
| `agent-ask-allow` | A pretend agent asks to run `rm -rf dist && bun run build`. Its capsule turns orange, a click opens Agents, "Hold to allow" is held, and the pane carries on with the build. | 1200×620, 10.1 s, 307 KB | 2.5 s, 1.4 MB | 438 KB |
| `agent-jump` | While you're in another window, an agent starts waiting for you. `Super+Ctrl+A` goes straight to its pane. | 1280×720, 6.0 s, 188 KB | 2.5 s, 1.0 MB | 520 KB |
| `dictation` | A take is dictated: the words appear in the pill as they're spoken, then the take is transcribed and typed into the agent's prompt. | 860×360, 8.0 s, 97 KB | 2.5 s, 1.2 MB | 189 KB |
| `notification-pull` | A message peeks out of the notch. Pulling it down opens it to read, with Open and Reply. | 900×300, 6.7 s, 104 KB | 2.5 s, 640 KB | 190 KB |
| `charger` | The charger goes in: the card shows the drawn battery charging, the time to full and the ring counting up, then leaves. | 640×200, 4.0 s, 40 KB | 2.5 s, 337 KB | 86 KB |
| `launcher-math` | In the launcher, `=` starts the calculator and `1440*1.25` is answered as it's typed. | 700×200, 5.0 s, 32 KB | 2.5 s, 429 KB | 42 KB |
| `clipboard-shelf` | `Super+V` opens the clipboard shelf and the arrow keys walk through text, code, a colour and an image. | 1120×420, 8.1 s, 159 KB | 2.5 s, 1.1 MB | 201 KB |
| `wallpaper-change` | In the wallpaper picker a new wallpaper is clicked. It arrives through a ring behind the panel, which stays still. | 1280×720 (from 1920×1080), 6.4 s, 174 KB | 2.5 s, 714 KB | 350 KB |
| `meeting-mark` | A meeting is recording: the red mark and its clock rest in the notch. A click opens the meeting with its live transcript. | 680×400, 6.2 s, 86 KB | 2.5 s, 923 KB | 92 KB |

## Not recorded

- **A test finishing in a pane shows ✓ in the notch.** kuwai doesn't do this yet (it is planned as kittymux live activities), so there was nothing honest to record.
- **Lock, then unlock.** The sandbox has no PAM, so a password can't be accepted there, and its lock screen draws without the wallpaper. The existing lock and login pictures in `docs/media/login/` still stand.

## Older clips

`island-hover.webp`, `island-timer.webp`, `launcher.webp`, `sound.webp`, `themes.webp` and `wallpaper.webp` were recorded earlier on a live 2560×1440 session. The README no longer uses them, and `site/` still may.
