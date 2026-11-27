#!/bin/sh
# Boots an ISO in QEMU with UEFI, a virtio GPU with 3D (Hyprland needs it) and a blank 30 GB disk to
# install onto. No root needed.   scripts/run-vm.sh [ISO]   (BIOS=1 for legacy boot; DISK=path;
# HEADLESS=1 no window (VNC on localhost:5905); QMP=path for a QEMU control socket, e.g. to take screenshots or type from a script; NOCD=1 to boot
# the installed disk)
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
iso=${1:-$(ls -t "$here"/out/rune-linux-*.iso | head -1)}
disk=${DISK:-$here/vm/disk.qcow2}
mkdir -p "$(dirname "$disk")"
[ -f "$disk" ] || qemu-img create -f qcow2 "$disk" 30G
firmware=""
if [ -z "${BIOS:-}" ]; then
    vars="$here/vm/OVMF_VARS.4m.fd"
    [ -f "$vars" ] || cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "$vars"
    firmware="-drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd -drive if=pflash,format=raw,file=$vars"
fi
display="-device virtio-vga-gl -display gtk,gl=on"
# HEADLESS=1: no window; 3D still works, QMP screenshots work, and VNC on localhost:5905 to watch
[ -n "${HEADLESS:-}" ] && display="-device virtio-vga-gl -display egl-headless -vnc 127.0.0.1:5"
extra=""
[ -n "${QMP:-}" ] && extra="-qmp unix:$QMP,server,nowait"
cd_args="-cdrom $iso -boot order=d,menu=on"
[ -n "${NOCD:-}" ] && cd_args="-boot order=c"
# shellcheck disable=SC2086
exec qemu-system-x86_64 -enable-kvm -machine q35 -cpu host -smp 4 -m 4G $firmware \
    $display -device qemu-xhci -device usb-tablet \
    -drive file="$disk",if=virtio \
    $cd_args \
    -nic user,model=virtio-net-pci \
    -audiodev pipewire,id=snd -device intel-hda -device hda-duplex,audiodev=snd $extra
