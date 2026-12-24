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

## The intro film

Shot list, all from real recordings. No music, no voice, no speed-ups.

| Seconds | Shot | Caption |
| --- | --- | --- |
| 0–11 | The question arrives while you write. The island opens, you hold Allow, it runs, you go on typing | Claude needs a yes. You're writing. / Read it. Hold to allow. / It ran. You never left your note. |
| 11–21 | Clock, launcher, controls, music | This is a clock. / It's also the launcher. / And your controls. / And your music. / One shape. It folds away. |
| 21–31 | The switch from dark to light and back | One switch. / Your apps turn with it. / And back. |
| 31–40 | Lock, the power menu by keyboard, back in | Lock it. / Sleep, restart, shut down: all on the keyboard. / Just start typing to get back in. |
| 40–42 | The mark | kuwai. A Linux desktop for people who work with coding agents |

`python3 site/clips/intro.py` joins the clips. It only trims the end of a take.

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
