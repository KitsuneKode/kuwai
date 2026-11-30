# Audio: Sound panel, DACs, and device cards

Open the Sound view inside Controls (**`Super+Ctrl+Space` → Sound**) or right-click the media card in the island. It lists per-app PipeWire streams, output devices, input devices, and live microphone levels.

## Choosing the output: nothing jumps

kuwai decides where sound plays so you don't have to, and never moves it to something new without asking.

- **Something connects** (Bluetooth earbuds, a USB DAC): the notch asks **"Play through Sony WF-C510?"** with **Not now** and **Play**. Sound stays where it is until you say Play. If the system moves the sound to the new device by itself (it remembers the last few outputs you used), kuwai puts it back at once and asks.
- **The output playing goes away** (the earbuds switch off, the DAC is unplugged): the next output in your list that is here plays, and the notch says so once ("Playing on JA11"). Tap the card for the other outputs that are here.
- **HDMI** plugged in for a display never takes the sound unless you set it to.
- **New devices start quiet**: the first time an output appears its volume is brought down to 30 % (Settings → Sound → First volume), so IEMs never start at full volume. After that each output comes back at the volume you left it at.

### Settings → Sound

**Outputs, best first** lists every output kuwai has seen, here or not, remembered by its stable PipeWire node name. Open one to set:

- **When it connects**: Ask (the default), Always (switch to it as soon as it is here), or Never.
- **EQ**: None or one of your EasyEffects output presets. kuwai writes EasyEffects' own per-device autoload file, so EasyEffects loads it whenever that output plays; None loads an empty chain called "No effects".
- **Volume limit**: None, 50, 70 or 85 %. Above it, the volume is brought back down.
- **Place in the list**: what plays first when the output in use goes.
- **Forget it**, for an output that isn't here.

The same list orders **Output** in the Sound panel, and picking an output there goes through the same path (its EQ first, then the switch).

### How switching works

- Switching sets the PipeWire default output (WirePlumber's configured default). Streams that follow the default move with it; kuwai never pins an app to a device. The per-app picker in the Sound panel is the one exception, because you chose it.
- EasyEffects follows the default (**Use the system default output device**, on by default) and keeps processing every stream. Leave your hardware device as the default; if EasyEffects' own sink ever becomes the default, kuwai moves the default back to the device behind it.
- Volume keys act on the real device. EasyEffects' sink stays at 100 %: if its volume is changed, kuwai folds the difference into the device's volume so the loudness stays the same and the two never stack.
- The Sound panel and the Settings page show the real route: the device, whether an EQ is on and which, and the codec for Bluetooth (AAC, SBC, LDAC).
- Sample rates still follow the stream (PipeWire's `default.clock.allowed-rates`); kuwai doesn't touch them.

### EasyEffects 8 autoload files

EasyEffects 8 finds a device's preset by file name: `~/.local/share/easyeffects/autoload/output/<node name>:<route>.json`, where the route is the device's output route as PipeWire describes it ("Analog Output", "Headphones", "HDMI / DisplayPort", with `/` written `_`). A file named `<node name>.json`, or one whose `device-profile` is a card profile such as `analog-stereo`, is never read, and EasyEffects keeps whatever preset it had. kuwai rewrites such files for the outputs that are here (`bin/kuwai-sound migrate`) and writes one file per route for each output you set an EQ on (`bin/kuwai-sound eq NODE PRESET`).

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
