# Kuu, the plan (23 December 2026)

Goal: say it in ordinary words, have the right thing happen, and know at once when it didn't.
Judged by four things: right action, time to the first answer, how it says it didn't understand, trust.

## Where it stands, measured

113 phrases an owner might say, over kitty, Chrome, a GTK app, a Qt app, an Electron app and the shell, in a
sandbox (`tests/act/kuu_bench.py --old`). The phrases were written before any of the new grammar.

- **Right: 28 of 113, and 21 of those are small talk, hostile text or "stop"**. Wrong actions: 0. Missed: 85.
- 93 answers were the same help line. It knows about 60 exact sentences; "make this full screen" isn't one.
- It could not read a terminal at all (kitty has no accessibility tree), and "what is this error" isn't a sentence it knows, so reading was 0 of 10.
- It has no key, no visible state in the desktop, and nobody but a terminal can start it.

## Ten things an owner says in a day

| | Said | Best elsewhere | Kuu before |
|---|---|---|---|
| 1 | "Which agents need me?" "Take me there" | None: Skydive runs tasks, it doesn't watch yours | T3 counts only, one exact phrase |
| 2 | "Go to Chrome", "make this full screen" | Voice Control and Talon: instant, exact words; [names must match](https://support.apple.com/guide/mac-help/use-voice-control-commands-mh40719/mac) | Focus by window class only |
| 3 | "Put this on the other screen", "workspace three" | Talon, after [weeks of learning](https://polyterative.github.io/blog/voice-coding-with-talon/) | Nothing |
| 4 | "What did I miss?", "stop bothering me" | Skydive reads the screen for it | Nothing |
| 5 | "Skip this", "it's too loud" | Voice Control: exact words | Nothing |
| 6 | "Dark mode", "ten minute timer", "keep it awake" | Skydive, by clicking through Settings | A switch on a page already open |
| 7 | "What is this error?" | [Skydive: sees everything, live](https://openai.com/index/meet-skydive/), in the cloud | GTK and Qt windows, exact words |
| 8 | "Press Run backup" | [Voice Control "Show numbers"](https://support.apple.com/guide/mac-help/use-voice-control-commands-mh40719/mac); Skydive clicks alone, and [hit "update" for "status"](https://community.openai.com/t/skydive-feels-magical-but-it-still-has-problems/1442215) | One hard-coded button |
| 9 | "Do that again", "undo that" | Talon repeats; none undo the desktop | Nothing |
| 10 | "Stop" | Skydive: Esc or moving the mouse; [resumes on its own](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows) | The word, if a terminal is running |

Kuu can win on 1, 4, 9 and 10, and on trust: local, typed actions, checked results, undo. It will not match
Skydive on unknown apps, and shouldn't pretend to.

## Order of work

1. **Start and stop.** One key and `kuwai kuu`; the shell owns the process, so nothing outlives it. Off until
   asked, off again by the key, "stop everything", locking, sharing, or 30 minutes. The voice pill says it listens.
2. **Understanding.** Scored rules over kuwai's own actions. Every word must be explained: a leftover word, a
   near-miss spelling or two close readings become one short question, never a guess. Talk about commands isn't one.
   A model already installed may propose, within a time limit; its answer is always a question.
3. **Doing.** Only through `kuwai act`: planned, checked, undone by its own plan. New reversible actions there:
   do not disturb, appearance, keep awake, timers. Pressing a button in an app always asks, on screen, by hand.
4. **Seeing.** Accessibility first, then that window's own pixels. Terminals are read only when no program in them
   is waiting for a password. Nothing while locked, sharing or on a password field.
5. **Answers.** A few words in the pill; voice only if switched on, and silenced by speaking.

Each step is done when the benchmark says so: wrong actions stay 0, and the table in `docs/KUU.md` shows the rest.
Left out on purpose: closing windows, typing, sending, paying, and answering an agent's request.
