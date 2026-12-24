# Notice

kuwai is free software under the **GNU General Public License v3.0 or later**
(see [LICENSE](LICENSE)). Copyright © 2026 Manash Pratim Bhuyan and contributors.

Not covered by that license, and kept under their own terms:

| What | Where | Terms |
| --- | --- | --- |
| Koi pond preview | `shell/assets/screensaver/koipond.jpg` | Rendered from koipond, © 2026 koipond contributors. [MIT license](shell/assets/screensaver/koipond.LICENSE) |
| Wallpapers by other people | `shell/assets/wallpapers/` (Mountain, Curves, Kanazawa, Mount Fuji, Susuki grass, Small waves, Chikugo evening, Steppe night) | Mountain is CC BY-SA 4.0 (Andy Betts) and Curves is CC BY-SA 3.0 (Jakub Steiner); the changed pictures stay under those licences. The others are CC0 or public domain. Authors, sources and what was changed: [CREDITS.txt](shell/assets/wallpapers/CREDITS.txt) |
| Phosphor icons | `shell/assets/phosphor/` | MIT (its own `LICENSE` there) |
| Geist and Geist Mono | `shell/assets/fonts/` | SIL Open Font License 1.1 (its own `OFL.txt` there) |
| Agent and tool logos (Anthropic, OpenAI, Gemini, …) | `shell/assets/brands/` | Trademarks of their owners, used only to identify each agent; no endorsement implied |
| Kiro's mark | `shell/assets/brands/kiro.svg` | Drawn from T3 Code's `apps/web/src/components/Icons.tsx` (MIT, © 2026 T3 Tools Inc.); the mark is Kiro's |
| Pi's mark | `shell/assets/brands/pi.svg` | Pi's badge from its press kit (pi.dev/press-kit, pi.dev/favicon.svg; the site and project are MIT, © Earendil Inc. & contributors), drawn in white; the mark is Pi's |
| fx's mark | `shell/assets/brands/fx.svg` | fx's logo as Vercel Labs publishes it (fx.sh/brand/fx-logo-black.svg), drawn in white; fx's code is Apache-2.0, which grants no trademark rights: the mark is Vercel's, used only to identify fx |
| Emoji names and keywords | `lib/lists/emoji.db` | Built from Unicode's emoji-test.txt and CLDR annotations: Unicode License v3 (unicode.org/license.txt) |
| Nerd Font glyph names | `lib/lists/glyph.db` | Names from the Symbols Nerd Font (Nerd Fonts, MIT) |
| System tuning drop-ins | `system/tune/etc/`, `system/tune/usr/lib/systemd/system-sleep/kuwai-sleep-stats` | Adapted from Omarchy (github.com/basecamp/omarchy, MIT, Copyright (c) David Heinemeier Hansson); each file names its source. See docs/OMARCHY-PORT.md |
| Omarchy adapter | `hypr/kuwai/omarchy.lua`, `hypr/templates/{overlay.lua,follow-system-theme}`, `shell/services/{Omarchy.qml,omarchy.mjs}`, `lib/omarchy.sh`, `lib/omarchy-bin/`, `lib/omarchy-update-bin/`, `lib/look/omarchy.py` | MIT. See the license text below. |
| Design references (screenshots of other products) | `docs/design/inspiration/` | Belong to their authors; kept for study, not redistributed as part of kuwai |

Reference projects in `refs/` (not tracked) were read for ideas and rewritten
in kuwai's own code; see [docs/BORROWING.md](docs/BORROWING.md). No GPL-3 code
from them (Tide-island, Caelestia, end-4) was copied, and the license would
allow it if it were.

## Inspirations & acknowledgments

kuwai's craft, motion, and documentation take inspiration from several standout open-source and design-engineering projects (all code in kuwai is written independently unless listed in the table above):

- **[Sonner](https://sonner.emilkowal.ski/)** (Emil Kowalski) — notification toast stacking, spring physics, and damped swipe-to-dismiss choreography.
- **[Rex](https://superlogical.com/rex)** — quiet editorial landing typography, WebGL2 filmed software loops, and agent-native Markdown documentation.
- **[gyotaku](https://github.com/xevrion/gyotaku)** — visual README clarity and measured benchmark tables.
- **[Omarchy](https://omarchy.org/)** — Arch Linux desktop tuning patterns and system drop-in conventions.
- **[pocket-dots](https://github.com/diegoMalagrida/pocket-dots)** & **Panacea** — Hyprland desktop polish and Wayland island workflow explorations.

## Omarchy adapter license

Copyright (c) 2026 Manash Pratim Bhuyan and contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
