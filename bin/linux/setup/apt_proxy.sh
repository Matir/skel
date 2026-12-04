#!/bin/bash

set -o errexit
set -o nounset

if [ "$(id -u)" -ne 0 ]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo "$0" "$@"
  fi
  echo "Error: This script must be run as root." >&2
  exit 1
fi

if test -f /etc/apt/apt.conf.d/90-proxy ; then
  echo "Looks already setup."
  exit 0
fi

cat >/etc/apt/proxy-detect <<'EOF'
#!/bin/bash

PROXY="192.168.60.10:3142"
PROXY_HOST="${PROXY%:*}"
PROXY_PORT="${PROXY#*:}"

if ! command -v nc >/dev/null 2>&1 ; then
  echo DIRECT
  exit 0
fi

if nc -w 2 -z "${PROXY_HOST}" "${PROXY_PORT}" >/dev/null 2>&1 ; then
  echo "http://${PROXY}"
  exit 0
fi

echo DIRECT
EOF

chmod 755 /etc/apt/proxy-detect

cat >/etc/apt/apt.conf.d/90-proxy <<'EOF'
Acquire::http::Proxy-Auto-Detect "/etc/apt/proxy-detect";
EOF

echo "Setup APT Proxying."
