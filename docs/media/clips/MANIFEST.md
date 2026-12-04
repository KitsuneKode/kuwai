# Clips

Each clip shows one thing happening, with its cause on screen, cropped to where it happens. Every clip comes in three files:

- `NAME.mp4`: the whole story, for the website (H.264, CRF 20, `+faststart`, no audio). A copy is in `site/public/media/clips/`.
- `NAME.webp`: a loop of at most 2.5 s, for the README.
- `NAME.png`: the payoff frame, as a poster for both. A copy is in `site/public/media/clips/`, and the website's own posters are WebP copies (`NAME-poster.webp`).

## How they were made

All of them were recorded on 4 December 2026 in `bin/kuwai-sandbox-session`: its own headless Hyprland 0.57, running this branch's `shell/` and `hypr/`, with a real virtual pointer and keyboard. None of them comes from the owner's session. A screencopy client recorded the sandbox's own Wayland socket and wrote constant-rate masters, which were then cropped to the surface.

- **`island-opens` is at twice the pixels.** It was recorded in a 3840×2160 sandbox at scale 2, so the layout is the 1920×1080 one with every point drawn as two pixels. The sandbox renders that size at about 39 frames a second on this machine's integrated GPU, so the clip is encoded at an even 30 fps.
- **The others are at 1920×1080, scale 1, 60 fps.**

What was staged, and how:

- **One line changed in the recorded tree.** `hypr/init.lua` turned `screenshare_privacy` off, because the screencopy recorder counts as screen sharing and the island would have hidden itself from the recording.
- **Settings.** Settings → Bar → Hover shows was set to the full island (the default is the glance).
- **Wallpapers.** The clips recorded in this pass use three photographs from the Kuwai Night theme, all public domain (PD-USGov-NPS) and credited in `themes/kuwai-night/CREDITS.txt`: `01-chisos-night-sky`, `03-glacier-aurora` and `04-rocky-mountain-milky-way`, each checked against its pinned checksum. `charger`, `clipboard-shelf` and `meeting-mark` are from the first pass and use blurred neutral gradients drawn for the recording.
- **Sample data only.** The agents are `kuwai demo`'s pretend agents (the hook state they write and a scripted pane). The notification, clipboard copies, meeting transcript ("Release sync" with Dana, the shell's own staged meeting) and dictated words are made up. No real name, mail, notification, path or dictation appears.
- **State that a sandbox can't produce** was set from outside. The agents' state and the permission request were written where the agent hooks write them (`test feed`, `kuwai-agent-hook` and kittymux's asks folder). The charger came from `test power` and `test plug`, the meeting from `test meeting recording`, and the wallpaper picker was opened with `test themes wallpapers`. The dictation clip is staged throughout: there is no microphone in the sandbox, so the pill follows voxtype's state files written by hand (its waveform stays flat), and the words are typed into the prompt the way voxtype types them. Everything else the viewer sees change is the shell's own response to a real click, hold, key or drag.
- **One thing is drawn over a recording.** In `agent-jump` the `Super` `Ctrl` `A` keycaps are added afterwards, from just before the key is pressed until the pane has arrived. kuwai doesn't show them; they show which key caused the jump.

## The clips

| Clip | Story | MP4 | WebP loop | Poster |
| --- | --- | --- | --- | --- |
| `island-opens` | The pointer comes to rest on the island and it grows into the full glance: the app, workspaces, time, date and machine. | 1650×380 (2×), 30 fps, 5.2 s, 181 KB | 1100 wide, 2.5 s, 448 KB | the open glance, 313 KB |
| `agent-ask-allow` | A pretend agent asks to run `rm -rf dist && bun run build`. Its capsule turns orange, a click opens Agents, "Hold to allow" is held, and the pane carries on with the build. | 760×480, 8.0 s, 186 KB | 2.5 s, 2.2 MB | Allowed in the panel and the pane, 203 KB |
| `agent-jump` | While you're in another window, an agent starts waiting for you and its capsule turns orange. `Super+Ctrl+A` goes straight to its pane, where the question is. | 780×470, 5.0 s, 135 KB | 2.5 s, 1.9 MB | the capsule, the keys and the question, 213 KB |
| `dictation` | A take is dictated: the words appear in the pill as they're spoken, then the take is transcribed and typed into the agent's prompt. | 810×346, 7.7 s, 108 KB | 2.5 s, 1.2 MB | the sentence in the prompt, 163 KB |
| `notification-pull` | A message peeks out of the notch. Pulling it down opens it to read, with Open and Reply. | 620×250, 6.7 s, 106 KB | 2.5 s, 741 KB | the open message, 122 KB |
| `charger` | The charger goes in: the card shows the drawn battery charging, the time to full and the ring counting up, then leaves. | 640×200, 4.0 s, 40 KB | 2.5 s, 337 KB | 86 KB |
| `launcher-math` | In the launcher, `=` starts the calculator and `1440*1.25` is answered as it's typed: 1,800. | 722×480 (the whole panel), 6.0 s, 64 KB | 2.5 s, 758 KB | the answer, 136 KB |
| `clipboard-shelf` | `Super+V` opens the clipboard shelf and the arrow keys walk through text, code, a colour and an image. | 1120×420, 8.1 s, 159 KB | 2.5 s, 1.1 MB | 201 KB |
| `wallpaper-change` | In the wallpaper picker the glacier aurora is clicked. It arrives through a ring behind the panel, which stays still. | 1280×720 (the whole desktop, from 1920×1080), 6.4 s, 654 KB | 800 wide, 2.5 s, 2.3 MB | the new wallpaper, 1.0 MB |
| `meeting-mark` | A meeting is recording: the red mark and its clock rest in the notch. A click opens the meeting with its live transcript. | 680×400, 6.2 s, 86 KB | 2.5 s, 923 KB | 92 KB |

## Website stills

Made in the same sandboxes on the same day, for `site/public/media/`:

- `hero/desktop.webp` (2560×1440, with 1600 and 800 wide copies): a 3840×2160 capture of three panes with sample content (the waiting agent, a release checklist, a passing test run) and the island at rest, over `03-glacier-aurora`.
- `hero/island.webp` (1442×299) and `hero/centre.webp` (920×1200), with half-size copies: the open glance and Notification Centre at scale 2, cut out along their own edges. The glance was taken with the pointer resting inside it, and the pointer was painted out with the empty panel beside it.
- `surfaces/lock.webp` (1280×720): the lock screen at 1920×1080 over `03-glacier-aurora`, set from the wallpaper picker. It shows the notification from `notification-pull` as the lock shows any message: "Unlock to read".

## Not recorded

- **A test finishing in a pane shows ✓ in the notch.** kuwai doesn't do this yet (it is planned as kittymux live activities), so there was nothing honest to record.
- **Unlocking.** The sandbox has no PAM, so a password can't be accepted there. The lock picture above is the locked screen only.

## Older clips

`island-hover.webp`, `island-timer.webp`, `launcher.webp`, `sound.webp`, `themes.webp` and `wallpaper.webp` were recorded earlier on a live 2560×1440 session. The README no longer uses them, and `site/` still uses `island-hover` and `themes`.
