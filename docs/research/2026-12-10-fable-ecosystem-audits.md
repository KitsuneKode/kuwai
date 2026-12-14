# Ecosystem, Pain-Point & Launch Audits (2026-12-10, Claude Fable 5.2 High)

Archived from the three read-only Claude Fable 5.2 High audit delegate runs originally written to `/tmp/*-2026-12-10.md` (lost on the 2026-12-12 reboot). Source delegate threads in T3 Code remain linked under `8896ec06-2fd0-4dab-9d19-baa5080a4a90`.

---

## 1. Five-Repo Ecosystem Audit (`kuwai`, Reaper, Shuush/voxtype, Shiori/kura)

### Scorecard (2026-12-10)
| Product | Score | Verdict |
|---|---:|---|
| kuwai | 7.5 / 10 | Best-in-class safety & design discipline; GUI main thread carries too much (`QSG_RENDER_LOOP=basic`, JS springs, ~290 `Process` objects, 161 `JSON.parse` sites) |
| Reaper | 7.0 / 10 | Excellent capture reliability; pill exclusion, baked-in software cursor, and disconnected design tokens (215 raw colors vs 58 tokens) |
| Shuush + voxtype | 7.5 / 10 | Correctness-first dictation (already two-pass hybrid on Parakeet Unified EN 0.6B fp16 @ 2.3 GB VRAM); English-only, fork risk |
| Shiori (kura) | 5.5 / 10 | Fast and private, but zero OCR text across 1,032 screenshots + 1,398 images (pure filename search for ~75% of index) |
| The Glue | 4.0 / 10 | Thin, duplicated (22 capture binds across 3 stacks; 3 Tesseract pipelines not feeding Shiori), or silently broken |

### Key Technical Findings & Status (updated 2026-12-15)
1. **Reaper invisible always-on-top pill on Hyprland 0.57:**
   - KMS recording ignores compositor rules; `no_screen_share` on `reaper-*` layers paints a black box in screenshots/shares.
   - Window recordings: capture the toplevel via `ext-image-copy-capture-v1` (layers are never part of a toplevel, and omitting `paint_cursors` yields cursor-free frames even when hardware cursors are off).
   - Region recordings: relax `park.rs` so the pill stays visible outside the capture rectangle.
   - Monitor recordings: park on the second monitor (exists); single monitor needs a cropped dock strip or upstream Hyprland capture-exclusion.
2. **Shiori (kura) OCR:** Zero OCR text indexed on 2026-12-10; follow-up commit `fc7fc13` in `~/Projects/kura` (unpushed) added stale screenshot invalidation & OCR provenance.
3. **OTP clipboard hardening:** Fixed in `kuwai/reliability-integration` (off `cliphist` disk + 60 s selection-bound expiry).
4. **Hover mutating selection & Settings → Power split:** Fixed in `kuwai/reliability-integration`.
5. **Shell main-thread congestion & VRAM budget:** Desktop (~2.3 GB) + Parakeet fp16 (~2.3 GB) leaves ~1.2 GB headroom on 6 GB RTX 4050. Do not switch Quickshell to Vulkan/threaded without an A/B leak/latency proof.
6. **Remaining open:** Capture binds consolidation (22 → 8), Reaper token sync, HyDE reduction to an importer, native `ext-image-copy-capture-v1` capture.

---

## 2. Deep Shuush & kuwai Pain-Point Audit + Five Bold Directions

### Usage Reality (Nov 30 – Dec 9 logs)
- **Shuush is actually used as Voice-for-Agents:** of 91 journaled takes, 64% went to T3 Code and 30% to Kitty (0% browser/chat/mail).
- Live config was `PP_ORDER="groq local"` (404/457 takes went to Groq, 1 to local; `screen_chars=0` in 34/34 recent cleanups).

### Worst Pain Points Found
- **Shuush & `voxtype-fork-live`:**
  1. Focus guarded per window, not per pane/tab/thread (`take.rs:204-236`).
  2. Blind `"scratch that"` backspaces on unreadable fields (T3 Code) and no Vim normal-mode / TUI guard.
  3. Stock `voxtype` (what Shuush README sells) lacks focus guard, preedit, final pass, warm mic, and recovery; `voxtype-fork-live` is 142 commits ahead of upstream (0/10 PRs merged; upstream plans to drop ONNX Runtime at 2.0).
  4. Bluetooth warm-mic held headsets in 16 kHz HFP call quality for 30 s after each take.
  5. `fcitx5` / `IBus` users silently lose live text.
- **kuwai (external-user readiness):**
  1. `OllamaService.qml` hardcoded `~/Depot/kuwai-sandbox` while Python fell back to XDG — **fixed 2026-12-15**.
  2. Arch-only in practice (`checkupdates`, `kitty` required; no Quickshell/Qt version check; clean-room CI headless).
  3. Agent surface relies on three private integrations: kittymux state file, T3 Code internal SQLite schema, and a `mykitty-<pid>` socket.
  4. Theme sync stops at GTK, qt6ct, Kitty, Ghostty, Luciole (no Electron/browser sync).

### Five Bold Product Directions
1. **Reposition Shuush as "Voice for Agents"** (repo-symbol grounding, Prompt mode, direct delivery to pane/thread without stealing focus, agent last-message context).
2. **Tier 1 Shuush on stock `voxtype` + Fork Diet** (compiled delivery helper + `shuush-ime` binaries; shrink fork from 142 → ~40 commits with weekly upstream-merge CI).
3. **Open Agent Attention Protocol + `kuwai mcp` (`desktop.ask`)** replacing the three private agent integrations.
4. **Split `kuwai-shell` from `kuwai-session` behind a `Compositor` adapter** (~49 of 374 QML files import `Quickshell.Hyprland`; unlocks Niri & existing Hyprland setups).
5. **Project Contexts:** one shared state file read by workspaces, agents, Shuush vocabulary, and focus rules.

---

## 3. Production Readiness & Viral Launch Playbook

### Verdict: No-Go Today (launch one by one, never as a bundle)
1. **1st: Shuush** (widest Wayland audience, smallest gate).
2. **2nd: Reaper — renamed first** (Cockos owns the registered `REAPER` trademark for audio/video production software; unify MIT/GPL repos).
3. **3rd: kuwai** (only after 5–10 outside testers on AMD/Intel/single-monitor/ultrawide succeed).
4. **Shiori (kura):** do not launch standalone (`shiori` on AUR is an unrelated Go bookmark manager; ship as kuwai's Files panel).

### Pre-Launch Gates (Day-1 Landmines)
- **README truth pass:** verify live memory (measured Pss_Anon vs RSS over hours), Shuush local vs Groq latency, and Reaper Hyprland 0.57 Lua syntax + NVIDIA software-cursor caveat.
- **AI-assisted transparency & repo hygiene:** be upfront about agent-assisted build; lead with signed releases & tests; keep internal planning docs clean.
- **Licensed art:** 14/17 themes pull unlicensed Wallhaven art — film all launch media on the 3 Wikimedia Commons themes.
- **Packaging:** real AUR packages / binaries instead of `curl | bash`.
- **Distribution tactics:** X requires native MP4 clips (link in first reply); Show HN best slot Monday 00:00 UTC; `r/LocalLLaMA` should lead with the 9-model local cleanup benchmark rather than an app announcement.
