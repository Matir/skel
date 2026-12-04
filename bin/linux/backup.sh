#!/bin/bash

set -o nounset
set -o errexit
set -o pipefail

if [ "$(uname)" != "Linux" ]; then
  echo "Error: This backup script is only intended for use on Linux." >&2
  exit 1
fi

USER_NAME="${USER:-$(id -un)}"
EXCLUDE_FILE="${HOME}/.rsync_ignore"

if [ ! -f "${EXCLUDE_FILE}" ]; then
  echo "Error: Exclude file '${EXCLUDE_FILE}' not found." >&2
  exit 1
fi

shopt -s nullglob
matches=( /media/"${USER_NAME}"/[bB]ackup/"${USER_NAME}"/ )
shopt -u nullglob
if [ ${#matches[@]} -gt 0 ]; then
  DEFAULT="${matches[0]}"
else
  DEFAULT="/media/${USER_NAME}/Backup/${USER_NAME}/"
fi
DEST="${1:-${DEFAULT}}"

function verify_dest {
  if [ -z "$1" ] ; then
    echo "Bad count of backup destinations." >&2
    exit 1
  fi
  local dir="$1"
  if [ ! -d "${dir}" ] ; then
    echo "Error: Destination directory '${dir}' does not exist (is the backup drive mounted?)." >&2
    exit 1
  fi
  case "${dir}" in
    /media/*|/mnt/*)
      local dest_dev root_dev
      dest_dev="$(stat -c '%d' "${dir}")"
      root_dev="$(stat -c '%d' /)"
      if [ "${dest_dev}" = "${root_dev}" ]; then
        echo "Error: Destination '${dir}' is on the root filesystem (backup drive not mounted?)." >&2
        exit 1
      fi
      ;;
  esac
  if [[ "${dir}" != */ ]] ; then
    echo -n "Destination ${dir} does not end in a /, " >&2
    echo "this is probably not what you want!" >&2
    echo "Press Enter to continue, or Ctrl-C to cancel." >&2
    read -r
  fi
}

verify_dest "$DEST"

time nice rsync -Hax --delete --exclude-from="${EXCLUDE_FILE}" \
  --delete-excluded "${HOME}/" "$DEST"
echo "Backup completed..."
time sync
echo "Run finished, safe to unmount."
