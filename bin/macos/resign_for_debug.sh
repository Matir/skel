#!/bin/bash

set -euo pipefail

if [ "$(uname)" != "Darwin" ]; then
  echo "Error: This script is only supported on macOS." >&2
  exit 1
fi

if ! command -v codesign >/dev/null 2>&1; then
  echo "Error: codesign command not found." >&2
  exit 1
fi

usage() {
  echo "Usage: $(basename "$0") [-f] <binary_name_or_path> [destination]" >&2
}

# Default values
FORCE=false
DEST_PATH=""
ENTITLEMENTS_FILE=""

cleanup() {
  if [ -n "${ENTITLEMENTS_FILE}" ] && [ -f "${ENTITLEMENTS_FILE}" ]; then
    rm -f -- "${ENTITLEMENTS_FILE}"
  fi
}
trap cleanup EXIT

# Parse flags (looking for -f)
while getopts "f" opt; do
  case "$opt" in
    f) FORCE=true ;;
    *) usage; exit 1 ;;
  esac
done
shift $((OPTIND - 1))

# Check for first argument
if [ "$#" -lt 1 ] || [ -z "${1:-}" ]; then
  echo "Error: No binary specified." >&2
  usage
  exit 1
fi

# 1. Resolve the Source Binary
if [[ "$1" == *"/"* ]]; then
  SOURCE_BIN="$1"
else
  SOURCE_BIN="$(type -P "$1" || true)"
fi

if [ -z "${SOURCE_BIN}" ] || [ ! -f "${SOURCE_BIN}" ]; then
  echo "Error: Could not find binary at '$1'." >&2
  exit 1
fi

# 2. Determine Destination Path
if [ "$#" -ge 2 ] && [ -n "${2:-}" ]; then
  DEST_PATH="$2"
  # If destination is a directory, append the basename
  if [ -d "${DEST_PATH}" ]; then
    DEST_PATH="${DEST_PATH%/}/$(basename "${SOURCE_BIN}")"
  fi
else
  # No destination given: create a temp directory
  TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/debug_unlock.XXXXXX")"
  DEST_PATH="${TMP_DIR}/$(basename "${SOURCE_BIN}")"
  echo "Notice: No destination provided. Using temp path: ${DEST_PATH}"
fi

# 3. Check for Collision / Self-overwrite
if [ -e "${DEST_PATH}" ] && [ "${SOURCE_BIN}" -ef "${DEST_PATH}" ]; then
  echo "Error: Source and destination refer to the same file ('${DEST_PATH}'). Refusing to modify in place." >&2
  exit 1
fi

if { [ -e "${DEST_PATH}" ] || [ -L "${DEST_PATH}" ]; } && [ "${FORCE}" = false ]; then
  echo "Error: Destination '${DEST_PATH}' already exists. Use -f to overwrite." >&2
  exit 1
fi

# 4. Copy and Sign
cp -f -- "${SOURCE_BIN}" "${DEST_PATH}"
chmod +x -- "${DEST_PATH}"

ENTITLEMENTS_FILE="$(mktemp "${TMPDIR:-/tmp}/entitlements.XXXXXX")"
cat <<'EOF' > "${ENTITLEMENTS_FILE}"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.get-task-allow</key>
    <true/>
    <key>com.apple.security.cs.disable-library-validation</key>
    <true/>
</dict>
</plist>
EOF

echo "Unlocking: ${SOURCE_BIN} -> ${DEST_PATH}"
if codesign -s - --entitlements "${ENTITLEMENTS_FILE}" -f "${DEST_PATH}"; then
  echo "✅ Success! You can now debug: ${DEST_PATH}"
else
  echo "❌ Error: Code signing failed." >&2
  exit 1
fi
