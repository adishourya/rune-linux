# rune-linux

An Arch Linux based system with one desktop: [Hyprland](https://hypr.land), the rune
[Quickshell](https://quickshell.org) bar and [runeterm](https://github.com/adishourya/runeterm).
Dark, quiet chrome, Inter and [Martian Mono](https://github.com/evilmartians/mono), and the current
terminal session's colour as the only accent. Firefox, NetworkManager and Bluetooth, and nothing else.

The ISO boots into the desktop (live) and installs with [Calamares](https://calamares.io): offline,
in a few minutes, onto a whole disk, next to another system, or onto partitions you choose
(ext4 or btrfs, optional encryption).

```
ISO ──boot──▶ live desktop ──"Install rune-linux"──▶ Calamares
                                                     │ copy the live system to disk (offline)
                                                     │ kernel from the ISO, live-only bits out
                                                     │ GPU drivers: keep this machine's, remove the rest
                                                     ▼
                                       reboot ▶ boot splash ▶ ly ▶ Hyprland
```

## Graphics

The ISO carries every driver; the installer keeps only the ones the machine needs (`lspci`):

| GPU | Driver |
| --- | --- |
| Intel, AMD, virtual machines | mesa (open source) |
| NVIDIA Turing (2018, GTX 16 / RTX 20) and newer | NVIDIA's open kernel driver (`nvidia-open`), with kernel modesetting; S0ix suspend on laptops |
| NVIDIA older than Turing | nouveau (open source) |

If the live desktop doesn't come up, pick **safe graphics** in the boot menu.

## What's in it

| | |
| --- | --- |
| Desktop | Hyprland (Lua config), uwsm, ly (login), Plymouth (boot splash), the rune bar: launcher, files, clipboard, Wi-Fi, Bluetooth, sound, brightness |
| Apps | runeterm (+ spooky sessions), Firefox (styled like runeterm), yazi |
| System | linux, NetworkManager + iwd, BlueZ, PipeWire, firmware for common Wi-Fi/GPUs |

No man pages, docs or translations other than English (`NoExtract` in `profile/pacman.conf`).

## Repository

```
profile/            the archiso profile: packages, boot menus, the live session
pkgbuilds/          packages built into the local [rune] repo
  runeterm/         runeterm + spooky, from source
  ttf-martian-mono/ the font
  rune-desktop/     the desktop's configs (from desktop/) as every new user's defaults, plus its dependencies
  rune-plymouth/    the boot splash
  rune-calamares/   the installer's settings, branding and hardware scripts
  calamares/, ckbcomp/   vendored from the AUR
desktop/            the configs, copied from the hyprland-rune dotfiles by scripts/sync-desktop.sh
build.sh            packages → repo/ → mkarchiso → out/
scripts/            sync-desktop.sh, size-report.sh, run-vm.sh
```

## Building

GitHub Actions builds the ISO on every push (an artifact for a week) and publishes tagged versions
(`v0.1.0`) as Releases. Locally, on Arch:

```sh
scripts/sync-desktop.sh            # only when the dotfiles changed
sudo ./build.sh                    # needs archiso; out/rune-linux-YYYY.MM.DD-x86_64.iso
scripts/run-vm.sh                  # boot it in QEMU (qemu-desktop, edk2-ovmf), with a disk to install onto
```

`build.sh` installs the build tools and makedepends with pacman (and updates the system), builds the
packages as your user, then runs mkarchiso as root.
