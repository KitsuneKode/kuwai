# Signed upgrade trials

Use a new private directory on a disk with space for the ISO, the guest and overlays. The lab uses one headless KVM guest at a time. It needs the original signed `v0.5.0` tag, the public keys in this checkout, the tools named in `lab.py` and Tesseract for the button trial. Use a clean branch. The release builder reads the committed tree.

```sh
export KUWAI_VM_LAB=$(mktemp -d /var/tmp/kuwai-proof-XXXXXXXX)
python tests/vm/lab.py run ready proof-install
python tests/vm/lab.py run proof-before proof-desktop proof-command proof-after
python tests/vm/lab.py run proof-button proof-rescue proof-lock
python tests/vm/lab.py run proof-recheck
python tests/vm/lab.py run shell-invalid shell-dies shell-hangs
python tests/vm/lab.py run proof-databases proof-system-cuts proof-migration-cuts
python tests/vm/lab.py run proof-desktop-cuts proof-checked-cuts
python tests/vm/lab.py run proof-undo proof-installer-cuts proof-undo-cuts
```

The first two lines after the export build the saved disks. Stop if a prerequisite fails. Reuse those disks only for that build. Start in another directory for a new build. The original `run all` suite stays separate.

The ISO signature must match the pinned Arch signer. The bootstrap uses the original tag with a local download address. The installed release comes from the unmodified signed tag. Only the guest receives a new trust anchor. The guest creates a test key and signs the candidate with a lab version and local source address.

`proof-desktop-cuts` runs the updater installed on the machine. `proof-checked-cuts` starts on the same old desktop but first asks its verifier for a checked copy of the new updater and uses that copy throughout. Keep the two results separate. The publication trials stop the guest process at a selected file operation and kill the VM. The database trial adds two copies of real Arch databases and forces the fallback path for the last three cuts. The migration trial starts with a flat copy of the previous greeter.

The evidence directory holds a result file for each trial, pictures, logs and the full inventory comparisons. The inventories hash ordinary files, preserve link targets, permissions, owners and extended attributes, and record package versions and explicit installs, unit states and dconf settings. They omit the live kernel, device, runtime and temporary mounts and the read-only host package cache. Compare the complete diffs even when the configuration checks pass. A repeat can write logs or timestamps and SSH starts a new transient scope.

After checking the results, `python tests/vm/lab.py clean` deletes all disks, downloads and temporary data in the selected private lab. Do not point it at a shared directory.
