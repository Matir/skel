#!/usr/bin/env bash

# shellcheck disable=SC2155,SC2223

if [ -z "${BASH_VERSION:-}" ]; then
  echo "Error: install.sh must be run with bash." >&2
  exit 1
fi

set -o nounset
set -o errexit
set -o pipefail

ORIG_ARGS=()
if [[ $# -gt 0 ]]; then
  ORIG_ARGS=("$@")
fi

if [[ -z "${HOME:-}" ]]; then
  unset HOME
  HOME="$(cd ~ && pwd)"
fi
export HOME
LOCAL_BIN="${HOME}/.local/bin"
STARSHIP_INSTALL_HASH="52c64f14a558034ebeb1907ea9364e802b32474576fd3e68265f73bc33cc8fbb"

# 1. Get the raw script path
TARGET="${BASH_SOURCE[0]}"

# 2. Loop to resolve symlinks completely
SYMLINK_DEPTH=0
while [ -L "$TARGET" ]; do
  SYMLINK_DEPTH=$((SYMLINK_DEPTH + 1))
  if [[ "${SYMLINK_DEPTH}" -gt 40 ]]; then
    echo "Error: Too many levels of symbolic links resolving ${BASH_SOURCE[0]}" >&2
    exit 1
  fi
  DIR=$(cd -P "$(dirname -- "$TARGET")" &>/dev/null && pwd)
  TARGET=$(readlink "$TARGET")
  # If $TARGET is a relative symlink, resolve it relative to the symlink's directory
  [[ $TARGET != /* ]] && TARGET="$DIR/$TARGET"
done

# 3. Get the final absolute directory
SCRIPT_DIR="$(cd -P "$(dirname -- "$TARGET")" &>/dev/null && pwd)"

have_command() {
  command -v "${1}" >/dev/null 2>&1
}

raw_sha256sum() {
  local file="${1}"
  if [[ -z "${file}" ]]; then
    echo "Error: No file specified" >&2
    return 1
  fi
  if [[ ! -f "${file}" ]]; then
    echo "Error: File not found: ${file}" >&2
    return 1
  fi

  if have_command sha256sum ; then
    sha256sum "${file}" | awk '{print $1}'
  elif have_command shasum ; then
    shasum -a 256 "${file}" | awk '{print $1}'
  else
    echo "Error: Neither sha256sum nor shasum is available" >&2
    return 1
  fi
}

has_tty() {
  ( : <>/dev/tty ) 2>/dev/null
}

sudo_group() {
  if [[ "$(id -u)" -eq 0 ]] ; then
    return 0
  fi
  if ! have_command sudo ; then
    return 1
  fi
  if sudo -n true 2>/dev/null ; then
    return 0
  fi
  has_tty && grep -Eq '(^|[[:space:]])(sudo|wheel|admin)([[:space:]]|$)' <<< "$(id -Gn)"
}

maybe_sudo() {
  if [[ "$(id -u)" -eq 0 ]] ; then
    "$@"
    return
  fi
  if ! have_command sudo ; then
    return 1
  fi
  if has_tty ; then
    sudo "$@"
  else
    sudo -n "$@"
  fi
}

link_directory_contents() {
  local SRCDIR="${1}"
  local DESTDIR="${2}"
  local PREFIX="${3}"
  local file

  # shellcheck disable=SC2086
  find "${SRCDIR}" \( -name .git -o \
                    -name install.sh -o \
                    -name README.md -o \
                    -name .gitignore \) \
      -prune -o \( -type f -o -type l \) -print | \
    while IFS= read -r file ; do
      local TARGET="${DESTDIR}/${PREFIX}${file#"${SRCDIR}"/}"
      if [[ -d "${TARGET}" && ! -L "${TARGET}" ]]; then
        echo "Warning: Target ${TARGET} is an existing directory; skipping ${file}." >&2
        continue
      fi
      mkdir -p "$(dirname "${TARGET}")"
      ln -s -f -n "${file}" "${TARGET}"
    done
}

install_gpg_keys() {
  have_command gpg || \
    return 0
  local key gpg_err
  for key in "${BASEDIR}"/keys/gpg/* ; do
    [[ -f "${key}" ]] || continue
    if ! gpg_err="$(gpg --import < "${key}" 2>&1 >/dev/null)" ; then
      echo "Warning: Failed to import GPG key ${key}: ${gpg_err}" >&2
    fi
  done
}

install_known_hosts() {
  verbose 'Installing known hosts...'
  local skel_hosts="${BASEDIR}/keys/known_hosts"
  local user_hosts="${HOME}/.ssh/known_hosts"
  local merge_script="${BASEDIR}/skeltools/merge_known_hosts"

  if [[ ! -f "${skel_hosts}" ]]; then
    return 0
  fi

  if [[ ! -d "${HOME}/.ssh" ]]; then
    mkdir -p "${HOME}/.ssh"
    chmod 0700 "${HOME}/.ssh"
  fi

  if [[ -f "${user_hosts}" ]]; then
    # User has an existing known_hosts file, merge is required.
    local tmpf
    local rc=0
    tmpf="$(mktemp "${HOME}/.ssh/.known_hosts.XXXXXX")"
    if [[ -x "${merge_script}" ]]; then
      # Use the robust awk script for merging.
      verbose "Merging known_hosts with authoritative script..."
      if "${merge_script}" "${skel_hosts}" "${user_hosts}" > "$tmpf"; then
        chmod 0600 "$tmpf"
        mv -f "$tmpf" "${user_hosts}" || rc=$?
      else
        echo "Warning: ${merge_script} failed; leaving ${user_hosts} unchanged." >&2
      fi
    else
      # Fallback to the old, less robust method if the script is missing.
      verbose "Warning: ${merge_script} not found or not executable. Using simple sort."
      if sort -u "${skel_hosts}" "${user_hosts}" > "$tmpf"; then
        chmod 0600 "$tmpf"
        mv -f "$tmpf" "${user_hosts}" || rc=$?
      else
        echo "Warning: Failed to merge ${user_hosts}; leaving unchanged." >&2
      fi
    fi
    rm -f "$tmpf"
    return "${rc}"
  else
    # User does not have a known_hosts file, just copy the new one.
    install -m 0600 "${skel_hosts}" "${user_hosts}"
  fi
}

install_keys() {
  if [[ -x "${BASEDIR}/bin/update-authorized-keys" ]]; then
    verbose 'Installing SSH keys via update-authorized-keys...'
    "${BASEDIR}/bin/update-authorized-keys" <<< "y"
  fi
  install_gpg_keys
  install_known_hosts
}

read_saved_prefs() {
  local pref_file="${BASEDIR:-${SCRIPT_DIR}}/.installed-prefs"
  if [[ -f "${pref_file}" ]] ; then
    verbose "Loading saved skel preferences from ${pref_file}"
    # source is a bashism
    # shellcheck disable=SC1090
    . "${pref_file}"
  fi
}

save_prefs() {
  [[ "$SAVE" = 1 ]] || return 0
  local pref_file="${BASEDIR}/.installed-prefs"
  {
    printf 'BASEDIR=%q\n' "${BASEDIR}"
    printf 'MINIMAL=%q\n' "${MINIMAL}"
    printf 'INSTALL_KEYS=%q\n' "${INSTALL_KEYS}"
    printf 'VERBOSE=%q\n' "${VERBOSE}"
  } >| "$pref_file"
}

cleanup() {
  if [[ -x "${BASEDIR}/bin/prune-broken-symlinks.sh" ]]; then
    if [[ -d "${HOME}/.zshrc.d" ]]; then
      "${BASEDIR}/bin/prune-broken-symlinks.sh" -y "${HOME}/.zshrc.d"
    fi
    if [[ -d "${HOME}/bin" ]]; then
      "${BASEDIR}/bin/prune-broken-symlinks.sh" -y "${HOME}/bin"
    fi
  fi
}

verbose() {
  [[ "${VERBOSE:-0}" = 1 ]] && echo "$@" >&2 || return 0
}

# Operations

install_dotfiles() {
  if [[ ! -d "${HOME}/.ssh" ]]; then
    mkdir -p "${HOME}/.ssh"
    chmod 0700 "${HOME}/.ssh"
  fi
  if [[ ! -d "${HOME}/.gnupg" ]]; then
    mkdir -p "${HOME}/.gnupg"
    chmod 0700 "${HOME}/.gnupg"
  fi
  link_directory_contents "${BASEDIR}/dotfiles" "${HOME}" "."
  if [[ -d "${BASEDIR}/local_dotfiles" ]] ; then
    link_directory_contents "${BASEDIR}/local_dotfiles" "${HOME}" "."
  fi
  if [[ -d "${BASEDIR}/dotfile_overlays" ]] ; then
    local dotfiledir
    for dotfiledir in "${BASEDIR}/dotfile_overlays/"* ; do
      if [[ -d "${dotfiledir}" ]] ; then
        link_directory_contents "${dotfiledir}" "${HOME}" "."
      fi
    done
  fi
}

install_starship() {
  if have_command starship || [[ -x "${LOCAL_BIN}/starship" ]] ; then return 0 ; fi

  if have_command brew ; then
    verbose "Attempting to install Starship via Homebrew..."
    if brew install starship ; then
      return 0
    fi
    echo "brew install starship failed, trying other methods..." >&2
  fi

  if have_command apt-get && sudo_group ; then
    if maybe_sudo apt-get install -qy starship ; then
      return 0
    fi
    echo "apt-get install starship failed, installing locally" >&2
  fi
  local tmpd
  tmpd="$(mktemp -d "${TMPDIR:-/tmp}/starship.XXXXXX")" || return 1

  local install_path="${tmpd}/install.sh"
  if have_command curl ; then
    if ! curl -fsSL --show-error -o "${install_path}" https://starship.rs/install.sh; then
      echo "Failed to download starship installer!" >&2
      rm -rf "${tmpd}"
      return 1
    fi
  elif have_command wget ; then
    if ! wget -q -O "${install_path}" --https-only https://starship.rs/install.sh; then
      echo "Failed to download starship installer!" >&2
      rm -rf "${tmpd}"
      return 1
    fi
  else
    echo "No curl or wget available!!" >&2
    rm -rf "${tmpd}"
    return 1
  fi
  local dl_hash
  if ! dl_hash="$(raw_sha256sum "${install_path}")"; then
    rm -rf "${tmpd}"
    return 1
  fi
  if [[ "$dl_hash" != "${STARSHIP_INSTALL_HASH}" ]] ; then
    echo "Hash check failed!!" >&2
    echo "Expected: ${STARSHIP_INSTALL_HASH}, got ${dl_hash} on ${install_path}" >&2
    rm -rf "${tmpd}"
    # Return 2 on hash mismatch so caller treats it as fatal.
    return 2
  fi
  if sudo_group ; then
    if maybe_sudo sh "${install_path}" -y ; then
      rm -rf "${tmpd}"
      return 0
    fi
    echo "root installation failed, falling back to user-local" >&2
  fi
  if ! sh "${install_path}" -y -b "${LOCAL_BIN}"; then
    rm -rf "${tmpd}"
    return 1
  fi
  rm -rf "${tmpd}"
}

install_main() {
  if [[ -z "${SKEL_REEXECED:-}" ]] && [[ -e "${BASEDIR}/.git" ]] && have_command git ; then
    local git_status
    if ! git_status="$(git -C "${BASEDIR}" status --porcelain)"; then
      echo "Skipping self-update: unable to check repository status." >&2
    elif [[ -z "${git_status}" ]]; then
      local old_head new_head
      old_head="$(git -C "${BASEDIR}" rev-parse HEAD 2>/dev/null || true)"
      git -C "${BASEDIR}" pull --ff-only || true
      new_head="$(git -C "${BASEDIR}" rev-parse HEAD 2>/dev/null || true)"
      if [[ -n "${old_head}" && -n "${new_head}" && "${old_head}" != "${new_head}" ]] \
         && ! git -C "${BASEDIR}" diff --quiet "${old_head}" "${new_head}" -- install.sh; then
        echo "install.sh was updated; re-executing..." >&2
        SKEL_REEXECED=1 exec "${BASH:-bash}" "${BASEDIR}/install.sh" ${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}
      fi
    else
      echo "Skipping self-update: repository has local changes." >&2
    fi
  fi
  # Update dotfile overlays before linking so updated overlays are included.
  if [[ "$MINIMAL" != 1 ]] && [[ -d "${BASEDIR}/dotfile_overlays" ]] && have_command git ; then
    local dotfiledir
    for dotfiledir in "${BASEDIR}/dotfile_overlays/"* ; do
      if [[ -e "${dotfiledir}/.git" ]] ; then
        git -C "${dotfiledir}" pull --ff-only || true
      fi
    done
  fi

  install_dotfiles
  link_directory_contents "${BASEDIR}/bin" "${HOME}/bin" ""

  if [[ "$MINIMAL" != 1 ]]; then
    mkdir -p "${LOCAL_BIN}"
    local starship_rc=0
    install_starship || starship_rc=$?
    if [[ "${starship_rc}" -eq 2 ]]; then
      return 1
    elif [[ "${starship_rc}" -ne 0 ]]; then
      echo "Warning: Starship installation failed; continuing." >&2
    fi

    # Install vim-plug if not already present
    local VIM_PLUG_URL="https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim"
    local VIM_AUTOLOAD_DIR="${HOME}/.vim/autoload"
    local VIM_PLUG_FILE="${VIM_AUTOLOAD_DIR}/plug.vim"

    if [[ ! -f "${VIM_PLUG_FILE}" ]]; then
      verbose "Installing vim-plug..."
      mkdir -p "${VIM_AUTOLOAD_DIR}"
      if have_command curl; then
        curl -fsLo "${VIM_PLUG_FILE}" --create-dirs "${VIM_PLUG_URL}" || \
          echo "Warning: Failed to install vim-plug; continuing." >&2
      else
        echo "Error: curl not found. Cannot install vim-plug." >&2
      fi
    fi

    # Install TPM (Tmux Plugin Manager) if not already present
    local TPM_DIR="${HOME}/.tmux/plugins/tpm"
    local TPM_REPO="https://github.com/tmux-plugins/tpm"

    if [[ ! -d "${TPM_DIR}" ]]; then
      verbose "Installing TPM (Tmux Plugin Manager)..."
      if have_command git; then
        git clone --depth 1 "${TPM_REPO}" "${TPM_DIR}" || \
          echo "Warning: Failed to install TPM; continuing." >&2
      else
        echo "Error: git not found. Cannot install TPM." >&2
      fi
    fi

    # macOS specific Homebrew bundle installation
    if [[ "$(uname)" == "Darwin" ]] && have_command brew && [[ -f "${BASEDIR}/Brewfile" ]]; then
      verbose "Checking Homebrew bundle..."
      brew bundle install --file="${BASEDIR}/Brewfile" || \
        echo "Warning: brew bundle install failed; continuing." >&2
    fi
  fi

  [[ "$INSTALL_KEYS" = 1 ]] && install_keys
  save_prefs
  cleanup
}


# Preserve environment variables explicitly passed by the caller so saved
# preferences do not overwrite them.
_ENV_BASEDIR="${BASEDIR:-}"
_ENV_MINIMAL="${MINIMAL:-}"
_ENV_INSTALL_KEYS="${INSTALL_KEYS:-}"
_ENV_VERBOSE="${VERBOSE:-}"

# Setup variables
read_saved_prefs

if [[ -n "${_ENV_BASEDIR}" ]]; then BASEDIR="${_ENV_BASEDIR}"; fi
if [[ -n "${_ENV_MINIMAL}" ]]; then MINIMAL="${_ENV_MINIMAL}"; fi
if [[ -n "${_ENV_INSTALL_KEYS}" ]]; then INSTALL_KEYS="${_ENV_INSTALL_KEYS}"; fi
if [[ -n "${_ENV_VERBOSE}" ]]; then VERBOSE="${_ENV_VERBOSE}"; fi

# Defaults if not passed in or saved.
# TODO: use flags instead of environment variables.
: ${BASEDIR:=${SCRIPT_DIR}}
: ${MINIMAL:=0}
: ${INSTALL_KEYS:=1}
: ${VERBOSE:=0}
: ${SAVE:=1}

# Check prerequisites
if [[ ! -d "$BASEDIR" ]] ; then
  echo "Please install to $BASEDIR!" 1>&2
  exit 1
fi

OPERATION=${1:-install}

case $OPERATION in
  install)
    install_main
    ;;
  dotfiles)
    install_dotfiles
    ;;
  *)
    echo "Unknown operation $OPERATION." >&2
    exit 1
    ;;
esac

echo "OK"
