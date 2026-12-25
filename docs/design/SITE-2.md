# The site, second version: what we learned and what we built

## What we studied

Looked at on 23 December 2026 in our own headless browser, at 1440 × 900 and 390 × 844. Weights are transfer sizes.

| Site | What you get in 5 seconds | In 15 | In 60 | How it gets you to install |
| --- | --- | --- | --- | --- |
| [Rex](https://superlogical.com/rex) | One sentence, and a desktop and a phone showing the same live session | The app in the page works: you can change tabs and answer a permission prompt | A grid where each tile runs one feature | Download and Docs in the first screen, by platform |
| [Hex Annotate](https://anoma.ly/hex/annotate) | A headline with a typo, circled: "Circle 'webiste' or press Play" | You draw on the page, and your line joins the demo | The demo runs 125 seconds, with "Skip the demo" | Download never leaves the screen |
| [Omarchy](https://omarchy.org/) | A pixel logo and one line | A theme changer you can use | A very long page of pictures | "Get Omarchy", then a manual of 50 chapters |
| [Dux](https://duxlabs.dev/) | "Modern Desktop for…" and a rotating list of compositors | A terminal types the install line | Features and distributions | One `curl` line |
| [Noctalia](https://noctalia.dev/) | One sentence about a family of projects | Screenshots | Links to each project | Docs per project |
| [Caelestia](https://github.com/caelestia-dots/shell) | A README that opens with a video | Install steps | An FAQ | Package names |
| [Linear](https://linear.app/) | A headline over the real product, drawn in HTML | The product is readable at full size | One idea per screen | Sign up |
| [Raycast](https://www.raycast.com/) | "Your shortcut to everything." | A keyboard you can press | Extensions | Download, and a Homebrew line |

How they are made, and what it costs:

- **Rex** draws 34 canvases and plays 2 videos. It loads 7.4 MB in 123 requests, and the first second shows only a gradient.
- **Hex** is one canvas scene and no video: 843 KB in 16 requests. It is the lightest and the one you remember.
- **Linear** has 418 requests and 3.7 MB. **Raycast** has 3.7 MB, and its button is blank for the first second. **Omarchy** has 3.5 MB. **Dux** has 1.8 MB. **Noctalia** has 421 KB.

**The interaction worth learning** is the one Rex and Hex share. You don't watch a feature, you do it, and the page changes because you did.

## The one idea

**The first screen is a kuwai desktop, and the agent in it is working on the page you are reading.**

It wants to run a command. Until you hold Allow in the island, it can't. Then the headline becomes the one its diff promised: "You said yes. Then it ran." If you deny it, nothing changes.

Why this and not a film or a grid:

- It is the reason to use kuwai, done once by hand in about five seconds.
- The result is something you can see is true, because it happened to the page.
- The same island is the site's navigation. `Ctrl+K` searches the real manual and does sums.
- It needs no video, so it is on screen within a second.

Rules that keep it honest: it says "Pretend agent, real behaviour". It has no invented users, quotes or live numbers. Hold time comes from `Theme.qml`, shortcuts from the manual, theme and scene counts from the repository (`site/src/lib/facts.ts`), so a wrong one fails the build.

Without JavaScript the first screen is a finished picture of the same moment, and everything below it is unchanged.

## The launch film

One calm day, from 09:41 to the next 09:41, with kuwai's fox at both ends. Each shot shows one thing and says at most five words, always in the same place. Our own pictures carry the day (Water eaves in the morning, Paper fold in the afternoon, Moon reeds at night); the one burst of colour is the theme change. `python3 site/clips/launch.py` makes it from nothing: 16:9 and 9:16, each with its own staging, with and without sound, a small one for the web, posters and captions.

| Clock | Shot | Words | What it shows |
| --- | --- | --- | --- |
| 09:41 | The pointer reaches the notch, the fox drops out beside it, a click opens the question, you hold to allow | Answer from the notch. | `shell/modules/island/FoxDen.qml`, `shell/services/AgentAnswers.qml` |
| 10:20 | Apply, very close, then everything changes colour | One click. New colours. | `bin/kuwai-look` |
| 12:02 | The windows are gone, then they return | Restart. / Everything comes back. | `hypr/kuwai/resilience.lua` |
| 16:21 | A picture to the notch, dropped on My phone, and the phone | Drop it on your phone. | `lib/kuwai_phone.py` |
| 17:11 | You share your screen, then your screen and the viewers' copy of it side by side | You share your screen. / What you see / What they see / Private apps stay hidden. | `hypr/kuwai/features.lua` |
| 17:45 | Scattered windows, and Super+Alt+L puts them side by side | Windows everywhere? / One shortcut. | `hypr/kuwai/workspaces.lua` |
| 23:12 | The lock, the moon over still water | | `shell/modules/lock` |
| 09:41 | Nine tails, the name, and the fox follows your pointer | kuwai. Free, for Arch Linux. kuwai.kitsunekode.in | `shell/services/fox.mjs` |

The `hero` clip is the opening on its own, without words: the pointer, the fox, a click, the question, the hold, the fox once more, the name. It is the first thing people see on a feed. Five more clips show one feature each. All go round without a seam: `--make hero answer colours undo phone slow`.

- `day.py` is what happens, one function per shot. `reel.py` is the edit: where the camera goes, the words, the sounds. `lens.py` is the camera, `score.py` the sound, `props.py` the type and the page on the phone. `pretend.py` is the made-up update and slow computer.
- `--draft` plays the shots small and in real time, to try a story in minutes. `--shoot` only records and `--edit` only cuts. Name shots to record just those.
- **The slow camera.** A 4K desktop is too much for a laptop to draw and copy sixty times a second. So the test desktop runs on its own clock (`slow.c`, `--slow`), twenty-four times slower than ours. The shell, Hyprland and every program in it agree on that time, so each animation has its real length and its real curve, and every frame gets drawn. The same clock lets the notch show any hour.
- **What is staged.** The project, the notes and the agent's lines are samples; nobody in the film has a name. The question goes through kuwai's real ask files and gets the island's real answer. The update and its undo are a stand-in helper's words, drawn by the real panel; nothing is installed. The slow computer, and how long it has been on, is made up and judged by kuwai's own rules. The fox is set to Lively; a new install starts with Quiet. It comes out because the real pointer reaches the notch. Its last visit in the hero clip is called by the test hook, because a real one needs a job of five minutes. The notch waits 0.4 s before it grows under the pointer, not 0.22 s. The windows were scattered before the camera started; the shortcut and what it does are real. Two frames are drawn around the shared screens, and both pictures in them are real: one is the desktop, the other is what a screen recorder gets. The restart is every window closed at once; the offer and the way back are real. The transfer is real: kuwai's own helper sends the picture to a stand-in phone (`handset.py`) on a made-up network inside the sandbox, and the take fails if a single byte is different. The film leaves out the question about trusting the network; the short clip shows it. The phone is drawn. The rest is the shell as it ships.
- The pictures of the two themes come from `KUWAI_FILM_THEMES`; kuwai's own are in the shell. Films, takes and those pictures stay out of the repository. Web copies are in `site/public/media/film`.

Three shorter films show how to use kuwai: on the manual's first page, on the install page and on the agents page. Their scripts, and what is staged in them, are in [EXPLAINERS](EXPLAINERS.md).

## Clips

```sh
python3 site/clips/make.py --list
python3 site/clips/make.py ask                 # wide and tall
python3 site/clips/make.py ask --shape tall    # one of them
```

Each run starts a private test desktop, plays the scene, and writes `NAME-16x9.mp4`, `NAME-9x16.mp4` and a poster for each to `/var/tmp/kw-site/clips`. Nothing is committed. Three test desktops may run on a machine, so it waits for a place.

### Add one

Add a function to `site/clips/scenes.py`:

```python
@scene("name", "What happens, in one sentence.", poster=4.0, scale={"wide": 1.5, "tall": 1.5})
def name(s):
    s.wallpaper("aurora.jpg")          # dress the desktop
    s.window("paper", NOTES)
    s.roll()                           # the camera starts here
    s.say("One short caption.")
    s.key("SUPER+A")                   # real keys and a real pointer
    s.until("the thing you claim", lambda: s.ipc("target", "state") == "open")
    time.sleep(1.5)
```

- **One idea.** Ten to fifteen seconds. The payoff starts in the first two.
- **Prove the caption.** Use `s.until` before you say something happened. A take that misses then fails instead of lying.
- **Real speed.** The camera keeps every frame the desktop drew, with its time. A slow moment stays slow. `make.py` prints the frame gaps, so retake when the machine is busy.
- **Only fonts we may show.** The stage hides Apple's fonts and uses Geist, as a new install does.
- `scale` must divide 936 (wide) and 1596 (tall). A panel wider than the tall screen needs a smaller scale.
- A scene with `held="reason"` is skipped until it is asked for by name.

### Held: sharing

The clip that shows what others see while you share is written but not published. It was held on 23 December 2026: after about half a second without a change, Hyprland said the capture had stopped, kuwai lifted its cover, and the next change sent one uncovered frame. The first frame of every new share was uncovered too.

That cause is fixed. Private windows and the island are now covered for every capture all the time, and kuwai lifts the cover only for your own screenshots. `kuwai-sandbox-session scenario share-cover` checks it frame by frame, as a recorder and through the screen-share portal. Before the clip or the claim goes out, run that scenario on the release and check once with a real call (done on 24 December in Chrome: 283 frames received by the other side, none with a private thing). The clip may say that chat apps, password managers, notifications and the island are hidden. It may not say that every recorder is covered: [Security](../manual/security.md#sharing-your-screen) lists what isn't.
