# Cross-app font sync

**Settings → Appearance → Apps use kuwai’s fonts** runs `bin/kuwai-fonts apply`.
The helper saves originals in `$XDG_STATE_HOME/kuwai/look/fonts-receipt.json`
before writing. It defers to HyDE when HyDE owns GTK settings.

## Family selection

Fontconfig's `50-kuwai-fonts.conf` aliases `sans-serif`, `system-ui` and
`ui-sans-serif` to the interface family, and `monospace` and `ui-monospace`
to the code family. Serif and named families keep their own rules.
The primary UI family uses matching binding strength for `system-ui`.
Weak fallbacks leave room for locale-specific fonts. The resolver passes
hyphenated family names in the Fontconfig family field so a hyphen cannot
be parsed as the start of a size.

GTK 3 and 4, GNOME, active Qt configuration tools and Kitty have separate
font settings. Kitty needs to include the generated font file. The existing
sync also backs up and removes stale Xft DPI overrides from a regular
`~/.Xresources` file. It leaves symlinked X resources alone.

## Smoothing and restoration

The default `appsFontRendering` value is `preserve`. **App font smoothing**
chooses `grayscale-slight`. This requests antialiasing with slight hinting,
no RGB subpixel order and no LCD filter in Fontconfig. It also sets the
corresponding GTK Xft keys and supported GNOME preferences. Kitty keeps its
own rasterization. Applications with an independent renderer may differ.

With sync enabled, preview a one-time override using
`bin/kuwai-fonts apply --grayscale-slight --dry-run`. Turning smoothing off
restores the saved rendering keys. Disable sync for a persistent rollback.
`bin/kuwai-fonts restore` uses the receipt directly.

## Diagnostics

`bin/kuwai-fonts status` reports the effective generic matches, named font
probes and rendering flags. The conflict list identifies competing Fontconfig
files, Kitty include order, Qt platform themes and Xft overrides. A rule
detected in a file can be conditional. Compare it with the runtime matches
before changing anything. The helper leaves third-party Fontconfig rules
in place. Reopen affected apps after a change.
