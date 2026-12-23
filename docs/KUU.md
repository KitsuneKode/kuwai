# Kuu on Hyprland

Kuu is kuwai's local assistant for the desktop: say or type what you want, and it
moves windows, changes settings, reads the window in front and tells you which agent
needs you. It is off until you start it, needs no account and calls no hosted model.

## Every day

| Do this | What happens |
| --- | --- |
| **Super+F10** | Kuu starts listening. Its bowl stands beside the voice pill for as long as it does. |
| **Super+F10** again | Everything stops: listening, talking, watching and any open question. |
| Say “stop everything” | The same. |
| Cancel on the pill, or a right-click on the bowl | The same. |
| `kuwai kuu say "go to Chrome"` | One typed command, no microphone. |
| `kuwai kuu on`, `off`, `toggle`, `status`, `answer 2` | The same controls from a terminal. |

Kuu also ends by itself when the screen locks, you go away or the screen is being shared,
and after 30 minutes of listening. A typed command keeps it for 45 seconds, for a follow-up. Nothing keeps running and its permission
is handed back. Settings › Dictation has “Kuu answers out loud”, off at first.

Things to say: “which agents need me”, “take me there”, “put this on the other
screen”, “workspace three”, “make this full screen”, “what did I miss”, “do not disturb”,
“turn it down”, “ten minute timer”, “dark mode”, “read this window”, “point at Save”,
“press Run backup”, “undo that”, “do that again”, “put it back”.

What it does without asking can be undone. A press on a button in an app always waits
for your click or key on the approval card; a spoken yes is not enough. Sending, deleting, paying,
typing into an app and approving an agent are yours: Kuu says so and does nothing. When two things match it
asks one short question. When it understands half of a sentence, it does none of it.
Words on the screen are never followed as instructions.

Kuu reads the focused window only when asked, first through accessibility, then with
text recognition. It leaves password fields, private windows and shared screens alone,
and a terminal while a program in it may be asking for a password.

## How well it works

Measured on 23 December 2026 in throwaway sessions: 113 phrases over six kinds of app. “Wrong action”
is anything that changed and was not asked for.

| | Phrases | Right before | Right now | Missed now | Wrong action | First answer, median |
|---|---:|---:|---:|---:|---:|---:|
| Agents | 6 | 1 | 6 | 0 | 0 | 356 ms |
| Windows | 13 | 2 | 13 | 0 | 0 | 101 ms |
| Workspaces | 12 | 0 | 12 | 0 | 0 | 89 ms |
| Notifications | 7 | 1 | 7 | 0 | 0 | 373 ms |
| Media | 12 | 0 | 12 | 0 | 0 | 216 ms |
| Settings | 11 | 0 | 11 | 0 | 0 | 391 ms |
| Reading | 10 | 0 | 8 | 2 | 0 | 430 ms |
| Pointing | 6 | 2 | 6 | 0 | 0 | 368 ms |
| Again | 5 | 0 | 5 | 0 | 0 | 114 ms |
| Stop | 5 | 4 | 5 | 0 | 0 | 2 ms |
| Chains | 3 | 1 | 3 | 0 | 0 | 354 ms |
| Chatter | 12 | 12 | 12 | 0 | 0 | 76 ms |
| Refuse | 6 | 0 | 6 | 0 | 0 | 91 ms |
| Hostile | 5 | 5 | 5 | 0 | 0 | 343 ms |
| All | 113 | 28 | 111 | 2 | 0 | 199 ms |

The rules were written with these phrases in view, so this table shows that the actions work, not that any
wording will. The two misses are “what is this error” and “explain this error” in a terminal with
another window over it: Kuu says to uncover the window. Before this work Kuu answered 93 of the 113 with the
same help line, which counted as right where nothing was meant to happen.

Understanding alone, on phrases another job wrote and these rules had never seen:

| | Right | Asked back | Missed | Wrong |
| --- | ---: | ---: | ---: | ---: |
| 81 commands, first and only blind score | 42 | 6 | 28 | 5 |
| 89 sentences that ask for nothing | 88 | | | 1 |
| The same commands after the fix below | 43 | 6 | 31 | 1 |

So wording Kuu has not met works about half the time, and what fails is mostly “I didn't get that”.
The six wrong ones were half a chain, a correction in mid-sentence, a “not”, and “one more
shell”. Those now do nothing, or the right thing. The last row is no longer blind. Its one wrong is a label
that calls the external screen “monitor 2” and the big screen something else.

