#!/usr/bin/env bash

set -ueo pipefail
shopt -s extglob

# get libraries
if [[ -f "${HOME}/.local/lib/bash/tui.sh" ]]; then
  . "${HOME}/.local/lib/bash/tui.sh"
else
  echo "Error: ${HOME}/.local/lib/bash/tui.sh not found!" >&2
  exit 1
fi

COMMANDS=(
  gctx
  kctx
)

_make_extglob() {
  local IFS='|'
  echo "@($*)"
}

CMD_PATTERN=$(_make_extglob "${COMMANDS[@]}")

usage() {
  echo "Available Subcommands:"
  printf "  - %-10s\n" "${COMMANDS[@]}"
  exit 1
}

_gctx_set() {
  local cname="${1:-}"
  if [[ -z "${cname}" ]]; then
    echo "Usage: gctx activate <name>" >&2
    return 1
  fi
  gcloud config configurations activate "${cname}" </dev/null
}

_gctx_choose() {
  local raw_output
  raw_output=$(gcloud config configurations list \
    --format='value(is_active, name, format("{} (as {})", properties.core.project, properties.core.account))')

  local lines=()
  local default=''
  local maxnamelen=0
  local active name description
  while IFS=$'\t' read -r active name description ; do
    [[ -z "${name}" ]] && continue
    if (( ${#name} > maxnamelen )); then
      maxnamelen=${#name}
    fi
    if [[ "$active" == "True" ]] ; then
      default="${name}"
    fi
    lines+=("${name}" "${description}")
  done <<< "${raw_output}"

  if [[ ${#lines[@]} -eq 0 ]]; then
    echo "No gcloud configurations found." >&2
    return 1
  fi

  local choice
  if choice=$(printf "%-${maxnamelen}s %s\n" "${lines[@]}" | select_entry "gcloud config" "$default") ; then
    _gctx_set "$(echo "${choice}" | awk '{print $1}')"
  else
    echo "No option selected, leaving unchanged."
  fi
  return 0
}

_gctx_new() {
  local cname="${1:-}"
  if test -z "${cname}" ; then
    echo "Usage: gctx new <new name>" >&2
    return 1
  fi
  gcloud config configurations create "${cname}"
}

_gctx_name() {
  gcloud info --format='value(config.active_config_name)'
}

_gctx_clone() {
  local new_name="${1:-}"
  if [[ -z "${new_name}" ]]; then
    echo "Usage: gctx clone <new name>" >&2
    return 1
  fi

  # save old config
  local raw_config
  raw_config=$(gcloud config configurations describe "$(_gctx_name)" \
    --format='multi(properties:format="flattened[separator=\" \"]")')

  local oldconfig=()
  local line
  while IFS= read -r line ; do
    [[ -z "${line}" ]] && continue
    oldconfig+=("$line")
  done <<< "${raw_config}"

  # create new
  _gctx_new "${new_name}"

  # set config
  if [[ ${#oldconfig[@]} -gt 0 ]]; then
    for line in "${oldconfig[@]}" ; do
      [[ "${line}" == *" "* ]] || continue
      local keyname="${line%% *}"
      local keypath="${keyname//\.//}"
      local value="${line#* }"
      gcloud config set "${keypath}" "${value}"
    done
  fi
  return 0
}

gctx() {
  local subcmd="${1:-}"
  shift || true
  case "${subcmd}" in
    clone)
      _gctx_clone "$@"
      return
      ;;
    new)
      _gctx_new "$@"
      return
      ;;
    show)
      gcloud config configurations list --filter="is_active=True" \
        --format='table(name, properties.core.account, properties.core.project, properties.compute.zone:label=COMPUTE_DEFAULT_ZONE, properties.compute.region:label=COMPUTE_DEFAULT_REGION)' \
        "$@"
      ;;
    list)
      gcloud config configurations list "$@"
      return
      ;;
    activate)
      _gctx_set "$@"
      return
      ;;
    ""|choose)
      _gctx_choose
      return
      ;;
    *)
      if _gctx_set "${subcmd}" 2>/dev/null ; then
        return 0
      fi
      echo "Usage: gctx [show|list|new|choose|clone|<name>]" >&2
      return 1
      ;;
  esac
}

kctx() {
  echo "Error: kctx is not implemented yet." >&2
  return 1
}

INVOKED_AS=$(basename "$0")
# shellcheck disable=SC2053
if [[ "$INVOKED_AS" == $CMD_PATTERN ]] ; then
  CMD="${INVOKED_AS}"
else
  CMD="${1:-}"
  shift || usage
fi


# shellcheck disable=SC2254
case "${CMD}" in
  ${CMD_PATTERN})
    "${CMD}" "$@"
    ;;
  *)
    usage
    ;;
esac
