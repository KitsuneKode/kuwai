# Repeating the shell measurements

Run from a trusted checkout. Each command freezes the relevant files in a private directory under the output folder. Only that copy loads the Qt probe. The offline sandbox owns its home, Wayland socket and bus. It runs the pointer self-test before any UI work and stops by ID in a finally block. The host needs the session sandbox prerequisites, the Qt 6 development tools, g++, pkg-config and jemalloc headers.

```sh
out=$(mktemp -d /var/tmp/steady-XXXXXX)
python tests/perf/steady.py --out "$out" --revision HEAD~1 --busy
python tests/perf/steady.py --out "$out" --busy
python tests/perf/steady.py --out "$out" --worker
python tests/perf/steady.py --out "$out" --cycles 200 --gate
```

Each line is JSON. Compare the same monitor, build, host load and allocator options. The five island panels open twice by keyboard policy. Lock runs last and must reach the secure state. Each open includes 550 ms after synchronous IPC returns. The first and second openings distinguish cold setup from reuse in the same process. The fake home has wallpaper images, 180 synthetic history records before normal filtering, and 18 staged agents. The busy option repeatedly reads a private 64 MiB file in 64 KiB blocks with direct I/O, pacing requests by 0.5 ms. It requires a filesystem that supports direct I/O.

- `frame_ms` is the longest spacing between Qt Quick animation ticks including delay to the first tick. This is the spring clock. Physical presentation requires a separate display test.
- `beat_ms` is the largest gap between callbacks of a precise 2 ms GUI-thread timer. `beat_start_ms` and `beat_cpu_ms` locate that gap and show how much time the main thread spent executing during it. The rest includes scheduling, blocking and timer delay.
- `sync` and `sync_cpu_ms` describe the open call. `max_cpu_ms` is the greatest GUI-thread CPU time between any pair of callbacks. `cpu` covers the whole window using Linux schedstat. The probe adds work, so keep it out of idle power checks.

The repetition run previews and closes each entry in the island's panel registry, opens and dismisses an alarm card, switches the palette, requests alternate wallpapers, and toggles the dictation display. Notifications arrive in equal-sized batches per checkpoint through the private bus. The 48 ms steps stress interrupted transitions. A request can be coalesced or interrupted before animation completes. The test does not authenticate or repeatedly unlock a session.

Memory values are KiB. Add `anon` and `swap` for anonymous PSS with proportional swap. `allocated` is jemalloc's live allocation count in bytes divided by 1024. `js_heap` sums anonymous and swapped pages in Qt's named JavaScript GC mappings. These views overlap. Objects and QML timers are counted in reachable main-thread trees under the application, engine, windows, shell root and selected services. Unparented objects and unrelated engine internals may be missed. The file and watch counts come from the process file descriptors. Children are direct children across all threads.

The gate caps idle inotify instances at 80, checks settled resource counts against round five, and uses the existing panel-growth allowance between rounds 150 and 200. It reports excessive growth even if it might be allocator retention. For attribution, repeat separately with `--profile` and compare the saved heap samples with jeprof. Profiling changes allocation costs. Keep its numbers separate.