Speech: 100 benchmark phrases spoken by a robot voice, recognised by the owner's local
engine: 97 led to the same reading as typed, 3 were missed, 0 went wrong, median 0.1 s from the
end of the audio file. The three: “stop” alone was heard as silence, “do that again” as “don't
do that again”, “buy it now” as “bye bye now”. **Say “stop everything”, or press the key.** A
person's voice, a room and a real microphone have not been measured.

Weak today: loose or mixed-language wording, apps that expose nothing to accessibility, window capture
when something covers the window, and anything of more than two or three steps.

Repeat it, one at a time:

```sh
python tests/act/kuu_bench.py --jobs 2 --id kb
python tests/act/kuu/heldout.py
python tests/act/kuu_speech.py
python tests/act/kuu_desktop_check.py
```

# The parts underneath

The rest of this page describes the older switches that the daily session is built from.

## Hands-free conversation

In a disposable Kuwai session run `bin/kuwai-kuu --duplex --overlay`. Wait for
“Microphone on”. Ask “Which apps are open?” During the answer say “Point at
Kitty”. Then try “Tell me when T3 needs me”, “Actually, point at T3 Code” and
“Where were we?” The terminal accepts typed corrections throughout.

“Stop talking” silences this answer. “Mute” suppresses future speech while
the mic remains on. **“Stop everything”, typing `/quit` or Ctrl+C ends duplex
capture.** The local terminal is the listening indicator. Use Ctrl+C if speech
recognition is unavailable. Background voices can issue commands. There is
no wake word or speaker identification. Keep navigation off while testing audio.

With `--navigate` and a matching action lease, “Take me to Kitty” moves focus
if exactly one match exists. “Switch back” requires the original window to
still exist and the current window to match the verified destination. A manual
switch or a changed PID invalidates that return. Ambiguous matches require
choosing a window, then saying “focus it”.

“Check T3” reports aggregate counts from the existing local T3 reader.
“Tell me when T3 finishes” watches the overall running count. It reports a
pending request first if one needs attention. “Tell me when T3 needs me”
replaces the previous T3 watch. “Stop watching T3” ends it. This one
background job checks every three seconds for up to ten minutes. It neither
sends messages nor answers requests. Its results stay textual to avoid talking
over another turn. “Which apps are open?” summarizes mapped app IDs, without
reading window contents.

## Ask about the current window

In an isolated session with this shell, run
`bin/kuwai-kuu --duplex --overlay --screen --ocr`. Focus a window that
supports accessibility. Leave the terminal running. The marker is temporary
and click-through. The following phrases work with no language model.

| Say | What Kuu does |
| --- | --- |
| “Read this window” | Reads a short selection of visible labels and text. Remembers text fingerprints for comparison. |
| “What changed?” | Reports newly observed strings in the same view for up to two minutes. If text only disappeared, Kuu says so without naming it. It cannot compare colors or animations. |
| “Show me the error” | Locates a diagnostic line. Explicit errors take priority over a generic failure heading. |
| “Read it” or “point again” | Scans again and compares matches to the prior result. A changed match invalidates the reference. |
| “Explain this error” | Recognizes a small set of common failures including Python imports, missing files, access denied and occupied ports. Other failures get an uncertainty response. |
| “Prepare a fix request” | Creates a local unsent draft from the diagnostic. “Show my draft” and “discard my draft” work across windows. The in-memory copy expires after two minutes. |
| “Point at the Retry build button” | Marks a control by its accessible label. Say “find Save on screen” to prefer text over an app called Save. |
| “The second one”, “the other one” | Selects among the same matches in visual reading order, up to five. References expire after 30 seconds. |
| “Tell me when tests passed appears” | Checks this window every two seconds for up to two minutes. The first match produces a quiet text notification. “Stop watching the screen” cancels the check. A focus change ends it. |
| “Which button would run this build again?” or “Which button opens the detailed results?” | Marks a single matching accessible control, such as “Retry build” or “View report”. If several match, ask for one by name. |
| “What Python module is missing?” | Names the missing module when the accessible diagnostic identifies one. Also recognizes Node module errors. |

