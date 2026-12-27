# What is still open

One list, checked against the code on 24 December 2026. It replaces the open lines in `PLAN-kuwai.md`, `PLAN-launch.md`, `PLAN-design.md`, `ROADMAP.md`, `ROADMAP-showcase.md`, `REQUESTS.md` and the audits of November. Those pages stay as history: a line there that still looks open is done, dropped or listed here.

Take a line out in the commit that finishes it. Add a line only for something somebody asked for or something that is broken.

## Being built

- **An assistant on the agent you already have**: ChatGPT through Codex, or opencode, next to the private one on your computer.
- **The second film**, with the fox, and a short clip for each feature.

## Next, most useful first

| What | What exists | What is missing | Size |
| --- | --- | --- | --- |
| Less memory | [System counts free per-CPU pages under Kept ready](POWER-GPU.md). Smaller page lists raised reported availability but could increase stalls under pressure. On the real desktop everything held about 460 MB on 25 December: the shell 295, its helpers and the password prompt the rest. 54 MB of the shell is NVIDIA's shader compiler. It loads when the shader folder is empty and stays until the next start; with a filled folder the sandbox starts at 141 MB instead of 197. The helpers have shrunk since: `kuwai-feeds` 20 to 11 MB, `kuwai-bt-agent` 16.5 to 6, the password prompt 34 to 23 at its start, and its two status helpers (6 each) run only while something asks. Opening every panel once adds about 57 MB that stays: fonts, shaders, scripts. In a separate headless test, closing Settings on Lock Screen left 63 shader objects each time with Qt 6.12.1. The shell now owns those shaders. In 300 more openings the count stayed at 60 after closing, with 532 timers. Anonymous memory plus swap was 214 MiB at both 150 and 300 openings. Recheck the mixed workload overnight. The `memory` check fails above 128 MB at the start and 225 MB after all panels, for one screen | Measured again on the real desktop after a restart and `kuwai auth pin`; about 350 MB is expected, 240 of it the shell. Goal: under 300 MB in all. What is left has a price: Geist instead of SF Pro (16 to 22 MB, another look), no second screen (25 MB), agent limits looked up every few minutes instead of live (about 15 MB), one process for three helpers (8 MB, one crash takes all three). Starting the password prompt only when it is needed was built and dropped: it came 0.4 to 1.6 seconds late on a busy computer | L |
| Calls that never reach the desktop | A call shows when its app sends a notification for it | Telegram and Teams for Linux can ring in a separate window. The window event gives kuwai an address, workspace, app class and title (`shell/services/newWindow.mjs`). The class also identifies ordinary windows, and the title can contain private text. There is no verified call-only class or ringing state. Wait for an app signal or a call notification instead of guessing from titles or reading the window | M |
| Try kuwai without installing | The website and `kuwai demo` | An image for a USB stick or a virtual machine | L |
| Gamescope and a better Game Bar | `kuwai game`, Game Bar, 30-second clip | Scaling and HDR through gamescope, a controller, sound in clips, the moment that just passed | M |
| Subtitles on every film site | CC works where the page has a switch: YouTube in Chrome, and in Zen while accessibility is on | Sites with a subtitles menu (Netflix, Prime Video), and Zen with accessibility off. Both need an extension or a slower browser | M |
| Attach a file to a mail reply | A reply says when a promised file isn't there | Choosing a file for it | S |
| Parts of kuwai for Omarchy | All of kuwai runs over Omarchy | Single parts an Omarchy user can add | L |
| A public page for the building blocks | Tests show each one | A page, and a way to take one | L |
| HyDE in kuwai's files | An adapter | 11 files outside it still know HyDE | M |

## Needs a real machine or a person

- A night with `kuwai-soak`, sleep drain, a monitor that wakes, two Bluetooth devices, song recognition over Bluetooth. On the Intel + RTX 4050 laptop, [check sleep and hibernation](POWER-GPU.md) with a GPU app and the external screen. The driver is set to save video memory through the kernel. A real wake is still untested.
- AMD, Intel only, a desktop, a dock, three screens, 4K: [the 15-minute checklist](HARDWARE-TESTING.md).
- Known hardware problems: 22 of the 25 rules are only advice, because nobody here has those machines. Somebody with a Mac, a Surface, an ASUS, an older NVIDIA card or 8 GB of memory has to try them ([the table](HARDWARE.md)).
- Battery charge limit: tried on one Lenovo only. A ThinkPad (best with two batteries), an ASUS and a Dell have to try the switch, a restart and a night of sleep.
- Wallpaper Engine videos from a real Steam library, and Rain or Tide on a laptop that is unplugged: both were tried with stand-ins only.
- Orca, by somebody who uses a screen reader every day. 13 journeys pass with it in the sandbox; whether it is pleasant is theirs to say ([what to ask](design/ACCESSIBILITY.md#what-only-a-person-can-judge)).
- An outside look at the updater, the login screen and the password prompt.
- A name for Reaper that isn't the audio program's.

## Cause not known

- Hyprland's own memory grows over days: 987 MB after 13, of which 760 are 54 blocks of exactly one
  2560×1440 frame. That is the size of the copy it makes for the laptop panel ([Power](POWER-GPU.md)).
  Overviews with live previews, panels and screen captures don't add any in the sandbox, which has no
  such copy. Why the blocks stay isn't proven.
- One day in November the shell used a whole processor core. `kuwai-hotwatch` would catch the next one.

## Decided against

AirDrop, other compositors, an account or a paid edition, unlocking the screen from a phone, an assistant that types or approves by itself, automatic HDR when a film starts. The reasons are in `SCOPE.md`, `decisions/`, `AGENT-DESKTOP.md` and [ROADMAP-public.md](ROADMAP-public.md).
