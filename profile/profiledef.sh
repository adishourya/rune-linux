#!/usr/bin/env bash
# shellcheck disable=SC2034
# rune-linux's ISO (archiso). Built by ../build.sh, which first builds pkgbuilds/ into the [rune] repo.

iso_name="rune-linux"
iso_label="RUNE_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"
iso_publisher="rune-linux <https://github.com/adishourya/rune-linux>"
iso_application="rune-linux live and installer"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="arch"
buildmodes=('iso')
bootmodes=('bios.syslinux'
           'uefi.grub')
pacman_conf="pacman.conf"
# EROFS with LZMA at its highest level: the smallest image archiso can make.
airootfs_image_type="erofs"
airootfs_image_tool_options=('-zlzma,109' -E 'ztailpacking,fragments,dedupe')
bootstrap_tarball_compression=(zstd -c -T0 --long -19)
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/sudoers.d/liveuser"]="0:0:440"
  ["/usr/local/bin/rune-live-setup"]="0:0:755"
)