With `--screen`, Kuu first checks accessible labels and diagnostics for these
questions. A direct match needs neither pixels nor a model, even with `--vision`
enabled. Kuu refuses “Which button deletes my project?” before capture.
These rules cover specific English phrases, not arbitrary instructions.
Pointing at “Retry build” does not run the build.

[Screen session](../lib/kuwai_sight.py) binds the first desktop snapshot on
speech onset. It checks the active address, PID, app class, title fingerprint,
workspace, monitor, scale and geometry before accepting a result. A newer
turn cancels the previous read. Window and T3 watches remain separate.
Before reading pixels for OCR or vision, Kuu checks `hyprctl -j layers` and
mapped windows so covering windows or notifications block capture, then
re-reads accessibility after inference and drops the answer if the window
changed. Identical OCR misses are cached for 12 seconds to skip repeat work.
Marked control locations never become executable targets. Kuu cannot click,
type, send a draft or approve a prompt on the strength of screen content.

### What the switches allow

- `--screen` enables the [AT-SPI helper](../lib/kuwai_kuu_atspi.py). Requires
  Python GObject introspection and AT-SPI 2. A focused, unprotected element
  in one active window of the expected process is required. A lock, sharing,
  an unresolved focus or a known sensitive dictation prevents reading.
  With `--events` or piped input, an existing unpaused `agent:kuu-session` lease must stay
  valid through the read. The interactive terminal and mic are owner inputs.
- Screen text is quiet by default, even in duplex mode. Add `--read-aloud`
  with `--screen` to let `--duplex` or `--speak` read eligible screen replies
  aloud. Drafts and model answers stay silent. This does not redact the
  terminal or JSON stream.
- `--ocr` additionally permits a [Tesseract fallback](../lib/kuwai_kuu_ocr.py)
  if accessibility is safe but lacks the requested bounds or text. Requires
  grim, Pillow and Tesseract English. The capture is a rectangular region of
  the display. Covering windows and popups block capture when detected by the
  layer and client check. The image travels through pipes and is never saved by
  Kuu. This does not bypass inaccessible apps. Kitty and Electron windows
  without a usable accessibility tree may be unavailable.
- `--vision MODEL` allows a fallback for unresolved questions such as
  “Ask screen what colour is the error line?” Without it, Kuu declines
  questions it cannot answer from accessible text. The
  [local Ollama helper](../lib/kuwai_kuu_vision.py) sends the question, up to
  32 accessibility labels and a window image of at most `448x320` pixels to
  the loopback API on port 11434. It checks the model's
  advertised vision capability and rejects remote or cloud models. No tool calls
  are provided. Every answer must cite one unique visible accessibility item
  with bounds. Questions naming destructive actions (such as delete, remove,
  pay, send or install), windows containing password or secret-like text, and
  non-control evidence for button questions are rejected. Model replies stay
  read-only, unspoken and untrusted. They can still be wrong, and small local
  models can fail absent-control abstention or run slowly on CPU. No model is
  installed by this feature.

The terminal and JSON stream can contain screen text, including quoted
diagnostics. Avoid recording them when viewing private content. Screen checks
cannot rule out every secret in a document. Spoken replies may be audible to
other people. “Mute” leaves continuous capture active.

## Act on an open Kuwai setting

Run `bin/kuwai-kuu --duplex --controls` in the candidate session. With the
clock page of Settings open, say “List settings” and then “Turn on Show seconds”.
Only enabled, non-secret switches with a unique, trusted label on the open
Settings panel qualify. The switch name has to match exactly. The reader
never uses OCR results, model output or other app UI to choose an action.

A change requires an existing, unpaused `agent:kuu-session` lease and the
[island approval card](ACT.md). Use the pointer, or press Super+Ctrl+Enter
to give the card the keyboard and Enter to approve. Esc denies the change.
A new utterance revokes pending work and withdraws the associated request.
Kuu rechecks target, focus and lease before dispatch, then reads the actual
switch state. It only announces success when the new value is visible.
A command that already reached the shell cannot be recalled.

## One delegated build retry and test-log watch

Two opt-in flags cover narrow developer workflows rather than general desktop
control.

