#!/bin/bash

set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo "$0" "$@"
  fi
  echo "Error: This script must be run as root." >&2
  exit 1
fi

apt-get update
apt-get install -y \
  i3 i3lock xss-lock rxvt-unicode-256color fonts-inconsolata scrot \
  xautolock xbacklight i3status dex libnotify-bin
