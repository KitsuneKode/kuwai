# Recovery and security checks, 23 December 2026

Tested from `bb9d5f92` on `t3/kuwai-security-reliability`. No changes to the
owner's session, root installation or stable channel. See [THREATS](THREATS.md)
for trust boundaries. A pass below applies only to the stated observation.

## Getting the island back

**Press Super+Ctrl+Alt+Backspace once** while unlocked. Hyprland runs
`kuwai restart` directly. Hyprland dispatches the command independently of the shell's event loop. It resets the unit's
failed-start count and restarts the shell. Apps launched in their own scopes
stay open. An unsaved panel draft can disappear. A working compositor and
session manager are required.

Times below are configured waits, not measurements of first visible pixels.
The manual path allows 4 seconds plus a 1-second kill grace for settings repair,
10 seconds plus a 1-second grace for the startup migration, up to 30 × 100 ms
for environment sync, 60 × 100 ms for notification handover and another
60 × 100 ms for load polling. Commands and service startup add time. The
restart tests use a stub shell and cannot measure compositor latency.

| Fault | Recovery and timing | Owner feedback and evidence |
| --- | --- | --- |
| Shell exits or is killed | Automatic restart after 1 s plus startup. Lock marker requests relocking. | A normal restart is silent. Five failed starts in 90 s trigger the fallback. Unit contract and fake recovery in `tests/session/test_shell_unit.py` and `tests/test_lock_recovery.py`. No real crash frame test. |
| Shell alive but frozen | The restart shortcut works immediately. The built-in frozen-shell watcher starts after 2 min, runs every minute with 10 s accuracy, ignores the first 60 s of a process and checks twice 6 s apart. Each bus reply can take 8 s plus overhead. At most two restarts per hour. | One restart notice on success. The watcher skips a different notification owner. See `bin/kuwai-hotwatch`, `systemd/kuwai-hotwatch.timer` and `tests/test_hotwatch.py`. |
| Surfaces missing after monitor changes | Shortcut while unlocked. While locked the shell checks for missing lock surfaces after 2 s and requests a restart only if one is missing. | Restart feedback on manual recovery. The lock check logs the incident. `tests/shell/stability.test.mjs`, `tests/hypr/test_outage.lua`. Physical unplug, frame coverage and restored keyboard focus remain unverified. |
| Shell lost notifications | Shortcut starts a fresh owner and retries the Dunst handover during startup. | One message says when notifications are unavailable or going to another app. A failed notification falls back to a compositor notice. A different persistent server is left running. `tests/settings/test_store.py` uses stand-ins. |
| Panel stuck or capturing keys | Esc for a responding panel. Otherwise use the restart shortcut. No panel needs to respond before the shortcut can dispatch. | Restart confirmation. `tests/hypr/test_notch_keys.lua` checks the binding. Delivery during an exclusive grab needs physical verification. |
| Broken settings | Last loaded values survive a rejected read. One explicit restart copies damaged bytes privately before restoring a valid last save, or defaults if none exists. Automatic restarts don't perform this repair. | One notice says restored, defaults or unchanged. Newer schemas and ambiguous data stay untouched. Eight simulated restart paths took 0.24–0.85 s including setup, with no real shell. `tests/settings/test_store.py`. |
| Shell never appears, or keeps stopping | After five failed starts in 90 s the fallback starts Waybar and hypridle, watches for file changes every 2 s and opens a window that needs no shell: **Go back a version**, **Start it again**, **What went wrong**. The restart shortcut still works beside it. | The window (`bin/kuwai-rescue`) and one notice. `tests/session/test_rescue.py`, and each button was clicked with a real pointer in a sandbox session. A missing compositor, a broken build or a failed login handoff can still need separate repair. |

## Faults exercised

| Fault | What happened | Evidence and remaining limit |
| --- | --- | --- |
| Broken user Lua during reload | The loader records one syntax error and accepts the corrected file on the next load. | `tests/hypr/test_user_dir.lua` executes the loader. No live reload. Code run before a runtime error can still have side effects. |
| Partial settings, full disk, incompatible state | Incomplete and future documents resist ordinary writes. A failed flush or replace keeps the original bytes and removes the temporary. Bad app lists rebuild. Malformed or future leases grant nothing. | `tests/settings/test_store.py`, `tests/act/test_{safety,live_faults}.py`. Injected ENOSPC before rename. No power-loss or post-rename durability claim. |
| Network disappears and returns | The connectivity handler issued “Offline” and “Back online” once each across repeated and unknown readings. | `tests/shell/net-extras.test.mjs`, fake NetworkManager readings. |
| Bluetooth adapter removed and replaced | Both scan timers, pending start and ownership now clear. A replacement resumes discovery. | `tests/shell/bluetooth-nearby.test.mjs`. Real pairing was not exercised. |
| Audio and portal unavailable or restarting | Missing or malformed volume is unavailable. The next valid reading works. Both portal units and PipeWire change between warning and healthy across four checks. | `tests/act/test_live_faults.py`, `tests/test_kuwai_doctor.py`. Simulated manager state. Actual portal negotiation, stream restoration and a single visible notice remain unverified. |
| Suspend and resume | Sleep waits for a confirmed lock. A late or missing acknowledgement has a warning path. Time accounting reanchors across sleep. | `tests/test_sleepguard.py`, `tests/test_kuwai_screentime.py`. No hardware sleep. |
| Clock change | A backwards jump invalidates pending and approved prompts. Plans and grants before their creation are refused. | `tests/shell/act-confirm.test.mjs`, `tests/act/test_safety.py`. Stored permissions still use wall time. This does not guarantee monotonic expiry across reboot or a smaller clock correction. |
| Helper hangs, floods or sends bad bytes | Desktop action helpers stop reading above 4 MiB, reject malformed replies and enforce deadlines of 2 s for tools and 5 s for shell calls. A subsequent good call works. | `tests/act/test_live_faults.py`, 5 MiB and sleeping fakes. Other helpers have separate limits. |
| 500 notifications | The history test retained 200 settled rows, released 476 senders and kept 24 live. | `tests/shell/notif-tidy.test.mjs` runs the production trim function. History eviction is deliberate. |
| Self-update interrupted | Stopping the updater after fetch, at shell or greeter validation, after fast-forward, after recording rollback, during migration and during activation now permits retry. Four late cases used to skip unfinished steps. | `tests/recovery/test_release_refs.py`. Seven disposable local Git cases with stub migrations and activation. Retry requires running the update again. In-flight Git writes, power loss, partial migration internals and privileged package operations remain unqualified. |
| NVIDIA module and installed driver differ | The health check reports the mismatch, the status parser rejects the failed probe and promotion has a guard. | `tests/session/test_kuwai_stack_health.py`, `tests/shell/systemstats.test.mjs`. Fake versions. A real driver change can require reboot. |

