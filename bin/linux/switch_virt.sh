#!/bin/bash

set -euo pipefail

if [ $# -ne 1 ] ; then
  echo "Usage: $(basename "$0") <kvm|vbox>" >&2
  exit 1
fi

MODE="$1"
if [ "${MODE}" != "kvm" ] && [ "${MODE}" != "vbox" ] ; then
  echo "Usage: $(basename "$0") <kvm|vbox>" >&2
  exit 1
fi

if [ "$(id -u)" -ne 0 ] ; then
  if command -v sudo >/dev/null 2>&1 ; then
    exec sudo "$0" "$@"
  fi
  echo "Sorry, this requires root." >&2
  exit 1
fi

detect_kvm_arch_mod() {
  if grep -qE '^flags[[:space:]]*:.*\bvmx\b' /proc/cpuinfo 2>/dev/null; then
    echo "kvm_intel"
  elif grep -qE '^flags[[:space:]]*:.*\bsvm\b' /proc/cpuinfo 2>/dev/null; then
    echo "kvm_amd"
  elif [ -d /sys/module/kvm_intel ]; then
    echo "kvm_intel"
  elif [ -d /sys/module/kvm_amd ]; then
    echo "kvm_amd"
  else
    echo ""
  fi
}

vbox_service() {
  local action="$1"
  if command -v systemctl >/dev/null 2>&1; then
    local svc
    for svc in virtualbox.service vboxdrv.service; do
      if systemctl list-unit-files --type=service "${svc}" 2>/dev/null | grep -q "^${svc}"; then
        systemctl "${action}" "${svc}"
        return 0
      fi
    done
  fi
  if [ -x /etc/init.d/virtualbox ]; then
    /etc/init.d/virtualbox "${action}"
    return 0
  fi
  echo "Error: Could not find VirtualBox systemd service or /etc/init.d/virtualbox." >&2
  return 1
}

KVM_ARCH_MOD="$(detect_kvm_arch_mod)"

if [ "${MODE}" = "kvm" ] ; then
  vbox_service stop || true
  modprobe kvm
  if [ -n "${KVM_ARCH_MOD}" ]; then
    modprobe "${KVM_ARCH_MOD}"
  fi
elif [ "${MODE}" = "vbox" ] ; then
  for mod in kvm_intel kvm_amd kvm; do
    if [ -d "/sys/module/${mod}" ]; then
      modprobe -r "${mod}"
    fi
  done
  vbox_service start
fi
