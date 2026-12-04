#!/bin/bash

set -euo pipefail

usage() {
  echo "Usage: $(basename "$0") <hold|unhold>" >&2
  exit 1
}

ACTION=""
case "${1:-}" in
  hold|h)
    ACTION="hold"
    ;;
  unhold|u)
    ACTION="unhold"
    ;;
  *)
    usage
    ;;
esac

if [ "$(id -u)" -ne 0 ] ; then
  if command -v sudo >/dev/null 2>&1 ; then
    exec sudo "$0" "${ACTION}"
  fi
  echo "Error: This script requires root privileges." >&2
  exit 1
fi

function list_nvidia_installed {
  dpkg-query -W -f='${db:Status-Abbrev}\t${binary:Package}\n' '*nvidia*' 2>/dev/null \
    | awk '$1 ~ /^[hi]i/ {print $2}'
}

PKGS=()
while IFS= read -r pkg; do
  [ -n "${pkg}" ] && PKGS+=("${pkg}")
done < <(list_nvidia_installed)

if [ "${#PKGS[@]}" -eq 0 ] ; then
  echo "No installed NVIDIA packages found." >&2
  exit 0
fi

apt-mark "${ACTION}" "${PKGS[@]}"
