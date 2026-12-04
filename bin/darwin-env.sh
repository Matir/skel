#!/bin/sh

set -o nounset

if [ ! -f "${HOME}/.shenv" ] || [ ! -x "/bin/launchctl" ]; then
  exit 0
fi

OLD_UMASK=$(umask)
umask 077
PRE_FILE=$(mktemp "${TMPDIR:-/tmp}/darwin-env.XXXXXX") || exit 1
umask "${OLD_UMASK}"
trap 'rm -f -- "${PRE_FILE}"' EXIT INT TERM

is_valid_export_var() {
  case "$1" in
    ""|_|[0-9]*|*[!a-zA-Z0-9_]*)
      return 1
      ;;
    PWD|OLDPWD|SHLVL|TMPDIR|SSH_AUTH_SOCK|SSH_AGENT_PID|TERM|TERM_PROGRAM|TERM_PROGRAM_VERSION|SHELL|PPID|UID|EUID|IFS|OPTIND|LINENO|RANDOM|SECONDS|HISTCMD|SECURITYSESSIONID|LaunchInstanceID|Apple_PubSub_Socket_Render|XPC_*|__CF*|PRE_FILE|OLD_UMASK|VAR|val|sum)
      return 1
      ;;
  esac
  return 0
}

list_exported_vars() {
  export -p | sed -n \
    -e 's/^export \([a-zA-Z_][a-zA-Z0-9_]*\)=.*/\1/p' \
    -e 's/^declare -x \([a-zA-Z_][a-zA-Z0-9_]*\)=.*/\1/p'
}

for VAR in $(list_exported_vars); do
  is_valid_export_var "${VAR}" || continue
  val=""
  eval "val=\${${VAR}-}"
  sum=$(printf '%s' "${val}" | cksum)
  printf '%s %s\n' "${VAR}" "${sum}" >> "${PRE_FILE}"
done

# shellcheck disable=SC1091
. "${HOME}/.shenv"

for VAR in $(list_exported_vars); do
  is_valid_export_var "${VAR}" || continue
  val=""
  eval "val=\${${VAR}-}"
  sum=$(printf '%s' "${val}" | cksum)
  if ! grep -Fxq -- "${VAR} ${sum}" "${PRE_FILE}"; then
    /bin/launchctl setenv "${VAR}" "${val}"
  fi
done
