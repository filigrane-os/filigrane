# Intel Mac with a T2 chip

MacBook Pro/Air 2018-2020, Mac mini 2018, iMac 2020, iMac Pro, Mac Pro 2019. Detected automatically with `lspci` (`106b:1801` / `106b:1802`), like Omarchy.

## Approach

Omarchy uses a patched `linux-t2` kernel (Arch). Void has none: we keep the Void kernel and build the missing drivers with **DKMS**, rebuilt at every kernel update.

| Feature | Source |
|---|---|
| Keyboard, trackpad (virtual USB), audio | DKMS `t2bce` (`t2bce_core/dma/vhci/audio`, AdityaGarg8/t2bce repository, pinned revision) |
| Broadcom Wi-Fi, Bluetooth, NVMe, `hid-apple` | Void 6.18 kernel (already enabled). Keyboard: Fn and left Ctrl swapped on the internal keyboard only (`HID_APPLE_OPTS` in `setup.sh`, patch 9002 of the `t2-trackpad` DKMS) |
| Wi-Fi: firmware | official t2linux script, run by hand (`t2-wifi-firmware`) |
| Fans | DKMS `applesmc-t2`: `applesmc.c` from v6.18.7 + the `30xx-applesmc` fixes of t2linux (pinned revision, checked against `applesmc/SHA256SUMS`, 6.18 series only). The `applesmc` of the Void kernel blocks the boot on T2: it is blacklisted, and the `t2fanrd` service (Rust, Omarchy values) loads the DKMS version after the boot, or stops if it is missing |
| Processor power | udev rule `73-t2-power-limit.rules` (13" models with a 28 W chip): 25 W sustained, 30 W in bursts. The Apple firmware leaves 100 W / 125 W; the chip then reached 100 °C under load and the hardware cut its clock by 17 for up to 86 ms every few seconds, which broke the sound. Other values: `POWER_LONG_W=28 POWER_SHORT_W=35 sudo -E ./setup.sh --only power` |
| Bluetooth audio | Wi-Fi power save off only while a Bluetooth audio device is connected (udev rule `74-t2-bt-audio-wifi.rules` + `/usr/local/libexec/t2-bt-audio-wifi`, `--only net`): Wi-Fi and Bluetooth share the BCM4364 radio, and a Bluetooth headset skipped with power save on. On a 2.4 GHz network the Wi-Fi also starves the Bluetooth (~100 kbit/s reach the headset, skips every second; fine on 5 GHz), so iwd prefers 5 GHz (`hardware/mac-t2/iwd.conf`, appended to `/etc/iwd/main.conf` by `bootstrap.sh`). The Bluetooth runs the factory firmware of the chip (no patch file exists for the BCM4364 on Linux) |
| Audio: speakers / headphones | ALSA UCM profiles of the t2bce repository; on MacBookPro16,2, macOS-like speaker DSP (`audio/`): asahi-audio FIR of the 13" M1 MacBook Pro (j293, same chassis) + bankstown + lsp-plugins, loaded by WirePlumber (~10 % of one core while playing) |
| Trackpad | DKMS `t2-trackpad`: `hid-apple` and `hid-magicmouse` from v6.18.7 + t2linux fixes (HID part of 4001, 4003-4005, pinned revision) + `9001` (manual port of the stable fixes up to v6.18.57, including a security fix). Without it, the Void kernel sees the trackpad as a mouse (no two-finger scrolling). On wake, the trackpad could stay out of multitouch mode (clicks only, pointer frozen): `/etc/zzz.d/resume/20-t2-trackpad` reloads `hid_magicmouse` after every wake through `/usr/local/bin/t2-trackpad-reset`, which the menu also offers by hand ("Trackpad: Reset", sudo asks for the password) (`setup.sh --only trackpad`). `t2-compat.h` replaces the missing Apple Silicon SPI definitions. 6.18 series only |
| Bluetooth LE reconnection | DKMS `t2-bluetooth`: the `bluetooth` module of the Void kernel rebuilt with `0001-broadcom-adv-type.patch` (t2linux/linux-t2-patches #57). The BCM4364 firmware sets vendor bits in the advertising type (`unknown advertising packet type: 0x21` in `dmesg`), so the kernel dropped it and an LE mouse (MX Master) had to be connected by hand. Sources of the stable tag on git.kernel.org, not pinned by checksum (they change with most point releases): downloaded over HTTPS at the first build for a kernel version. If the build fails, the kernel's own module stays. Drop it once the kernel has the fix (`setup.sh --only bluetooth`; removal: `sudo dkms remove -m t2-bluetooth -v 1 --all`) |
| Keyboard | Command = niri's Mod key (Super), copy/paste = Ctrl+C/V, no keyd remapping. keyd captures the internal keyboard: the `appletb` DKMS (v2, `0001-keyd-virtual-keyboard.patch`) also listens to its virtual keyboard for Fn and waking the Touch Bar. Fn and left Ctrl swapped |
| Touch Bar | DKMS `appletb`: `hid-appletb-kbd`, `hid-appletb-bl` (and `appletbdrm`, built but not loaded), disabled in the Void kernel config. Sources of the stable tag `v<version>` on git.kernel.org, checked against `appletb/SHA256SUMS`. Special keys drawn by the T2 (Fn for F1-F12), like Omarchy, without the `tiny-dfr` daemon |

Settings applied: kernel parameters `intel_iommu=on iommu=pt pm_async=off mem_sleep_default=s2idle no_console_suspend` (suspend, see **Sleep**), `rd.luks.allow-discards` (TRIM through LUKS: btrfs then turns on `discard=async` by itself), `brcmfmac.feature_disable=0x82000` (wpa_supplicant 2.11+ breaks Broadcom Wi-Fi), modules loaded at boot (`/etc/modules-load.d/t2.conf`) and added to the dracut initramfs.

## Before installing (on macOS)

1. Recovery (Cmd+R at boot) > Startup Security Utility: security **No Security**, **allow booting from external media**.
2. A **USB keyboard and mouse** and a **USB Ethernet adapter**: without `t2bce`, the internal keyboard, trackpad and Wi-Fi do not work during the installation.
3. Boot the Void ISO with the **Option** key (choose "EFI Boot").

## Install

```
./install-void.sh --disk /dev/nvme0n1 --user <login> --profile baremetal
```

Warning: `install-void.sh` uses **the whole disk** and **erases macOS**. No dual boot for now. To keep macOS, install on an external SSD (`--disk /dev/sdX`).

The bootstrap detects the T2 chip, installs the headers and DKMS, builds `t2bce`, and configures the boot, the fans and the audio.

## Dual boot (Void next to Omarchy or another Linux)

Target case (not yet tested end to end): a LUKS2 + btrfs volume already used by another system, booted by Limine from a Linux ESP separate from Apple's. Void installs into top-level subvolumes next to it:

| Subvolume | Mounted on (Void) | Role |
|---|---|---|
| `@void` | `/` | Void root |
| `@home-void` | `/home` | Void's own home (dotfiles of the repository without conflict) |
| `@home` (the other system) | `/mnt/omarchy-home`, link `~/home.bak` | old home, untouched |
| `@swap` | `/swap` | No_COW swapfile (swap only, no hibernation) |

The ESP is mounted on `/boot/efi`: the kernels stay in `@void`, only `/boot/efi/void/` is written on the ESP.

`./dualboot.sh` (root, idempotent) writes `/etc/fstab`, `/etc/dracut.conf.d/10-dualboot.conf` (hostonly, `crypt btrfs resume`) and `/etc/kernel/cmdline` with the UUIDs detected at run time (none in the repository). The keyboard of the LUKS prompt is `us` by default (`LUKS_KEYMAP`), since the passphrase must be typed as on the other system. `setup.sh` then adds its T2 parameters to `/etc/kernel/cmdline`.

### Boot and rollback

- **Limine**: `limine-void sync` (run by the `/etc/kernel.d/post-install` and `post-remove` hooks) copies the two most recent kernels into `/boot/efi/void/` and rewrites only the `/+Void Linux` block at the end of `limine.conf` (previous copy: `limine.conf.void-bak`). `default_entry` and the entries of the other system are not touched. It takes the same lock as Omarchy's Limine tools (`/run/lock/boot-partition.lock`).
- **Kernels**: do not use `vkpurge rm all` (it keeps only the running kernel). Use `limine-void purge --yes`, which keeps the two most recent ones and the pinned kernel.
- **`t2-rollback`**: if the latest kernel breaks the hardware, `sudo t2-rollback` holds the kernel updates (`xbps-pkgdb -m hold`), puts the previous kernel at the top of the "Void Linux" menu and offers to reboot (Limine has no "next boot only": choose "Void Linux" in the menu). `t2-rollback 6.18.56_1` for a precise version, `t2-rollback --undo` to go back to the most recent one, `--status` for the state.
- **Updates**: `void-update` (instead of `xbps-install -Su`) takes a snapper snapshot of `@void` before and after (10 kept, no hourly snapshots). No `limine-snapper-sync` on Void: no Limine entry per snapshot. To restore snapshot `N` from the other system (or a live USB stick), with `@void` not mounted:
  ```
  mount -o subvolid=5 /dev/mapper/<volume> /mnt/top
  mv /mnt/top/@void /mnt/top/@void.broken
  btrfs subvolume snapshot /mnt/top/@void.broken/.snapshots/N/snapshot /mnt/top/@void
  ```
  then reboot into Void. Once checked, delete `@void.broken` (its nested snapshots first).

**Hibernation**: disabled (`nohibernate`). Unreliable on T2 Macs (failed attempt on this Mac), and dangerous with dual boot: both systems share the same btrfs file system. If one is hibernated, never boot the other (possible corruption). Plain sleep does not have this problem.

**Sleep**: the Wi-Fi card (ARPT) no longer wakes the machine (`72-t2-wifi-nowake.rules`); it caused spurious wake-ups with the lid closed. No automatic sleep when idle (lock after 5 min, screen off after 10 min, like Omarchy): on 18 Oct 2026, an S3 sleep started on battery never resumed (cold boot the next day, btrfs `tree-log replay`, no trace after `suspend entry`), and the session was lost. The cause is undecided between a drained battery and a crash on wake: the `/etc/zzz.d/{suspend,resume}/10-sleeplog` hooks (`setup.sh --only sleeplog`) log the battery (`grep sleeplog /var/log/socklog/user/current`). Omarchy has the same T2 cmdline and no sleep workaround. Manual sleep stays possible. On 15 Dec 2026 it happened again, battery at 73 %: an S3 sleep started 5 min after closing the lid never woke up (last log line 1 min after closing, cold boot 10 min later), so the cause is a crash in S3, not the battery. Since then the default is `s2idle` (`mem_sleep_default=s2idle`, `cat /sys/power/mem_sleep`): it drains more but does not go through the firmware; `no_console_suspend` keeps the console printing during suspend and the `10-sleeplog` hook records the mode and runs `sync` before sleeping, so that its line survives a crash. To go back to S3 for one sleep: `echo deep | sudo tee /sys/power/mem_sleep`. Slow wake: on S3 wake, the kernel turned cores 1 to 7 back on in 10 to 35 s (`Enabling non-boot CPUs`, same symptom on a 2015 MacBook Pro), black screen meanwhile, so that the lid seemed not to wake the machine. `setup.sh --only sleeplog` turns them off before sleep and back on after (`/etc/zzz.d/{suspend/90-cpu-offline,resume/05-cpu-online}`). elogind (lid) does not run `/etc/zzz.d`: the `/usr/libexec/elogind/system-sleep/50-zzz.d` hook relays them. The lid does not bring the machine out of sleep (only the power button, S3 as well as s2idle, LID0 and EC armed): elogind therefore ignores the lid (`system/elogind/10-lid.conf`) and niri calls `~/.local/bin/lid`, which locks and turns the screen off, then sleeps only after 5 min with the lid closed. The `e-suspend: segfault` message on wake is a known bug of elogind 252 ([elogind #341](https://github.com/elogind/elogind/issues/341), fixed in 255): it happens after the sleep, with no effect.

**Silent audio after a wake**: seen on 8 Dec 2026 after two S3 sleeps: the speakers PCM stays `RUNNING` with `hw_ptr: 0` (`/proc/asound/card0/pcm0p/sub0/status`), players hang, nothing in `dmesg`, and restarting WirePlumber changes nothing at once. It came back later the same evening without a reboot; what released it is unknown. `t2bce` is pinned to a later revision that resets the audio buffers on resume and reorders the suspend steps; not yet proven on this Mac over many sleeps. An upgrade (`setup.sh --only dkms`, then reboot) touches only the newest kernel: if the keyboard or the audio is worse, boot the previous kernel from the boot menu, it keeps the old driver.

## After the first boot

1. Wi-Fi/Bluetooth: `t2-wifi-firmware`, method 5 (without macOS, downloads Apple's recovery image; choose macOS Monterey to Sonoma), then reboot.
2. Check: `lsmod | grep -E 't2bce|hci_bcm4377|brcmfmac'` and `dmesg | grep -iE 'brcmfmac|t2bce'`.
3. Fans: `sudo sv status /var/service/t2fanrd`.

## Status

In daily use on a MacBookPro16,2 (2020). Not tested on the other T2 models.

Reuse: `./hardware/mac-t2/setup.sh --only dkms|touchbar|smc|trackpad|bluetooth|keys|boot|audio|fan|power|sleeplog|net|tools|clock` (`T2_FORCE=1` to force it without a detected chip).

Sources: [t2linux](https://wiki.t2linux.org/), [t2bce](https://github.com/AdityaGarg8/t2bce), [Omarchy fix-t2.sh](https://github.com/omacom/omarchy/blob/quattro/install/hardware/apple/fix-t2.sh).
