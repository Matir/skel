#!/bin/sh

set -eu

NAME=$(basename -- "$0")
export NAME
unset GEM_PATH

for BASE in "${MSF_BASE:-}" "/opt/metasploit-framework" "/usr/share/metasploit-framework"; do
  [ -n "${BASE}" ] || continue
  if [ -x "${BASE}/bin/${NAME}" ] ; then
    exec "${BASE}/bin/${NAME}" "$@"
  fi
  if [ -f "${BASE}/embedded/framework/tools/exploit/${NAME}.rb" ] && [ -x "${BASE}/embedded/bin/ruby" ]; then
    exec "${BASE}/embedded/bin/ruby" \
      "${BASE}/embedded/framework/tools/exploit/${NAME}.rb" "$@"
  fi
  if [ -f "${BASE}/tools/exploit/${NAME}.rb" ]; then
    if [ -x "${BASE}/tools/exploit/${NAME}.rb" ]; then
      exec "${BASE}/tools/exploit/${NAME}.rb" "$@"
    else
      exec ruby "${BASE}/tools/exploit/${NAME}.rb" "$@"
    fi
  fi
done

echo "Error: Couldn't find Metasploit script '${NAME}'." >&2
exit 1
