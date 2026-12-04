#!/bin/bash

set -ueo pipefail

usage() {
  echo "Usage: $(basename "$0") <bridge> <dest_iface>" >&2
  echo "       $(basename "$0") -d <bridge>" >&2
  exit 1
}

ACTION="add"
if [ "${1:-}" = "-d" ] ; then
  ACTION="del"
  shift
fi

if [ "${ACTION}" = "add" ] ; then
  if [ "$#" -ne 2 ] ; then
    usage
  fi
  BRIDGE="${1}"
  DEST="${2}"
else
  if [ "$#" -lt 1 ] || [ "$#" -gt 2 ] ; then
    usage
  fi
  BRIDGE="${1}"
  DEST="${2:-}"
fi

if [ "$(id -u)" -ne 0 ] ; then
  if command -v sudo >/dev/null 2>&1 ; then
    if [ "${ACTION}" = "del" ] ; then
      exec sudo "$0" -d "${BRIDGE}"
    else
      exec sudo "$0" "${BRIDGE}" "${DEST}"
    fi
  fi
  echo "Error: This script requires root privileges." >&2
  exit 1
fi

function setup_span {
  if tc qdisc show dev "${1}" | grep -q 'qdisc ingress ffff' ; then
    return 0
  fi
  tc qdisc add dev "${1}" ingress
  tc filter add dev "${1}" parent ffff: protocol all u32 match u8 0 0 action mirred egress mirror dev "${DEST}"
}

function del_span {
  if ! tc qdisc show dev "${1}" | grep -q 'qdisc ingress ffff' ; then
    return 0
  fi
  tc qdisc del dev "${1}" ingress
}

function handle_iface {
  case "${ACTION}" in
    add)
      setup_span "${1}"
      ;;
    del)
      del_span "${1}"
      ;;
    *)
      echo "Unknown action!" >&2
      exit 1
      ;;
  esac
}

function get_bridge_ifaces {
  bridge link | awk -v br="${1}" '
    {
      for (i = 1; i < NF; i++) {
        if ($i == "master" && $(i + 1) == br) {
          iface = $2
          sub(/:$/, "", iface)
          sub(/@.*/, "", iface)
          print iface
          break
        }
      }
    }
  '
}

get_bridge_ifaces "${BRIDGE}" | while IFS= read -r iface ; do
  [ -n "${iface}" ] || continue
  handle_iface "${iface}"
done
