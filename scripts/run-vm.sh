#!/bin/sh
# Boots an ISO in QEMU with UEFI, a virtio GPU with 3D (Hyprland needs it) and a blank 30 GB disk to
# install onto. No root needed.   scripts/run-vm.sh [ISO]   (BIOS=1 for legacy boot; DISK=path)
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
# shellcheck disable=SC2086
exec qemu-system-x86_64 -enable-kvm -machine q35 -cpu host -smp 4 -m 4G $firmware \
    -device virtio-vga-gl -display gtk,gl=on \
    -drive file="$disk",if=virtio \
    -cdrom "$iso" -boot order=d,menu=on \
    -nic user,model=virtio-net-pci \
    -audiodev pipewire,id=snd -device intel-hda -device hda-duplex,audiodev=snd