## Findings and fixes

| Severity | Finding and failing evidence | Change |
| --- | --- | --- |
| High | Two executors could enter the same saved action. An old plan could use a later grant. Broken lease records were accepted. | `b74325df` claims once under a file lock, rechecks the original grant and rejects unsafe files. A crashed claim requires a fresh plan. |
| High | An invalid share reading retained a previous clear state. A delayed unmute could contradict the current known share. | `97743016` invalidates the clear state on bad reads and checks unmute against the compositor state. |
| High | A release could advance without a saved pin. An interrupted update could skip migration or activation on retry. | `1d6184f5` requires atomic pin publication and a recovery record before the fast-forward. |
| Medium | External links and approval text could contain direction controls. Previously approved requests survived a clock rollback. | `66d97f54` rejects ambiguous external links, makes approval controls visible and revokes queued approvals on rollback. Plain text does not authenticate the sender. |
| Medium | A fixed cache temporary could follow a link. Action helpers buffered unrestricted replies. | `61dd075b` uses exclusive private temporary files, validates the cache and bounds helper output. |
| Medium | Restart left damaged settings unusable and silently left notification ownership elsewhere. | `ba12247c` repairs only on explicit restart, keeps a private damaged copy and gives one status message. |
| Low | Ctrl+C could be ignored by a background test runner. Initial cleanup alone could satisfy the assertion. Two metadata tests inherited the runner's mask. | `216b02eb` waits for a real demo beat, delivers the signal to its private process group and requires exit 130 and cleanup after a feed. Twelve repeated runs passed. The drift fixture now creates the expected modes under umask 077. |
| Low | A missing Bluetooth adapter left scan timers running. | `d16c2cd9` stops the timers and clears ownership on removal. Tests cover a replacement adapter, network outage and returning audio and portal units. |

## Verification limits

- The final Bun run passed 4,256 tests. The Python suite was split by directory with a private home and dead buses. Two initial failures under umask 077 came from the same greeter fixture. A separate native meeting test caught an incorrect initial mute during development. All three passed on rerun after correction. Across the parts and focused reruns, 3,206 Python tests passed and 16 were skipped. This was not a single clean run of the final commit.
- All 58 Hyprland Lua files passed under a disposable home. Offscreen QML compilation and the token, comment and Omarchy checks passed. The changed-scene gate returned 75 because the targeted slot was occupied. No visual gate or live session check is claimed.
- The owner or an independent reviewer should exercise a real lock crash, hotplug and exclusive keyboard grab, a receiver watching a portal stream, the greeter, polkit and the first-install trust path. Verify encrypted storage and swap, signed boot and recovery access separately. A local same-account compromise remains outside the managed agent boundary.

## Short soak

The shared headless pool remained occupied across two queues. I used a private
copy of the X11 test harness with bubblewrap, software Mesa, Xvfb, a synthetic
account, its own D-Bus and fake helpers. This ran Quickshell's real IslandBar,
notification server and services, without Hyprland, layer-shell, the lock or
physical input. It predates the final Bluetooth scan cleanup.

The bus acknowledged 500 notifications in 2.427 seconds, followed by 42 groups
of five. Do Not Disturb was on. An alert and calculator fixture appeared and
cleared every four seconds, with explicit garbage collection each cycle.
The final history contained 200 entries. Linear regression against elapsed
monotonic time used all 42 samples spanning 166.2 seconds.

| Measurement | First to last | Slope per minute |
| --- | --- | --- |
| Quickshell anonymous PSS plus swap | 175.11 to 172.41 MiB, peak 177.82 | −0.913 MiB |
| All processes in the private PID namespace | 7 to 8 | +0.470 processes |
| Quickshell file descriptors | 77 to 77 | 0 |
| Quickshell timerfd and POSIX timers | 0 to 0 in both counters | 0 |

Process count stepped up once around 120 seconds and stayed at eight for the last
14 samples. A late inventory included both udevadm and gvfsd. No early inventory
identifies which joined. Kernel counters do not count Qt logical timers.
The regular callback fired 176 times. A longer full-session run with Qt timer
instrumentation is still needed to rule out slow growth.

## Assessment

My provisional review scores are **8/10 for security** and **7/10 for reliability**.
The fixes improve approval, privacy, update and recovery behavior under controlled
faults. They do not establish security against a fully compromised user account.
Physical security, real service recovery, single-notice behavior, long-term resource
growth and recovery without a manual update retry still lack sufficient evidence
for 9.5. These are engineering judgments, not calibrated benchmarks.
