# Try kuwai in 15 minutes

Start the timer after installation, with a saved way back to your usual desktop. Use a spare account or a disposable machine for install and uninstall trials. Save your work before unplugging displays or closing the lid. Skip any step you cannot safely do. A skipped step still needs a tester.

Use the [install guide](manual/install.md) and check the [support table](HARDWARE-SUPPORT.md) for the build under test. For the overlay, read [the platform notes](OMARCHY.md) first. Record the build you actually ran. A new setup wrapper can install an older signed desktop.

## Minutes 0–3 · First login

- [ ] Choose kuwai at login. Check for one top bar and a usable pointer and keyboard. If a login entry is missing, finish the step printed by setup before logging out.
- [ ] On a fresh account, check that Welcome fits and both optional switches start off. Choose **Done** without enabling anything. Open the launcher with **Super+A**, search for **Welcome** and reopen it.
- [ ] Press Tab and the arrows to move the focus ring. Enter should activate only the highlighted button. Escape should close one level. Leave history and feeds off unless you want them.

## Minutes 3–7 · Controls and Settings

- [ ] Open Controls with **Super+Ctrl+Space**. Check Wi-Fi, Bluetooth, microphone and brightness against the hardware present. An off radio with an adapter can still have a switch. An unsupported external monitor may offer a rescan.
- [ ] Open Settings with **Super+Ctrl+I**. Check Mouse & Trackpad and Power & Idle. A desktop without a battery or lid should have no battery timers or lid action. Only a hybrid with a supported GPU pair should offer a renderer choice.
- [ ] Record whether the laptop panel and any external display have separate brightness controls. If convenient, move each one slightly and put it back. Note which display actually changed.

## Minutes 7–12 · Displays and power

- [ ] Check Welcome, Controls and Settings on the smallest or most unusual display. Look for cut-off buttons, blurred text, missing rows and scrolling that cannot reach the end. Try your usual text size, then a larger one. Restore your preference.
- [ ] With the lid open, connect and disconnect one monitor. Wait several seconds each time. Check that panels stay reachable and the right brightness control returns.
- [ ] On a laptop with an external screen, check the configured lid action before trying it. With **Keep awake** selected, close and reopen the lid. Expect the external display to remain usable and the built-in display to return. Stop if the machine behaves unexpectedly.
- [ ] If safe, unplug and restore AC. Check the battery and power mode. A renderer change takes effect on the next login.

## Minutes 12–15 · Review what to share

Run this as your user on the build being tested.

```sh
kuwai doctor --hardware --report
```

This prints a local preview. It sends nothing and saves no report. It shows vendor categories, the current renderer if known, thread count, CPU frequency driver, display sizes and scales, device counts and presence flags. It excludes account, machine, device and network names, serials, addresses and paths. An unusual combination can still be recognizable. Read it and remove anything you prefer to omit. If the command is missing, use the candidate checkout's `bin/kuwai doctor --hardware --report` or skip the preview.

Share only what you choose. Leave out raw logs, terminal prompts, personal screenshots and the output of broader diagnostics. Use [private reporting](../SECURITY.md) for any failure involving lock, authentication or personal data.

```text
Build and desktop before installation
Steps passed, skipped or failed
First action that went wrong
What I expected and what I saw
Did reopening the panel or reconnecting the display help?
Optional reviewed hardware preview
```

For a separate uninstall trial, follow [uninstalling](manual/install.md#uninstalling) from the build being evaluated. Check your original desktop files, browser flags and mpv settings. Record any conflicts. Keep backups until you have logged back into the original desktop successfully.
