# The site, third version: one day on a kuwai desktop

It builds on [SITE-2](SITE-2.md), which holds the first study and the clip recipe.

## The one idea

**The page is one day on a kuwai desktop, and it asks before it changes anything.**

It opens just before sunrise. An agent wants to change the headline you are reading, and an orange button beside the clock says so. Say yes and the headline changes and the sun comes up. Say no and it stays. From there, scrolling is time passing: the clock in the notch, the sky, the sea and the light or dark look of every window all follow. The notch stays in place the whole way, and each scene changes what it shows.

Why this one: a visitor learns what kuwai does by doing it once, in the first ten seconds, on the thing they are looking at. Everything after that is the same notch, used for the next thing in the day.

## What we studied

Opened on 24 December 2026 in our own headless browser at 1440 × 900 and 390 × 844. Weights are transfer sizes after going through the whole page. Rex is studied in SITE-2; the note here is only what a second, longer look added.

| Site | What it asks you to do | Weight | What we took, or left |
| --- | --- | --- | --- |
| [Rex](https://superlogical.com/rex) | Use the app in the page, next to a phone showing the same session | 2.5 MB, 0.54 MB in 5 s | Download never leaves the first screen. The working app is the pitch |
| [Anime.js](https://animejs.com/) | Scroll while one dial stays in the middle | 1.66 MB, 3 canvases | One object stays, the chapters change around it. Our object is the notch |
| [Oryzo](https://oryzo.ai/) | Play with one cork coaster for 41,691 px | 16.37 MB | One idea carried to the end is worth more than ten effects. Too long for us |
| [Don't Board Me](https://dontboardme.com/) | "Bounce a ball to get to the site" | 8.98 MB | A small act first makes you want the rest. Ours is optional: nothing is locked behind it |
| [Lando Norris](https://landonorris.com/) | Wait for a counter, then scroll | 3.25 MB, 20 canvases | One colour and one material, used everywhere. No counter for us |
| [Shopify Editions](https://www.shopify.com/editions/winter2026) | Walk through chapters from a list | 13.92 MB, 12 videos | A long page needs a sense of where you are. Ours is the clock |
| [Messenger](https://messenger.abeto.co/) | Walk around a small planet | 5.89 MB | Without WebGL 2 it showed only a notice. Our page is complete without WebGL and without scripts |
| [Ponpon Mania](https://ponpon-mania.com/) | Read a comic, panel by panel | 3.47 MB, 855 requests | The first click starts the story, with no text in the way |
| [Why Zero](https://why.zero.university/) | Move along one scale, with sound if you ask for it | 6.45 MB | Sound stays off until asked |
| [Lama Lama](https://lamalama.com/) | Wait for the loader | 15.47 MB, 32 videos | Still black after 5 seconds. A loader is a closed door |
| [Opal](https://www.opalcamera.com/opal-tadpole) | Look over a table of real objects | 150 MB | Real things, photographed well, need few words |

Our browser had no fast graphics during the study, so much of Oryzo, Anime.js and Why Zero came out blank in the pictures. What we say about those pages comes from their structure, their text and their traffic.

## The scenes

Hours live in `site/src/lib/story.ts`. The words follow Astra's copy, the staging follows Neon's storyboard.

| Hour | Scene | What the visitor does | What changes | How it leads to install |
| --- | --- | --- | --- | --- |
| 06:10 | Still running, or waiting for you? | Opens "Needs you", reads the command, holds Allow for 0.8 s or presses Deny | Allow changes the headline and brings up the sun. Deny leaves both | Install sits under the headline from the first frame |
| 09:30 | The terminal that asked | Presses "Go to the one that asked", answers, drags a window to an edge | The right window comes forward. The notch offers the next one | Install joins the notch and stays there |
| 13:03 | Screenshot to your phone | Drags a picture to the notch and drops it on My phone | The notch opens into three places. The phone shows the picture | |
| 14:45 | They see your work | Drags a line between two recordings of one shared screen | Your side shows the chat, theirs a black box | |
| 15:36 | Your other computers | Cuts the Wi-Fi between a laptop and the computer at home, then brings it back | The count at home goes on. The laptop catches up | |
| 17:15 | A second screen | Drags the monitor to a side of the laptop | "Keep this?" counts down. Do nothing and the monitor goes back | A mistake undoes itself |
| 21:12 | A game | Skips a stone across the sea | The notch leaves. Messages wait, and it says how many | |
| 23:24 | Try saying no | Asks the agent to ask again | Deny holds. A clip shows the same on a real desktop | Proof |
| 06:03 | Before you install | Reads four honest answers | Night turns to morning | Doubts |
| 07:51 | See what would change first | Copies the preview, then the install command | | The commands |
| 09:06 | Did the demo remind you of someone? | Shares the page, buys a coffee or sends a hardware report | | |

The wording in "Your other computers" is what kuwai prints: `lib/kuwai_computers_open.py` for the terminal and `shell/services/computers.mjs` for the notch.

## Motion

| When | What moves | How long |
| --- | --- | --- |
| Loading | Nothing. The first frame is finished HTML, and the sky is a gradient | 0 |
| First touch, scroll or key | The live sea fades in over the gradient | 700 ms |
| Opening a panel | The notch grows out of its own shape, on the shell's spring (300, 27.7) | about 350 ms |
| Opening with a key | The same, stiffer (560, 47.3) | about 250 ms |
| Holding Allow | The fill follows the hold and runs back on release | 800 ms |
| Sunrise | One slow spring for the hour. Everything else reads that hour | about 1.5 s |
| Scrolling | The hour follows the page and can turn round at any point | follows |
| Dragging | Windows, files and the monitor follow the pointer. Edges and slots show where things will land | follows |
| Letting go | A spring with the speed you gave it | about 400 ms |
| Leaving | Always faster than arriving | under 250 ms |

Everything can be caught halfway: springs start from where the thing is, at the speed it has. With reduced motion, the same states appear without the way between them, and the sea stands still. The stone game still moves, because you start it and it is a game.

The sea stops when nothing moves. It draws in fewer pixels when frames take longer than 34 ms, and gives way to the gradients if that isn't enough. Software graphics never start it.

## Look

Dark, Light and Time of day are in the notch's controls and are remembered. A visitor whose system prefers dark starts in Dark: the same day under a dimmed sky.

## What is held back

- **Windows, lamp and lock scenes** from the first draft are in commit `0e2c50b7`. The order above left no room for them.

## The film

"Watch the film" opens it in place, and `/#film` opens it from a link. It loads only then: 7.7 MB, or 4.7 MB as a tall cut for a phone held upright. Without scripts the button is a plain link to the file. `python3 site/clips/launch.py` makes the film again, and the two pictures of a shared screen come from its `sharing` shot.

The line under the film says what is staged: the phone is drawn, and the other computer is a second system on the same machine.

## Making things again

- Share pictures: `PLAYWRIGHT=… CHROMIUM=… bun site/cards.mjs` takes them from the real page.
- `bun site/budget.mjs` after a build: at most 60 KB of script and 1.5 MB for the first view.
- Sections below the fold are drawn when they come near. Their estimated heights are `--tall` in `site/src/styles/home.css`. Change them when a section's height changes, or jumping to a heading lands beside it.

## Measured

On 24 December 2026, from a local server, headless, on the one laptop we have (RTX 4050).

| What | Result |
| --- | --- |
| Lighthouse, phone: home, install, why free, docs, changelog | 100 in all four categories, layout shift 0 (changelog 0.003) |
| Home on Lighthouse's slow phone | First paint 1.2 to 1.3 s, largest paint 1.7 s, 153 KiB |
| Home on Lighthouse's desktop | First paint 0.3 s, largest paint 0.4 s |
| Script | 46.6 KB of the 60 KB limit |
| Frames at 1440 × 900, sea at full detail | 95 in 100 within 16.8 ms while holding Allow, scrolling and dragging a window |
| axe, light and dark, five panels open in turn | No findings |

The scores need a calm computer. With a load of 80 to 90 the same page got 67. First paint is over the 1 s we wanted: the smallest page on the site paints at 1.1 s in the same test.

## Being found

By search engines and by assistants that answer questions. Read on 24 December 2026.

| What we do | Why | Where it says so |
| --- | --- | --- |
| Every page has its own title, description, address and one `h1`, and answers its question in the first lines | Ordinary search work is also what Google's AI answers use | [Google](https://developers.google.com/search/docs/fundamentals/ai-optimization-guide) |
| Structured data only for what a page shows: the software, the page, breadcrumbs, videos | Breadcrumbs and videos can change how a result looks. Google shows app details only with ratings, and nobody has rated kuwai | [Software](https://developers.google.com/search/docs/appearance/structured-data/software-app), [video](https://developers.google.com/search/docs/appearance/structured-data/video) |
| No question-list or how-to markup | Google stopped showing question lists in May 2026 | [Google's changes](https://developers.google.com/search/updates#removing-faq-rich-result) |
| `robots.txt` names the crawlers and lets all of them in | Being left out of ChatGPT, Claude or Perplexity search is a choice made there | [OpenAI](https://developers.openai.com/api/docs/bots), [Anthropic](https://support.claude.com/en/articles/8896518), [Perplexity](https://docs.perplexity.ai/docs/resources/perplexity-crawlers) |
| `llms.txt` and a Markdown copy of each manual page, both made by the build | A guess. Google ignores them. Coding agents that read documentation may use them, and they cost nothing | [Google](https://developers.google.com/search/docs/fundamentals/ai-optimization-guide) |

New pages are for questions we can answer from having done the thing: `/agents/`, `/screen-sharing/` and `/compare/`. A page for every wording of a search counts as spam, and helps nobody.

- `bun site/check.mjs` after a build finds a page without a title, description, address or `h1`, broken structured data, dead links and pictures without a size. `budget.mjs` runs it too, so CI does.
- `/compare/` names other projects. Read their sites and source again before changing it, and change its date with it.
- What the manual says about unreleased parts comes from the headings under Unreleased in `CHANGELOG.md`. After a release the note goes away by itself.
- The film is described from `FILM` in `site/src/lib/schema.ts`. Its length is read from the file.
