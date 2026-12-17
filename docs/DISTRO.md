Distribution support
====================

Arch Linux is the supported install target. The [AUR package](manual/install.md)
installs dependencies and the signed release bootstrap. Run `kuwai-setup` as
your regular user. From a trusted clone, preview a developer install with
`./install.sh --dry-run`. CachyOS, EndeavourOS and Manjaro share the pacman
checks. Their package versions can differ from Arch.

On [Omarchy](OMARCHY.md), follow the overlay instructions. Omarchy manages
packages, boot and login. Check for Hyprland 0.57 or newer before switching.

NixOS and Home Manager (experimental)
-------------------------------------

NixOS support remains experimental until CI runs `nix build`.
In the checkout, use `nix build .#kuwai` or `nix develop`. The flake targets
x86_64-linux and aarch64-linux. Pin the input in your own flake lock file.

```nix
inputs.kuwai.url = "github:KitsuneKode/kuwai";
```

Import this module in your Home Manager configuration with the flake inputs
in scope. Enable the Hyprland option only if kuwai can own
`~/.config/hypr/hyprland.lua`. Keep your previous config backed up.

```nix
{
  imports = [ inputs.kuwai.homeManagerModules.default ];
  programs.kuwai = {
    enable = true;
    systemd.enable = true;
    hyprland.enable = true;
    settings = { clock24 = true; };
  };
}
```

Omit `settings` for changes through the shell. Setting it makes
`~/.config/kuwai/settings.json` a Home Manager file. Keep secrets out of the
Nix store. To select another build, set `programs.kuwai.package`.
Enable Hyprland, PipeWire and portals in your system configuration. The
module does not install the greeter, privileged helpers or system units.
Some helpers still use Arch paths and packages. A full NixOS session
remains unverified.

Fedora and Debian family (diagnostics only)
--------------------------------------------

The Fedora CI job runs headless. It expects missing Hyprland and Quickshell
in the minimal image and rejects other hard failures. The Debian, Ubuntu and
Pop!_OS checks use fixtures. Package names are suggestions. Your repositories
may lack the required versions or third-party companions. Verify the upstream
before installing them. Use your distribution's update tools.

Run these from a checkout with Python 3 and jsonschema 4.18 or newer installed.

```sh
python3 lib/distro.py
bin/kuwai-stack-health
bin/kuwai-doctor --json
bin/kuwai-suite status --json
```

Outside Arch, stack health reports runtime versions and skips the pacman
NVIDIA comparison. Qt mismatch logs still fail. Doctor returns 1 for a
`bad` check. Warnings include optional services and tools. Doctor runs no repairs. Both output
formats include session checks. Headless checks show `skipped` when neither
`WAYLAND_DISPLAY` nor `HYPRLAND_INSTANCE_SIGNATURE` is set. Set
`KUWAI_DOCTOR_NO_SMOKE=1` to suppress the notification delivery test.

The suite report lists binaries on PATH, their versions when available,
Reaper's `--ocr-select` support and each v1 schema file. Missing or invalid
contract sets return 1. The check validates all seven Draft 2020-12 schemas
and their fixtures with a local registry. Missing validation support also
returns 1. Plain `kuwai suite status` keeps
the Settings panel's list. The Nix wrapper also accepts
`kuwai suite status --json` and `kuwai doctor --json`.