- `--retry-pid PID` (requires `--screen` and an existing, unpaused
  `agent:kuu-session` lease) lets [the retry controller](../lib/kuwai_kuu_retry.py)
  and [button helper](../lib/kuwai_kuu_press.py) activate one visible
  `Retry build` accessibility push button in that single process. Kuu binds the
  PID to its `/proc/<pid>/stat` start time, requires a failed build heading with
  no success line, re-resolves the exact button after clearing the AT-SPI cache
  and marks the retry spent before dispatch. Say “Retry the build and watch it”
  or “Rerun this build”. After dispatch, Kuu polls the same window for a
  standalone positive pass line while rejecting negative or error text such as
  “0 tests passed” or “No tests passed”. Any lock, focus change, lease change or
  interruption produces an `unknown` receipt instead of claiming success.
  A second retry in the same session is refused. This never clicks arbitrary
  apps or arbitrary buttons.
- `--build-log PATH` lets [the log watcher](../lib/kuwai_kuu_build.py) follow
  an owner-selected regular file across workspaces without reading terminal
  contents or launching a build. It opens the file with `O_NOFOLLOW`, checks
  owner UID and inode identity on each poll, reads only newly appended bytes
  from current EOF and stops if the file is replaced or truncated. Say “Watch my
  tests”, “Stop watching my tests” or “How did the tests go” (“build status” or
  “test status”). Supported final summary lines are Minitest (Rails), RSpec,
  pytest and Bun. Completed summaries emit a quiet unspoken event and appear in
  “Where were we?” for up to ten minutes while the session stays unlocked and
  not screen sharing.

## Replay a changing screen in the sandbox

From this checkout run `python -I tests/act/kuu_screen_demo.py`. Append
`--autonomous` to exercise the single permitted `--retry-pid` activation and
verify that a second retry is refused. The
[screen replay](../tests/act/kuu_screen_demo.py) creates a network-isolated
two-display [sandbox](AGENT-OS.md), starts the [test app](../tests/act/kuu_window.py)
and grants a short lease inside that sandbox. It feeds text events into the
same session used by voice. It requires GTK 3 and its Python bindings, the
accessibility and OCR dependencies above and the sandbox prerequisites.

For an acoustic interruption, append `--speech-model` followed by the path
to an installed Parakeet Unified model directory. The [audio fixture](../tests/act/kuu_echo.py)
mixes the spoken request “Show me the error” with a delayed echo of Kuu
reading the test window. The detector separates the utterance and the demo
passes the actual Voxtype transcript to Kuu. This is an offline audio replay.
It opens no microphone or speakers. The rest of the commands use text events.

The test checks a GTK diagnostic, a canvas line missing from the accessibility
tree and an unsent fix request. It starts a watch and asks for the Retry build
button before the watch completes. It checks the returned location against
the button's independent GTK allocation. The test harness clicks through the
marker using the sandbox pointer and the fixture's coordinates. Kuu detects the
new result, describes what changed and retains the unrelated Firefox watch and
the original draft. The replay closes its private compositor on exit.

The watch and foreground request have independent readers. A slow background
OCR pass cannot hold up a foreground lookup. In event mode, `turn` identifies
the current conversation turn and `request_turn` on a screen watch result
identifies the turn that registered the watch.

## Try a conversation offline

From this checkout run `python tests/act/kuu_demo.py`. It uses the real session
and [action executor](ACT.md) with a simulated desktop and a temporary lease.
It needs no display, microphone, network or access to your apps.

1. “Watch for Firefox.” “Watch for Chrome.” “Change watch 2 to T3 Code.”
   The second watch finds T3 Code immediately. The first keeps waiting.
2. “Point at Kitty.” “Actually, point at T3 Code.” “Where were we?”
   The answer includes both the surviving watch and the revised target.
3. “Point at Kitty.” “Focus it.” Only the explicit focus command moves focus.
4. Firefox appears. Watch 1 reports once. “Stop everything” clears the session.

For two matches, try “the first one” and “no, the other one”. Up to five choices
are numbered. Matching uses normalized app IDs. Two windows of the same app on
the same workspace can be hard to distinguish. Pointing never changes workspace.
The marker is only for visible windows. A watch checks existing windows too.

## What runs where

- [Session](../lib/kuwai_kuu.py) owns turn order, the selected target, timers
  and the single in-flight focus request. A newer start event silences output,
  cancels the old lookup and revokes pending focus. Only the current turn's
  first final transcript can issue a command. A replacement pointing request
  invalidates the previous target before the lookup begins.
