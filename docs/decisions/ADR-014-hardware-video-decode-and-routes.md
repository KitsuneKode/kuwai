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

### 4. mpv defaults and 10-bit display pipeline

kuwai ships a portable default in `home/.config/mpv/mpv.conf` (seeded only when the user has no `mpv.conf`, never overwriting an existing one):

- `vo=gpu-next`, `gpu-api=vulkan`, `gpu-context=waylandvk`, `hwdec=auto-safe`
- Conditional profiles `[kuwai-igpu]` (`hwdec=vaapi,auto-safe` when `KUWAI_GPU_PRIMARY` is `intel`/`amd` or `LIBVA_DRIVER_NAME` is `iHD`/`i965`/`radeonsi`) and `[kuwai-nvidia]` (`hwdec=nvdec,auto-safe` and `vulkan-async-compute=no` when `KUWAI_GPU_PRIMARY=nvidia`). This prevents `mpv` from probing CUDA/NVDEC and waking a suspended dGPU on battery while still choosing native zero-copy NVDEC when docked.
- **10-bit display (`DP-3` 2560×1440 @ 200 Hz, 10-bit):** Both Intel `iHD` and NVIDIA NVDEC decode 10-bit HEVC/VP9/AV1 (`yuv420p10le` -> `p010le`) in hardware. `vo=gpu-next` (`libplacebo`) preserves 10-bit precision end-to-end without 8-bit truncation, while `target-colorspace-hint=auto`, `target-colorspace-hint-mode=source`, and `tone-mapping=bt.2446a` (per [ADR-013](ADR-013-fullscreen-without-modesets.md)) keep SDR content SDR (preventing HDR modeset blackouts) and tone-map HDR cleanly when HDR is off.

### 5. Single route helper, non-destructive migration, and doctor line

- `bin/kuwai-video` is the single implementation of route detection (reusing `$XDG_RUNTIME_DIR/kuwai-gpu` from `K.gpu`, `KUWAI_GPU_PRIMARY`, `/sys/class/drm/renderD*/device/vendor`, and `uname -m`/device-tree for Qualcomm), idempotent flag-file merging (consolidating any duplicate `--enable-features=`, keeping all other owner flags, backing up before edits, atomic replace), missing-package suggestions (suggest only, never install), and the short doctor check (`Video: GPU decode` / `Video: CPU decode`).
- `bin/kuwai-home` copies (seeds) user-editable defaults (`*-flags.conf`, `mpv/mpv.conf`) only when absent, so existing user files are never replaced with symlinks.
- `migrations/0010-hardware-video-flags.sh` runs `kuwai-video apply` on existing `*-flags.conf` files under Landlock with `# touches:` undo protection.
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

## Consequences

- Existing flag files are updated safely with backups and zero lost user flags; fresh installs receive hardware-accelerated browser, Electron, and `mpv` defaults.
- Hyprland sessions export `LIBVA_DRIVER_NAME` (and `MOZ_DISABLE_RDD_SANDBOX=1` on NVIDIA) matched to the active compositor GPU at login.
- `kuwai doctor` reports `Video: GPU decode` (or `Video: CPU decode`) in three words, and `install.sh` suggests any missing VA-API driver package without installing it.
