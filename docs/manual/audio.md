# Audio: Sound panel, DACs, and device cards

Open the Sound view inside Controls (**`Super+Ctrl+Space` → Sound**) or right-click the media card in the island. It lists per-app PipeWire streams, output devices, input devices, and live microphone levels.

The first section shows the current output, mute state and available
devices. Select one by clicking or use Tab to reach the choices, Left
and Right to move, and Enter or Space to switch. Home and End go to the
ends of the list. Search accepts both the displayed name and device
details. The master fader and application routing controls remain below.

With a mixer strip focused, Left and Right move among strips and Up and
Down adjust the selected fader. Enter or Space on a fader toggles mute.
Menu or Shift+F10 opens the app’s output picker. Escape closes it.

## When a saved DAC disappears

Open **Settings → Sound** and expand the saved USB output. **Check** reads
the USB and audio state once. **Check again** repeats that check after a
reconnect. You can also run:

```sh
kuwai sound doctor
kuwai sound doctor --json
```

Kuwai matches saved USB outputs against current audio sinks and USB
product names. It uses the current boot's available kernel messages for
last-known ports. A port problem is a clue about the connection. A port
can have different devices attached at different times, and similar DACs
can share names. A missing journal or a custom device name can limit
identification. The check does not reset USB, restart audio services,
start playback or change your route. Transient detection failures get
up to three short retries after 250 ms, 750 ms and 1.5 s. A healthy output,
an explicitly disabled profile or an ordinary unplug requires no retry.
Checks stop after a bounded probe. The diagnostic also reports repeated
parent hub disconnects and checks whether the running kernel has its module
directory. The disconnect count includes deliberate unplugs.

If two DACs vanish together, check the hub and its upstream connection.
Avoid resetting a hub that also carries a keyboard or receiver. The shell
never power cycles an input device. It waits for USB to enumerate the
devices again, then resolves the audio route.

* **Missing from USB** — connect the DAC directly to the computer. If
  that works, test the hub and its upstream cable separately.
* **USB detected without an audio card** — check the driver. If kernel
  packages changed since boot, check whether the running kernel still
  has its modules.
* **Audio card without an output** — check the playback profile and
  the audio service. An inactive card can have its profile set to Off.
* **Available** — choose the device in Sound. If a single app still
  uses another output, check that app’s output selector.

## Choosing the output: nothing jumps

kuwai decides where sound plays so you don't have to, and never moves it to something new without asking.

- **Something connects** (Bluetooth earbuds, a USB DAC): the notch asks **"Play through Sony WF-C510?"** with **Not now** and **Play**. Sound stays where it is until you say Play: the music never moves or stops while it asks. For Bluetooth the question is the one card for the connection; it carries the battery.
- **The output playing goes away** (the earbuds switch off, the DAC is unplugged): the next output in your list that is here plays, and the notch says so once ("Playing on JA11"), in place of the Disconnected card. Tap the card for the other outputs that are here.
- **Brief USB resets** restore the same previously playing output if it returns within eight seconds and the fallback is still selected. A manual choice in Sound cancels restoration. A longer disconnect follows the device’s connection policy. The fallback order alone does not switch to a returning DAC.
- **Two Bluetooth devices at once**: the order in Settings → Sound decides. When the higher one connects while the lower one plays, it takes the sound and the notch says so. When the lower one connects, the sound stays, and the notch asks as usual, even if that device is set to Always. Pick the lower one yourself while both are here and it keeps the sound until it disconnects, also if you picked it in another mixer. During a call the higher one asks first.
- **HDMI** plugged in for a display never takes the sound unless you set it to.
- **New devices start quiet**: the first time an output appears its volume is brought down to 30 % (Settings → Sound → First volume), so IEMs never start at full volume. After that each output keeps the volume WirePlumber restores for it; kuwai doesn't set it again.

### Settings → Sound

**Outputs in fallback order** lists every output kuwai has seen, here or not, remembered by its stable PipeWire node name. Open one to set:

- **When it connects**: Ask (the default), Always (switch to it as soon as it is here), or Never.
- **EQ**: None or one of your EasyEffects output presets, for an output that is here. kuwai writes EasyEffects' own per-device autoload file, so EasyEffects loads it whenever that output plays; None loads an empty chain called "No effects". For the output playing it changes at once. An output seen for the first time with no file of its own gets None once, so another device's EQ never carries over to it.
- **Volume limit**: None, 50, 70 or 85 %. Above it, the volume is brought back down.
- **Place in the list**: what plays first when the output in use goes.
- **Forget it**, for an output that isn't here.

