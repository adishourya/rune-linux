# Live session only: tty1 goes straight into Hyprland (through uwsm).
if [ "$(id -un)" = liveuser ] && [ "$(tty)" = /dev/tty1 ] && uwsm check may-start >/dev/null 2>&1; then
    exec uwsm start hyprland-uwsm.desktop
fi
