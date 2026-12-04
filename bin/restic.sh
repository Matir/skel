#!/bin/bash
#
# Script to execute a restic backup script specific to the current hostname.
#
set -o errexit
set -o nounset
set -o pipefail

# Get the current hostname (prefer short hostname, with FQDN fallback)
FULL_HOSTNAME=$(hostname)
SHORT_HOSTNAME="${FULL_HOSTNAME%%.*}"

# Define the directory where hostname-specific scripts are stored
RESTIC_SCRIPTS_DIR="${HOME}/bin/restic"

# Construct the full path to the hostname-specific script
HOST_SPECIFIC_SCRIPT="${RESTIC_SCRIPTS_DIR}/${SHORT_HOSTNAME}"
if [[ ! -x "${HOST_SPECIFIC_SCRIPT}" && -x "${RESTIC_SCRIPTS_DIR}/${FULL_HOSTNAME}" ]]; then
  HOST_SPECIFIC_SCRIPT="${RESTIC_SCRIPTS_DIR}/${FULL_HOSTNAME}"
fi

# Check if the script exists and is executable
if [[ -f "${HOST_SPECIFIC_SCRIPT}" && -x "${HOST_SPECIFIC_SCRIPT}" ]]; then
  echo "Executing restic script for hostname: $(basename "${HOST_SPECIFIC_SCRIPT}")"
  exec "${HOST_SPECIFIC_SCRIPT}" "$@"
else
  echo "Error: No executable restic script found for hostname '${SHORT_HOSTNAME}' (or '${FULL_HOSTNAME}') in '${RESTIC_SCRIPTS_DIR}'." >&2
  echo "Please create an executable script at '${RESTIC_SCRIPTS_DIR}/${SHORT_HOSTNAME}' if you want to use this functionality." >&2
  exit 1
fi
