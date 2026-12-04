#!/bin/sh

set -eu

LOCKTIME="${SCREENSAVER_MIN:-5}"
UID_NUM="$(id -u)"

if ! command -v xss-lock >/dev/null 2>&1 || ! command -v xautolock >/dev/null 2>&1 || ! command -v i3lock >/dev/null 2>&1; then
  echo "Error: xss-lock, xautolock, and i3lock are required." >&2
  exit 1
fi

# Cleanup previously leaked background agents for the current user only
pkill -u "${UID_NUM}" -x xss-lock 2>/dev/null || true
pkill -u "${UID_NUM}" -x xautolock 2>/dev/null || true

# Use -n (--nofork) so xss-lock holds the sleep lock until i3lock finishes locking
xss-lock --transfer-sleep-lock -- i3lock -n -c 000000 &

# Let xss-lock handle suspend locking; guard xautolock against launching a duplicate i3lock
exec xautolock \
  -time "${LOCKTIME}" \
  -locker "sh -c 'pgrep -u \"\$(id -u)\" -x i3lock >/dev/null || exec i3lock -n -c 000000'" \
  -notify 30 \
  -notifier "notify-send -u critical -t 10000 -- 'LOCKING SCREEN IN 30 SECONDS'"
