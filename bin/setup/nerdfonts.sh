#!/bin/bash

set -ueo pipefail

if ! command -v unzip >/dev/null 2>&1; then
  echo "Error: unzip is required but not found in PATH." >&2
  exit 1
fi

download_file() {
  local url="$1"
  local dest="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL -o "${dest}" "${url}"
  elif command -v wget >/dev/null 2>&1; then
    wget -O "${dest}" "${url}"
  else
    echo "Error: Neither curl nor wget is available." >&2
    exit 1
  fi
}

VER="v3.4.0"

FONTS=(
  "https://github.com/ryanoasis/nerd-fonts/releases/download/${VER}/DejaVuSansMono.zip"
  "https://github.com/ryanoasis/nerd-fonts/releases/download/${VER}/FiraCode.zip"
  "https://github.com/ryanoasis/nerd-fonts/releases/download/${VER}/FiraMono.zip"
  "https://github.com/ryanoasis/nerd-fonts/releases/download/${VER}/Hack.zip"
  "https://github.com/ryanoasis/nerd-fonts/releases/download/${VER}/Inconsolata.zip"
  "https://github.com/ryanoasis/nerd-fonts/releases/download/${VER}/OpenDyslexic.zip"
)

if [ "$(uname)" = "Darwin" ]; then
  FPATH="${HOME}/Library/Fonts"
else
  FPATH="${HOME}/.local/share/fonts/nerdfonts"
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nerdfonts.XXXXXX")"
trap 'rm -rf -- "${TMP_DIR}"' EXIT

mkdir -p "${FPATH}"

for f in "${FONTS[@]}"; do
  BN="$(basename "$f")"
  ARCHIVE="${TMP_DIR}/${BN}"
  EXTRACT_DIR="${TMP_DIR}/${BN%.zip}"
  mkdir -p "${EXTRACT_DIR}"
  download_file "$f" "${ARCHIVE}"
  unzip -qo -d "${EXTRACT_DIR}" "${ARCHIVE}"
  find "${EXTRACT_DIR}" -type f \( -iname '*.ttf' -o -iname '*.otf' \) -exec cp -f -- {} "${FPATH}/" \;
done

if command -v fc-cache >/dev/null 2>&1; then
  fc-cache -v
fi