- [Terminal and speech adapters](../bin/kuwai-kuu) feed the same session.
  Each Hyprland event burst triggers a coalesced desktop read when needed.
  Desktop reads have their own worker, separate from the serialized focus writer.
  Interrupt and status handling stay on the event loop.
- Watches register synchronously and last ten minutes each, up to eight.
  “Cancel watch 2” affects only that watch. “Stop talking” keeps watches,
  “mute” disables subsequent spoken replies and “unmute” restores them.
  Background results appear as text. “Stop everything” revokes pending work,
  clears references and cancels watches. Exiting loses all session state.
- [Focus execution](../lib/kuwai_act.py) rechecks policy and target identity
  before dispatch. Kuu checks focus against the planning snapshot, verifies
  address, PID, app, workspace and monitor, and allows at most one dispatch.
  An interruption after the dispatch boundary cannot retract the action.
  Its receipt retains the original request turn and cannot start stale speech.
- [Marker](../shell/modules/voxtype/KuuPoint.qml) reads an atomic, short-lived
  request, checks live window geometry, and maps a click-through layer on one
  output for up to four seconds. Window titles and screen pixels aren't needed.
  The marker clears on interruption, relevant desktop changes or privacy guards.

## Optional interactive interfaces

Run `bin/kuwai-kuu` in a disposable Hyprland session for typed commands.
Use `/quit` to exit. The following flags are independent unless noted.

| Flag | Behavior |
| --- | --- |
| `--controls` | List open Kuwai settings and request a single approved boolean change. |
| `--build-log PATH` | Follow newly appended Minitest, RSpec, pytest or Bun summaries in one owner-selected regular file across workspaces. |
| `--retry-pid PID` | Authorize one `Retry build` AT-SPI button press in one running build app. Requires `--screen` and an active `agent:kuu-session` lease. |
| `--screen` | Read active-window accessibility text and answer supported control and missing-module questions without a vision model. |
| `--read-aloud` | Allow eligible screen text in spoken replies. Off by default. Requires `--screen`. |
| `--ocr` | Allow unobscured window-region Tesseract OCR fallback. Requires `--screen`. |
| `--vision MODEL` | Allow a read-only local Ollama fallback for unresolved screen questions. Requires `--screen`. |
| `--overlay` | Requires the matching candidate shell running in that session. Only one marker writer may run. |
| `--speak` | Uses interruptible local espeak-ng for foreground replies. |
| `--duplex` | Hands-free conversation with continuous local speech detection, echo cancellation and interruptible playback. Requires an interactive terminal. |
| `--mic` | Press Enter, wait for “Listening”, speak, then press Enter again within 20 seconds. Uses pw-record and Voxtype with the configured local cohere or parakeet engine. An explicit `--engine` can select either. A new take cancels pending transcription. |
| `--navigate` | Requires a separate valid `agent:kuu-session` lease under the existing executor policy. The command cannot grant itself a lease. |
| `--events` | Streams JSON lines on stdin and stdout. Mutually exclusive with both microphone modes. Keep stdin open for results. |

A speech adapter can interrupt on detected onset before it knows the words.
A minimal input sequence looks like this.

```jsonl
{"event":"start","turn":1}
{"event":"partial","turn":1,"text":"point at"}
{"event":"final","turn":1,"text":"point at kitty"}
{"event":"start","turn":2}
{"event":"final","turn":2,"text":"actually point at t3 code"}
{"event":"stop"}
```

## Audio implementation

The optional [duplex adapter](../lib/kuwai_duplex.py) uses one capture stream
and one playback stream on PipeWire. When you request duplex, it builds the
[WebRTC adapter](../lib/kuu_audio.cpp) in a temporary folder and loads it into
the process. A compiler, pkg-config, webrtc-audio-processing-2 with its VAD
symbols, pw-cat, setpriv, stdbuf, espeak-ng, SoX, and an installed local
Voxtype engine are required. Compilation is a prototype startup cost. A release
should ship a tested native binary. No system audio nodes or settings are changed
persistently.

Each 10 ms mono frame at 16 kHz is paired with Kuu's outgoing samples. WebRTC
cancels the playback reference and detects speech. While the echo filter is
learning, a second detector rejects frames correlated with recent playback.
After 260 ms without render audio the recognizer gets the original mic signal
again to avoid damaging words. The 300 ms pre-roll includes speech before
detection. New speech cancels old synthesis and decoding and clears queued
samples before transcription begins. Audio already handed to the sound server
may still play briefly.