**When two Bluetooth devices are connected** shows your Bluetooth devices in order once kuwai has seen two of them, with arrows to move them. It starts in the order kuwai first saw them. It is the same list as the one above: moving a device here trades its place with the next Bluetooth device and leaves the others where they are. A new order counts from the next time a device connects; it never moves the sound by itself. A device set to Never is skipped.

**Playing now** says the output, what's plugged into it, and the EQ that is really on ("Cadenza EQ", or "EQ off" when EasyEffects isn't running or is bypassed). The playing row in the list says the same. When EasyEffects isn't running, **Start EQ** starts its user unit.

### EasyEffects runs as a user unit

Run EasyEffects as `easyeffects.service` in the user manager (`ExecStart=/usr/bin/easyeffects --service-mode --hide-window`, `Restart=on-failure`, `WantedBy=graphical-session.target`), so a crash restarts it in seconds instead of leaving the EQ and the calls mic chain gone. kuwai never runs EasyEffects itself: **Start EQ** is `systemctl --user start easyeffects.service` and shows only when that unit exists. Start it one way only: not also from a Hyprland exec line or an XDG autostart entry.

The same list orders **Output** in the Sound panel, and picking an output there goes through the same path.

### How switching works

- Switching sets the PipeWire default output (WirePlumber's configured default), once. Streams that follow the default move with it; kuwai never pins an app to a device. The per-app picker in the Sound panel is the one exception, because you chose it.
- WirePlumber's configured default is kept on the output playing. When it still names something that has gone (the earbuds you last chose), kuwai points it at the output playing, which moves no sound; so the earbuds coming back ask instead of taking the sound and being put back.
- Connecting or disconnecting never touches EasyEffects: no preset is loaded, no file is written for an output already set up, no volume of its sink changes. EasyEffects' own autoload follows the device. kuwai writes its files only when you choose an EQ.
- EasyEffects follows the default (**Use the system default output device**, on by default) and keeps processing every stream. Leave your hardware device as the default; if EasyEffects' own sink ever becomes the default, kuwai moves the default back to the device behind it.
- Volume keys act on the real device.
- The Sound panel and the Settings page show the real route: the device, whether an EQ is on and which, and the codec for Bluetooth (AAC, SBC, LDAC).
- Sample rates still follow the stream (PipeWire's `default.clock.allowed-rates`); kuwai doesn't touch them.

### EasyEffects 8 autoload files

EasyEffects 8 finds a device's preset by file name: `~/.local/share/easyeffects/autoload/output/<node name>:<route>.json`, where the route is the device's output route as PipeWire describes it ("Analog Output", "Headphones", "HDMI / DisplayPort", with `/` written `_`). A file named `<node name>.json`, or one whose `device-profile` is a card profile such as `analog-stereo`, is never read, and EasyEffects keeps whatever preset it had. Set the EQ for an output in the Sound panel and kuwai writes a file with the right name, one per route. `kuwai sound doctor` lists the outputs it knows and what is wrong with them.

EasyEffects 8.3.3 re-reads every file it lists in that folder each time the folder changes, and a file deleted between its listing and its read aborts it. So kuwai never deletes or half-writes a file there: each is written whole in `~/.local/share/easyeffects/.kuwai-staging/` and renamed into place, only when its content changes; old files stay.

kuwai's own record of your outputs is `~/.config/kuwai/outputs.json`.

## Custom device names and art (`devices.json`)

When an audio device connects or disconnects, kuwai shows a device card out of the notch with its name, status, and battery level (when reported). To map a USB DAC or headphones to a friendly name, icon kind, and image, create `~/.config/kuwai/devices.json` (read live, no restart required):

```json
[
  {
    "match": "USB Audio DAC",
    "label": "Studio Headphones",
    "via": "USB DAC",
    "image": "headphones.png",
    "kind": "headphones"
  }
]
```

- `match`: substring matching the PipeWire node name shown by `wpctl status`.
- `label`: display name shown on the card.
- `via`: optional DAC or adapter name.
- `kind`: `iem`, `headphones`, `earbuds`, or `speaker`.
- `image`: optional square transparent PNG in `~/.config/kuwai/devices/`.

Device cards stay quiet while the screen is locked or off and for 8 seconds after waking.
