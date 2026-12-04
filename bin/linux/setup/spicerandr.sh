#!/bin/bash

set -ueo pipefail

if [ "$(id -u)" -ne 0 ]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo "$0" "$@"
  fi
  echo "Error: This script must be run as root." >&2
  exit 1
fi

cat >/usr/local/bin/x-resize <<'EOF'
#!/bin/sh
set -eu
PATH=/usr/bin:/bin:/usr/local/bin

vda_info=$(/bin/ps -eo pid=,user=,comm= 2>/dev/null | awk '$3 ~ /vdagent/ {print $1, $2; exit}')
[ -n "$vda_info" ] || exit 0
vda_pid=$(printf '%s\n' "$vda_info" | awk '{print $1}')
desktopuser=$(printf '%s\n' "$vda_info" | awk '{print $2}')

desktophome=$(getent passwd "$desktopuser" | cut -d: -f6)
[ -n "$desktophome" ] || exit 0

proc_display=""
proc_xauth=""
if [ -r "/proc/${vda_pid}/environ" ]; then
  proc_display=$(tr '\0' '\n' < "/proc/${vda_pid}/environ" | sed -n 's/^DISPLAY=//p' | head -n 1 || true)
  proc_xauth=$(tr '\0' '\n' < "/proc/${vda_pid}/environ" | sed -n 's/^XAUTHORITY=//p' | head -n 1 || true)
fi

export DISPLAY="${proc_display:-:0}"
export XAUTHORITY="${proc_xauth:-${desktophome}/.Xauthority}"

output=$(/usr/bin/xrandr 2>/dev/null | awk '/ connected/{print $1; exit}')
[ -n "$output" ] || exit 0
/usr/bin/xrandr --output "$output" --auto
EOF
chmod 755 /usr/local/bin/x-resize

cat >/etc/udev/rules.d/50-resize.rules <<'EOF'
ACTION=="change", KERNEL=="card0", SUBSYSTEM=="drm", RUN+="/usr/local/bin/x-resize"
EOF
chmod 644 /etc/udev/rules.d/50-resize.rules

if command -v udevadm >/dev/null 2>&1; then
  udevadm control --reload-rules
fi