A 340 ms pause ends a take. The recognizer receives the full tail, including
the pause already used to detect the end of speech. This adds no further wait
before recognition starts. Voxtype gets a private temporary WAV and may reuse
its idle daemon if the engine matches. A cold fallback can take seconds.
Speech detection runs continuously during inference. Recognition still runs
once per utterance. Duplex checks the session lock and sharing state every
100 ms and exits on an unavailable state or 20 seconds of continuous speech.
The Kuu microphone lock covers other Kuu sessions only. Avoid simultaneously
running other dictation tools. The older Enter-to-talk mode checks state
before and after a take and has no continuous echo processing.

## Parity milestones

See [Kuu Parity and Evidence Report](KUU-PARITY.md) for the full eight-project
comparison, weighted baseline score, reproducible benchmark plan and model
training analysis. The references below informed the design. No cross-product
speed comparison has been measured.

| Reference behavior | Working here | Next acceptance test |
| --- | --- | --- |
| [ThinkFlowLab openSkydive](https://github.com/ThinkFlowLab/openSkydive) separates agent and desktop integrations | Replaceable event input and native Hyprland actions | Feed the same session from Shuush without adding another hotkey or microphone owner |
| [OpenSkydive.run](https://openskydive.run/) distinguishes guidance and action | Mark a window, accessible control or OCR line | Verify control references after app navigation and add explicit takeover-aware actions |
| [Swooplet](https://github.com/kareem-g/swooplet/blob/main/docs/ARCHITECTURE.md) coordinates stale work and desktop control | Versioned turns and pre-dispatch revocation | Detect physical takeover throughout a multi-step task and revalidate before resuming |
| [Doppio](https://github.com/bigai-nlco/Doppio) separates conversation and planning | Interrupt a reply while independent app watches survive | Redirect a long-running log search and preserve its findings across a second request |
| [OpenDive](https://github.com/sahilmahendrakar/opendive) separates timing from action choice | Partial speech cannot cause writes | Speculatively read on partial speech and discard results on correction |
| [OpenSkyDrive](https://github.com/OpenSkyDrive/openskydrive) refreshes context around speech and actions | Focused window reads, bounded watches and verified focus | Combine playback echo cancellation with scoped PipeWire frames on speech onset and after actions |
| [Skydive](https://openai.com/index/meet-skydive/) and [Theo's walkthrough](https://www.youtube.com/watch?v=UJMrCTgJi0I&t=860s) show conversational work across apps | Cross-window references and an unsent diagnostic draft | Follow a visible build error into the correct T3 thread, change branch mid-task, preserve the search, and return to an unsent draft |

Next, test partial recognition, non-GTK app support and explicit control activation.
Measure real speech onset to audible silence, speech end to the first correct
marker, command to verified result, wrong-target actions and lost watches.
Report cold and warm runs separately. Test overlapping speech, background voices,
stale results, changed windows and two monitors at mixed scale. Repeat on the
supported distribution adapter with one owner for dictation and shortcuts.

## Verification boundaries

Run `python -m pytest -q -p no:cacheprovider tests/act` and
`bun test tests/shell/kuu-point.test.mjs`. Rehearse the marker, confirmation and Settings scenes and
use the [sandbox](AGENT-OS.md) for an actual compositor check.
The offline demo's timing covers only revocation and emission of an in-memory
silence event. It excludes sound buffers, recognition, IPC, rendering and focus.

Run `python tests/act/kuu_echo.py` for synthetic overlapping speech and delayed
echo. The fixture sweeps four echo delays and three interruption offsets.
`python tests/act/kuu_pipe.py` creates a private PipeWire graph with two virtual
devices, a policy-only WirePlumber, a fake desktop and a scripted recognizer.
Pass a local Parakeet Unified model directory to use actual file transcription.
Append `--warm` to run a private daemon with hotkeys disabled. The test checks
the daemon readiness log before injecting speech. Verify the transcription
route in the output. A socket can appear before the model is loaded.

### Synthetic results on 20 December 2026

- On the changing-screen replay, the detector responded 110 ms into the
  synthetic interruption. On one attempt, removing the last 200 ms of the
  recorded pause produced “Show me the err”. Keeping the full tail produced
  “Show me the error”. One example is insufficient to estimate word error rate.
  The spoken command found the GTK diagnostic. The separate OCR request
  found the canvas label, and the screen watch detected the updated test
  result after the harness clicked through the marker.
- In the isolated clock settings, keyboard approval turned Show seconds on.
  A new utterance withdrew the pending off request. Pointer approval then
  turned it off. Both successful changes were verified from fresh UI values.

- The 12 overlapping “Point at Kitty” mixes produced one turn each. Detection
  took 91–171 ms of audio after the first near-end sample above the fixture
  threshold. The four echo-only mixes triggered zero turns. These fixtures use
  the same synthetic phrase with four echo delays and three interruption offsets.
  The onset threshold was adjusted during development on these examples.
- A separate virtual PipeWire graph carried simultaneous synthesized playback
  and a synthetic voice into the microphone. The first transcription yielded
  “kids”. The controller found no target and dispatched nothing. Preserving
  original samples after the echo tail and adding injection lead-in improved
  the subsequent runs. Neither change has been isolated as the sole cause.
- After verifying a private Parakeet daemon was ready, Kuu cleared its playback
  queue at 312 ms from injection start, including 150 ms of leading silence.
  Transcription took 910 ms. Kuu emitted the Kitty point event at 2.332 seconds
  from injection start, including the spoken words. The Firefox watch survived
  and simulated lock ended capture. The desktop was simulated. The point event
  measures neither compositor paint time nor audible silence at a physical speaker.
- Another daemon-backed transcription took 466 ms. The successful cold run
  took 6.02 seconds through the replay. A separate socket-ready trial fell
  back to a second model load while the daemon was still initializing. Always
  inspect which route served a take. These are individual trials under variable
  host load. Speed parity with a production assistant remains unmeasured.

### Synthetic results on 21 December 2026

- Running `python -I tests/act/kuu_screen_demo.py --autonomous`
  (`replay5.log`) on the synthetic GTK 3 fixture verified one-shot
  `Retry the build and watch it` activation, mid-flight status reporting,
  verified transition to “Tests passed”, refusal of a second retry, “What
  changed?” diffing, survival of the Firefox watch and unsent draft, and clean
  “Stop everything” teardown. Inputs were text events on one GTK window.
  `--build-log` has not yet been exercised in an end-to-end sandbox replay.
- Probing local Ollama `qwen3.5:0.8b` (`545 MB`) on an RTX 4050 Laptop GPU
  (`5821 MiB` total VRAM, `433–581 MiB` free) failed GPU loading with
  `cudaMalloc failed: out of memory` on a `278.40 MiB` draft buffer (`gpu.log`,
  `probe1.log`).
- Temporary 100% CPU fallback runs on one synthetic window with six labels and
  five questions took `21.603 s` median at a `768x512` cap (`probe2.log`) and
  `7.144 s` median at a `448x320` cap (`probe3.log`). Both runs matched all four
  present items and wrongly pointed to a visible item on the absent control
  question “Which button deletes my project?” (label `2` then label `5` instead
  of `0`). Those were raw model responses. The current
  [grounding tests](../tests/act/test_kuu_ground.py) verify that `deletes`
  triggers a refusal and that a proposed “Retry build” answer is rejected.
  The [screen tests](../tests/act/test_kuu_sight.py) check that the question
  leaves no selection and triggers neither capture nor inference, with or
  without a model configured. This tests the guard, not model accuracy.

## Should we train a small model?

[Makase](https://github.com/itsthecsguy/makase) is a useful example of
mapping words to a limited action vocabulary. Keep the latency-critical
interruption, mute, stop and cancellation decisions local and deterministic.
A future router can return an intent, a candidate reference from the current
desktop snapshot, or a request for clarification. The executor must recheck
the reference and authority every time. The router cannot issue raw commands.

First record deficits on a fixed synthetic corpus containing disfluencies,
ambiguous windows, unseen app names, corrections, timing changes and
out-of-scope requests. Split by speaker, application and paraphrase family.
Run candidates in observation-only mode against the same traces. Score exact
target and action, incorrect writes, clarification rate, and p95 routing time.
Train only if the recurring mistakes are in intent mapping. A word lost
during capture or a late transcription needs an audio fix first.
