# ADR-014: Hardware Video Decode, GPU Routing, and Browser/Player Defaults

- **Status:** Accepted
- **Date:** 2026-12-03
- **Related:** [ADR-002](ADR-002-gpu-renderer-and-frame-scheduling.md), [ADR-013](ADR-013-fullscreen-without-modesets.md)

## Context

An audit of this hybrid laptop (Intel Raptor Lake-S UHD `8086:a78b` on `/dev/dri/renderD128` with `intel-media-driver` 26.3.5, plus NVIDIA RTX 4050 Max-Q `10de:28e1` on `/dev/dri/renderD129` with `nvidia-utils` 620.73.04 and `libva-nvidia-driver` 0.0.18; external monitor `DP-3` at 2560×1440 @ 200 Hz, 10-bit) showed hardware decode was broken or missing across most video paths:

- **Brave 158.1.100.62** (`brave-flags.conf`): had two separate `--enable-features=` lines (Chromium drops the first), obsolete Chromium <131 feature names (`VaapiVideoDecoder`, `VaapiVideoDecodeLinuxGL`, removed in Chromium 156+/158), and `--disable-features=UseChromeOSDirectVideoDecoder`.
- **Google Chrome 158.0.8127.88** (`chrome-flags.conf`): had `AcceleratedVideoDecodeLinuxGL`, `AcceleratedVideoDecodeLinuxZeroCopyGL`, `VaapiOnNvidiaGPUs`, and `--use-gl=angle --use-angle=gl`, but lacked `VaapiIgnoreDriverChecks` and `AcceleratedVideoEncoder`.
- **Electron / Chromium apps**: `chatgpt-desktop` 26.1123 (Chromium 158.0.8127.89), `youtube-music` (`pear-desktop-bin` 3.12.1, Electron 45.3.2 / Chromium 156.0.8078.100), `vesktop` 1.7.2 (Electron 45.5.0 / Chromium 156.0.8078.109), `code-flags.conf`, and `electron-flags.conf` (system `electron43` 43.8.9 / Chromium 150.0.7871.250) all lacked hardware video decode/encode features; `chatgpt-flags.conf` and `youtube-music-flags.conf` also had a space-broken `--enable-features=UseOzonePlatform TouchpadOverscrollHistoryNavigation`.
- **Firefox 161.0.1 and Zen 1.25b**: `hypr/kuwai/gpu.lua` exported `LIBVA_DRIVER_NAME=nvidia` and `NVD_BACKEND=direct` when docked on NVIDIA, but did not export `MOZ_DISABLE_RDD_SANDBOX=1` (required by `libva-nvidia-driver` inside Mozilla's seccomp RDD sandbox) and did not explicitly export `LIBVA_DRIVER_NAME=iHD` / `radeonsi` when the iGPU drew the session.
- **mpv 0.42.0**: kuwai shipped no default `mpv.conf`. The owner's `mpv.conf` hardcoded `hwdec=nvdec`, which wakes a sleeping dGPU when undocked on Intel; conversely, `mpv --hwdec=auto-safe` probes `nvdec` before `vaapi`, also waking a sleeping dGPU on Intel unless `vaapi` is ordered first on iGPU sessions.
- **Live wallpaper & screensaver**: already offloaded to the iGPU via `lib/igpu.sh` (`vaapi,vaapi-copy` on Intel/AMD; `vaapi-copy` on NVIDIA docked; `nvdec-copy` on NVIDIA-only).
- **Koi pond**: interactive pond (`lib/koipond/pond_surface.py`) renders WebGL2 in WebKitGTK and refuses software renderers; offline loop rendering (`lib/koipond/render.py`) probes `hevc_nvenc` for `quality` and falls back to `libx265`.

## Decision

### 1. Compositor-matched interactive decode, iGPU-pinned ambient loops

Interactive foreground players (browsers, Electron, mpv) decode on the **primary compositor GPU** (`K.gpu.primary`):

- **Intel primary (undocked / battery / balanced, or Intel-only):** decode on **Intel iGPU** (`LIBVA_DRIVER_NAME=iHD`, falling back to `i965`). Keeps the NVIDIA dGPU in D3cold runtime suspend (~0 W dGPU vs 13–26 W active) and gives zero-copy DMA-BUF from the Intel VCS engine to the compositor.
- **NVIDIA primary (docked on DP-3, or NVIDIA-only):**
  - **Browsers & Electron:** decode on **NVIDIA** (`LIBVA_DRIVER_NAME=nvidia`, `NVD_BACKEND=direct`, `MOZ_DISABLE_RDD_SANDBOX=1`) via `libva-nvidia-driver` -> NVDEC. Chromium/Electron run EGL/ANGLE on the compositor GPU, so decoding on Intel while NVIDIA composes requires a cross-GPU copy or CPU readback (measured at ~50% extra CPU at 1440p60 10-bit).
  - **mpv:** decode via native **NVDEC** (`hwdec=nvdec,auto-safe`) into `vo=gpu-next` (`gpu-api=vulkan`, `gpu-context=waylandvk`). Native CUDA/NVDEC avoids `libva-nvidia-driver` wrapper overhead and drew less power in full-throttle benchmarks (12.9–19.6 W vs 22.1–25.8 W via NVIDIA VA-API).
  - **Ambient background loops (live wallpaper and screensaver):** stay pinned to the Intel/AMD iGPU via `lib/igpu.sh`, keeping NVIDIA's NVDEC engine and VRAM free for foreground browsers, games, and `gpu-screen-recorder`.
- **AMD primary / AMD-only:** `LIBVA_DRIVER_NAME=radeonsi`, VA-API decode and encode.
- **Snapdragon / aarch64 Qualcomm:** V4L2 video decode (`--use-angle=gles-egl`, `AcceleratedVideoDecoder,PreferV4L2VideoAcceleration`), following Omarchy (`625fb3828`, `538162367`).
- **No GPU / software (`none`):** leave browser flags untouched and report CPU decode.

### 2. Per-codec hardware capabilities (verified with `vainfo` and `ffmpeg`)

| Codec | Intel Raptor Lake-S UHD (`8086:a78b`, `iHD` 26.3.5) | NVIDIA RTX 4050 Max-Q (`10de:28e1`, `620.73.04`, `libva-nvidia-driver` 0.0.18) |
|---|---|---|
| H.264 | Decode + Encode (VA-API) | Decode (NVDEC / VA-API) + Encode (NVENC) |
| HEVC 8 / 10 / 12-bit | Decode + Encode (VA-API) | Decode (NVDEC / VA-API) + Encode (NVENC) |
| VP8 | Software | Decode (NVDEC / VA-API) |
| VP9 8 / 10-bit (P0–P3 / P0,P2) | Decode + Encode (VA-API) | Decode (NVDEC / VA-API), no NVENC |
| AV1 8 / 10-bit (Profile 0) | Decode only (VA-API) | Decode (NVDEC / VA-API) + **Encode (NVENC, Ada Lovelace)** |

Note: `libva-nvidia-driver` exposes **decode (`VAEntrypointVLD`) only**; hardware encode on NVIDIA goes through NVENC (`ffmpeg`, `gpu-screen-recorder`), not VA-API.

### 3. Chromium / Electron Wayland flags (Chromium 150–158, Electron 43–45)

Binary inspection of installed Chrome 158, Brave 158, ChatGPT Desktop (Chromium 158), Vesktop (Electron 45.5 / Chromium 156), YouTube Music (Electron 45.3 / Chromium 156), and Electron 43.8 (Chromium 150) confirms all six ship the current `media/base/media_switches.cc` features (stored with 2-arg `BASE_FEATURE` `k`-prefixes in Chromium 156+):

- **Intel / AMD (VA-API):**
  `--enable-features=AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,AcceleratedVideoEncoder`
  (matching Omarchy PR `#20376` / commit `43821cb7e`).
- **NVIDIA (`libva-nvidia-driver` >= 0.0.18 + proprietary >= 555):**
  Adds `VaapiIgnoreDriverChecks,VaapiOnNvidiaGPUs` to `--enable-features=` plus `--ignore-gpu-blocklist`, `--use-gl=angle`, `--use-angle=gl` (never overriding an existing user `--use-gl=` / `--use-angle=`). `AcceleratedVideoEncoder` is kept so hybrid laptops also get VA-API encode when booted undocked on Intel; on NVIDIA `libva-nvidia-driver` advertises no encode entrypoints, so it is a no-op there.
- **Snapdragon / aarch64 Qualcomm (V4L2):**
  `--use-angle=gles-egl` and `--enable-features=AcceleratedVideoDecoder,PreferV4L2VideoAcceleration` (matching Omarchy PR `#21353` / commit `625fb3828`).

**Known NVIDIA + Chromium Wayland hazards:**
NVIDIA's proprietary EGL + `libva-nvidia-driver` has a history of green/pink frames and GPU-process crashes under Wayland when DMA-BUF modifiers mismatch or Vulkan video interop is enabled (`crbug.com/1492880`, elFarto `nvidia-vaapi-driver` issues). Pinning ANGLE GL (`--use-gl=angle --use-angle=gl`) and `NVD_BACKEND=direct` with `libva-nvidia-driver` >= 0.0.18 mitigates this. If a driver or Chromium regression causes green frames, remove `AcceleratedVideoDecodeLinuxZeroCopyGL` (or `VaapiOnNvidiaGPUs`) from the affected `*-flags.conf` as an escape hatch.

### 4. mpv defaults, 10-bit display pipeline, and power-situation quality profiles

**Why "best quality" lives in rendering, not decode:** H.264, HEVC, VP9, and AV1 are bit-exact specifications. Decoding a 10-bit HEVC or AV1 stream on Intel QuickSync (`iHD` VA-API), NVIDIA NVDEC, or CPU produces identical `p010le` planes. Switching an undocked session from `hwdec=nvdec` to `hwdec=vaapi` costs zero decode quality while keeping the RTX 4050 in D3cold (0 W). Visible quality differences come from `vo=gpu-next` (`libplacebo`) rendering:

- **`gpu-next` vs `gpu`:** all profiles stay on `vo=gpu-next` (`gpu-api=vulkan`, `gpu-context=waylandvk`). Compared to legacy `vo=gpu`, `libplacebo` keeps 16-bit float intermediate precision through to 10-bit `XR30` output, handles `wp-color-management-v1` / `target-colorspace-hint` cleanly, and provides modern dynamic HDR tone mapping.
- **Luma & chroma scalers:** most video is 1080p upscaled to 2560×1440 (1.33×) or 4K downscaled to 1440p (0.67×), and virtually all video is 4:2:0 so even native 1440p upscales 1280×720 chroma 2×. `ewa_lanczossharp` with `scale-antiring=0.6` (and `cscale=ewa_lanczossharp`, `cscale-antiring=0.6`) gives circularly symmetric EWA Jinc sharpness with ringing suppression (`ewa_lanczos4sharpest` adds ringing and ~1.6× taps for negligible gain); `dscale=mitchell` handles 4K downscaling cleanly. `spline36` + `hermite` is a much cheaper separable 2-pass alternative for Balanced; `bilinear` uses a single hardware tap on Battery.
- **Debanding:** `deband=yes` smooths 8-bit/low-bitrate gradient banding in Quality (preserving any user `deband-iterations`/`threshold`/`range`/`grain` tuning in `mpv.conf`; kuwai's seeded default uses `2`/`35`/`16`/`16`). Off in Balanced and Battery.
- **10-bit dithering:** `DP-3` runs 10-bit (`XR30`). `dither=fruit` + `dither-depth=auto` queries the swapchain depth (10-bit on `DP-3`, 8-bit on 8-bit panels) to prevent quantization banding without 8-bit truncation. Disabled (`dither=no`) on Battery.
- **HDR tone mapping without modesets ([ADR-013](ADR-013-fullscreen-without-modesets.md)):** `target-colorspace-hint=auto` + `target-colorspace-hint-mode=source` + `tone-mapping=bt.2446a` keeps SDR content tagged SDR (preventing DP-3 HDR modeset blackouts) and tone-maps HDR cleanly when HDR is off. Quality enables dynamic per-frame peak metering (`hdr-compute-peak=auto`, `hdr-peak-percentile=99.995`, `hdr-contrast-recovery=0.30`); Balanced and Battery use static metadata (`hdr-compute-peak=no`, `allow-delayed-peak-detect=yes`).
- **200 Hz pacing & interpolation:** per ADR-013, `DP-3` stays fixed at 200 Hz (no 120 Hz Movie modeset, no VRR toggle for video). In Quality, `video-sync=display-resample` + `interpolation=yes` + `tscale=oversample` eliminates 24 fps (8:8:9) and 60 fps (3:3:4) pulldown judder by blending only the fractional straddling refresh — zero soap-opera blur. Balanced and Battery use `video-sync=audio`, `interpolation=no` so the GPU renders only at source frame rate.

#### Power-situation profile table (`home/.config/mpv/kuwai-profiles.conf`)

| Setting | **Quality** (`[kuwai-quality]`, Docked) | **Balanced** (`[kuwai-balanced]`, AC undocked) | **Battery** (`[kuwai-battery]`, Unplugged) |
|---|---|---|---|
| Trigger situation | `docked` (or `KUWAI_VIDEO_PROFILE=quality`) | `balanced` (or `KUWAI_VIDEO_PROFILE=balanced`) | `battery` (or `KUWAI_VIDEO_PROFILE=battery`) |
| Decode & interop | Active route: `[kuwai-nvidia]` (`hwdec=nvdec,auto-safe`, `gpu-hwdec-interop=cuda`, `vulkan-async-compute=no`) or `[kuwai-igpu]` (`hwdec=vaapi`, `gpu-hwdec-interop=vaapi`) | Active route (`[kuwai-igpu]` on Intel/AMD; `[kuwai-nvidia]` if NVIDIA is compositor primary) | Always `hwdec=vaapi`, `gpu-hwdec-interop=vaapi` (never probes NVDEC; dGPU stays asleep) |
| `vo` / `gpu-api` | `gpu-next` / `vulkan` (`waylandvk`) | `gpu-next` / `vulkan` (`waylandvk`) | `gpu-next` / `vulkan` (`waylandvk`) |
| Luma / downscale | `scale=ewa_lanczossharp`, `scale-antiring=0.6`, `dscale=mitchell`, `correct/linear-downscaling=yes`, `sigmoid-upscaling=yes` | `scale=spline36`, `dscale=hermite`, `correct/linear-downscaling=yes`, `sigmoid-upscaling=yes` | `scale=bilinear`, `dscale=bilinear`, `correct/linear-downscaling=no`, `sigmoid-upscaling=no` |
| Chroma upscale | `cscale=ewa_lanczossharp`, `cscale-antiring=0.6` | `cscale=spline36` | `cscale=bilinear` |
| Deband | `deband=yes` (keeps user `deband-*` tuning) | `deband=no` | `deband=no` |
| Dither | `dither=fruit`, `dither-depth=auto` (10-bit on DP-3) | `dither=fruit`, `dither-depth=auto` | `dither=no` |
| HDR tone mapping | `tone-mapping=bt.2446a`, `hdr-compute-peak=auto`, `hdr-peak-percentile=99.995`, `hdr-contrast-recovery=0.30` | `tone-mapping=bt.2446a`, `hdr-compute-peak=no`, `allow-delayed-peak-detect=yes` | `tone-mapping=bt.2446a`, `hdr-compute-peak=no`, `allow-delayed-peak-detect=yes` |
| Sync & motion | `video-sync=display-resample`, `interpolation=yes`, `tscale=oversample` | `video-sync=audio`, `interpolation=no` | `video-sync=audio`, `interpolation=no` |

Note that `[kuwai-igpu]` and `[kuwai-battery]` set `hwdec=vaapi` (not `vaapi,auto-safe`) and `gpu-hwdec-interop=vaapi` so codecs unsupported by Intel VA-API (such as VP8) fall back to CPU software decode rather than falling through to `nvdec` and waking a suspended dGPU.

#### Selection mechanism (`home/.config/mpv/scripts/kuwai-profile.lua`)

mpv cannot watch kuwai's power state natively. We chose a pure-Lua mpv script over `profile-cond` and over a generated include file:

- **Zero cost at rest, zero polling:** runs only inside `mpv` when a video opens; no daemon, timer, or shell hook.
- **Follows live situation changes:** `KUWAI_GPU_PROFILE` in the session environment is frozen at Hyprland login and stays stale when unplugging mid-session. The script reads `KUWAI_VIDEO_PROFILE` (explicit override), then `$XDG_STATE_HOME/kuwai/power-situation` (maintained live by `PowerMode.qml`) vs `$XDG_RUNTIME_DIR/kuwai-gpu` (`profile=`, taking `kuwai-gpu` only when its mtime is strictly newer, e.g. immediately after login before the shell settles), then `KUWAI_GPU_PROFILE`, then `/sys/class/power_supply/*/online`, then route default.
- **Applies before VO and decoder open:** top-level script execution in mpv 0.42.0 runs after `mpv.conf` parsing and before `on_load` / VO / hwdec initialization, so `hwdec=vaapi` and `gpu-hwdec-interop=vaapi` take effect before mpv ever probes CUDA/NVDEC. Re-checks cheaply on `start-file` (playlist transitions) as a no-op unless the situation changed, and exposes `script-message kuwai-profile [auto|quality|balanced|battery]`.
- **Respects explicit CLI flags:** parses `/proc/self/cmdline` so `mpv --profile=low-latency` (or `--profile=kuwai-battery`, `--profile=nvidia`) is never overridden and `--hwdec=...` is preserved.

### 5. Single route helper, non-destructive migrations, and doctor lines

- `bin/kuwai-video` is the single implementation of:
  - route detection (`route [--json]`), reusing `$XDG_RUNTIME_DIR/kuwai-gpu`, `KUWAI_GPU_PRIMARY`, `/sys/class/drm/renderD*/device/vendor`, and Qualcomm DT detection;
  - active video profile detection (`profile [--json | --doctor]`), sharing the exact same priority order as `kuwai-profile.lua`;
  - idempotent Chromium/Electron flag-file merging (`apply`);
  - minimal, section-aware `mpv.conf` migration (`mpv [--dry-run | --undo]`), replacing top-level hardcoded `hwdec=nvdec` with `hwdec=auto-safe`, inserting `include=~~/kuwai-profiles.conf` in the default section, leaving all other lines and named profiles (including `[nvidia]`) intact, seeding `kuwai-profiles.conf` and `scripts/kuwai-profile.lua` when absent, backing up to `$XDG_STATE_HOME/kuwai/backups/video-mpv/`, and supporting clean atomic `--undo`;
  - missing-package suggestions (`packages`, suggest only, never install);
  - short doctor checks: `Video: GPU decode` / `Video: CPU decode` (`doctor`) and `Video profile: <Quality|Balanced|Battery> (<route>)` (`profile --doctor`).
- `bin/kuwai-home` copies (seeds) user-editable defaults (`*-flags.conf` and all files under `.config/mpv/`) only when absent, so existing user files are never replaced with symlinks.
- `migrations/0010-hardware-video-flags.sh` runs `kuwai-video apply` and `migrations/0011-mpv-quality-profiles.sh` runs `kuwai-video mpv`, both under Landlock with `# touches:` undo protection.
- `lib/omarchy.sh` reconciles Omarchy's `chrome-flags.conf` and `chromium-flags.conf` inside the adapter.

## Measured Headless Proof (2560×1440 @ 60 fps synthetic `testsrc2`)

Real-time 1× paced decode (`ffmpeg -re -t 5`, zero-copy `-hwaccel_output_format`):

| Codec | CPU sw | Intel VA-API (`iHD`) | NVIDIA CUDA (NVDEC) | NVIDIA VA-API (`direct`) |
|---|---|---|---|---|
| H.264 8-bit | 62.1% CPU | **5.3% CPU**, 23.8% iGPU VCS, 0 W dGPU | **9.4% CPU**, 15.1% avg / 73% pk NVDEC, 14.1 W | **12.9% CPU**, 12.2% avg / 22% pk NVDEC, 14.4 W |
| HEVC 10-bit | 68.9% CPU | **6.8% CPU**, 12.8% iGPU VCS, 0 W dGPU | **10.9% CPU**, 6.0% avg / 34% pk NVDEC, 24.4 W | **16.7% CPU**, 5.3% avg / 33% pk NVDEC, 21.5 W |
| VP9 8-bit | 35.3% CPU | **4.4% CPU**, 8.3% iGPU VCS, 0 W dGPU | **7.9% CPU**, 7.8% avg / 42% pk NVDEC, 14.2 W | **10.8% CPU**, 6.3% avg / 13% pk NVDEC, 14.1 W |
| AV1 10-bit | 93.4% CPU | **4.3% CPU**, 13.0% iGPU VCS, 0 W dGPU | **6.4% CPU**, 7.8% avg / 22% pk NVDEC, 13.8 W | **9.9% CPU**, 11.8% avg / 59% pk NVDEC, 14.7 W |

Headless `mpv --vo=null --ao=null` on AV1 10-bit 1440p60 (`hwdec=no`: 82.0% CPU; `hwdec=vaapi-copy`: 56.1% CPU + 12.5% iGPU VCS; `hwdec=nvdec-copy`: 20.0% CPU + 7.7% avg NVDEC, 13.8 W) quantifies the ~50% CPU penalty of cross-GPU/RAM frame copies at 1440p60 10-bit, reinforcing compositor-matched zero-copy decode.

### Per-profile end-to-end `vo=gpu-next` measurements (2560×1440 @ 60 fps 10-bit synthetic `testsrc2`, 2026-12-04)

Measured with real `mpv` 0.42.0 + `kuwai-profile.lua` + `kuwai-profiles.conf` and zero live desktop windows: Intel profiles ran zero-copy `waylandvk` + `vaapi[p010]` inside an isolated headless Hyprland compositor (`kuwai_wl_host.py` on `/dev/dri/renderD128`); NVIDIA profiles ran zero-copy `cuda[p010]` on `Xvfb` (`x11vk`, where CPU% reflects Xvfb's software framebuffer readback; decode-only `nvdec-copy` CPU is shown in parentheses). iGPU power is Intel RAPL uncore (`intel-rapl:0:1`), iGPU engine busy% is per-process i915 `fdinfo`, and dGPU process isolation is verified via `nvidia-smi pmon`:

| Profile & route | Codec | mpv CPU | iGPU uncore power / engine | dGPU power / `mpv` on NVIDIA |
|---|---|---|---|---|
| **Battery** (`kuwai-battery`, iGPU @ 60 Hz) | HEVC 10-bit | **6.5%** | **1.67 W** (+1.29 W over 0.38 W idle), 10.7% render / 7.1% video | **0 W** (`mpv` absent from `pmon`: 0% SM, 0% DEC) |
| **Battery** (`kuwai-battery`, iGPU @ 60 Hz) | AV1 10-bit | **6.0%** | **1.98 W** (+1.60 W over 0.38 W idle), 10.5% render / 6.4% video | **0 W** (`mpv` absent from `pmon`: 0% SM, 0% DEC) |
| **Balanced** (`kuwai-igpu` + `kuwai-balanced`, iGPU @ 165 Hz) | HEVC 10-bit | **4.9%** | **4.40 W** (+3.49 W over 0.91 W idle), 26.2% render / 6.9% video | **0 W** (`mpv` absent from `pmon`: 0% SM, 0% DEC) |
| **Balanced** (`kuwai-igpu` + `kuwai-balanced`, iGPU @ 165 Hz) | AV1 10-bit | **4.9%** | **4.39 W** (+3.48 W over 0.91 W idle), 32.3% render / 6.3% video | **0 W** (`mpv` absent from `pmon`: 0% SM, 0% DEC) |
| **Quality** (`kuwai-nvidia` + `kuwai-quality`, Docked NVIDIA) | HEVC 10-bit | 10.5% decode (`nvdec-copy`) | 0.83 W (idle), 0% render / 0% video | **17.41 W** (+8.74 W over 8.67 W idle), 6.8% SM / 3.4% DEC |
| **Quality** (`kuwai-nvidia` + `kuwai-quality`, Docked NVIDIA) | AV1 10-bit | 10.7% decode (`nvdec-copy`) | 0.70 W (idle), 0% render / 0% video | **19.48 W** (+10.81 W over 8.67 W idle), 9.9% SM / 5.0% DEC |
| **Balanced** (`kuwai-nvidia` + `kuwai-balanced`, NVIDIA) | HEVC 10-bit | 10.5% decode (`nvdec-copy`) | 0.90 W (idle), 0% render / 0% video | **18.14 W** (+9.47 W over 8.67 W idle), 5.6% SM / 4.0% DEC |
| **Balanced** (`kuwai-nvidia` + `kuwai-balanced`, NVIDIA) | AV1 10-bit | 10.7% decode (`nvdec-copy`) | 0.70 W (idle), 0% render / 0% video | **16.45 W** (+7.78 W over 8.67 W idle), 1.8% SM / 5.0% DEC |

Forcing `KUWAI_VIDEO_PROFILE=quality` on the 32-EU Intel UHD at 2560×1440 @ 200 Hz drove iGPU render to 54–56% (4.25–4.33 W, 0 W dGPU) and bottlenecked frame pacing (`1.2%` VCS decode rate vs `6.9%` in Balanced), confirming why **Balanced** (`spline36`, no deband, no 200 Hz interpolation) is the right undocked AC default and **Quality** belongs on Docked / RTX 4050 (or stronger iGPUs).

## Consequences

- Existing flag files and `mpv.conf` are updated safely with backups, undo support, and zero lost user settings; fresh installs receive hardware-accelerated browser, Electron, and power-aware `mpv` defaults.
- Hyprland sessions export `LIBVA_DRIVER_NAME` (and `MOZ_DISABLE_RDD_SANDBOX=1` on NVIDIA) matched to the active compositor GPU at login.
- `kuwai doctor` reports `Video: GPU decode` (or `Video: CPU decode`) and `Video profile: <Quality|Balanced|Battery> (<route>)`, and `install.sh` suggests any missing VA-API driver package without installing it.
