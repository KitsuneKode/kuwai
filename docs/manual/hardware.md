# Your hardware

Some laptops need one more package or setting before everything works. kuwai knows a number of these cases and looks whether yours is one.

```sh
kuwai doctor --hardware
```

This only reads. It asks for no password and changes nothing.

## What you see

| Mark | Meaning |
| --- | --- |
| • | Something is missing or not working now. The line below says what helps |
| ✓ | Worth knowing. Do something only if you have the problem it describes |

Most advice comes from other people with the same hardware. kuwai then says **Reported by others, not tested by us**, and leaves the change to you.

You see the same lines when you install kuwai. The full installer adds the few packages that we tried ourselves to its normal package step. After `kuwai update-self`, kuwai names what shows now, because a new version can know more hardware.

If nothing is found, that isn't a promise that everything works. It means kuwai knows no problem that fits.

## What it knows

- **Graphics:** a missing NVIDIA driver, older NVIDIA cards, an NVIDIA card that never switches off, video on older Intel chips.
- **Screen:** no brightness control, two ASUS laptops with a freezing picture or dead brightness keys, DisplayLink docks.
- **Sound and camera:** Intel sound chips without their firmware, built-in cameras on newer Intel laptops and older Macs.
- **Wi-Fi and Bluetooth:** Broadcom, Marvell, MediaTek and Intel Wi-Fi 7 cards, and a missing country.
- **Keyboard and touchpad:** Apple keyboards with media keys first, older Synaptics touchpads.
- **Whole computers:** Surface, Macs with a T2 chip, ASUS ROG, one HP ZBook, and computers with little memory.

[The full table](../HARDWARE.md) has the source, the risk and the way back for each one, and what was left out.

## Change a setting, and take it back

When the advice is a `kuwai system tune` part, look first:

```sh
kuwai system tune --only zram --dry-run
kuwai system tune --only zram
kuwai system tune --only zram --undo
```

Only the last two ask for your password. See [System tuning](system-tune.md).

## Start-up options

Some advice says to add something to the start-up options. These are words the kernel reads when the computer starts. kuwai never changes them for you.

- **GRUB:** add them inside the quotes of `GRUB_CMDLINE_LINUX_DEFAULT` in `/etc/default/grub`, then run `sudo grub-mkconfig -o /boot/grub/grub.cfg`.
- **systemd-boot:** add them to the end of the `options` line of your entry in `/boot/loader/entries`.

Try one at a time and restart. To take one back, remove it the same way. If the computer doesn't start, choose the entry in the start menu, press **e** and remove the word there: that counts for one start only.

## Your computer isn't in the list

`kuwai doctor --hardware --report` shows a short description without names or serial numbers. Read it, then add it to an issue with what doesn't work. See the [tester checklist](../HARDWARE-TESTING.md).
