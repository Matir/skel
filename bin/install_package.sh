#!/bin/bash

# Attempt to install packages regardless of OS

is_sourced() {
  if [ -n "${ZSH_VERSION:-}" ]; then
    case "${ZSH_EVAL_CONTEXT:-}" in *:file*) return 0 ;; esac
    return 1
  elif [ -n "${BASH_VERSION:-}" ]; then
    [ "${BASH_SOURCE[0]}" != "${0}" ]
    return $?
  else
    case "${0##*/}" in dash|-dash|ksh|-ksh|sh|-sh) return 0 ;; esac
    return 1
  fi
}

# Format is <apt name>:<manager>:<alternate name>
# Use "-" for alternate name if not available
PACKAGE_ALIASES=$(cat <<'EOF'
binfmt-support:brew:-
cryptsetup:brew:-
lvm2:brew:-
EOF
)

package_alias() {
  local manager="$1"
  local package="$2"
  local alias_name
  alias_name=$(printf '%s\n' "$PACKAGE_ALIASES" | \
    awk -F: -v manager="${manager}" -v package="${package}" \
    '$1 == package && $2 == manager { print $3 }' 2>/dev/null)
  printf '%s\n' "${alias_name:-${package}}"
}

install_package() {
  local package="${1:-}"
  if [ -z "$package" ]; then
    echo "Error: Package name required." >&2
    return 1
  fi

  # Check for apt-get
  if command -v apt-get >/dev/null 2>&1; then
    package=$(package_alias apt "${package}")
    if [ "$package" = "-" ] ; then
      echo "Package not available on this platform" >&2
      return 1
    fi
    echo "Installing '$package' using apt-get..."
    sudo apt-get install -y -- "$package"
    return $?
  elif command -v dnf >/dev/null 2>&1; then
    package=$(package_alias dnf "${package}")
    if [ "$package" = "-" ] ; then
      echo "Package not available on this platform" >&2
      return 1
    fi
    echo "Installing '$package' using dnf..."
    sudo dnf install -y -- "$package"
    return $?
  elif command -v yum >/dev/null 2>&1; then
    package=$(package_alias yum "${package}")
    if [ "$package" = "-" ] ; then
      echo "Package not available on this platform" >&2
      return 1
    fi
    echo "Installing '$package' using yum..."
    sudo yum install -y -- "$package"
    return $?
  elif command -v pacman >/dev/null 2>&1; then
    package=$(package_alias pacman "${package}")
    if [ "$package" = "-" ] ; then
      echo "Package not available on this platform" >&2
      return 1
    fi
    echo "Installing '$package' using pacman..."
    sudo pacman -S --needed --noconfirm -- "$package"
    return $?
  # For macOS, assume Homebrew is installed
  elif command -v brew >/dev/null 2>&1; then
    package=$(package_alias brew "${package}")
    if [ "$package" = "-" ] ; then
      echo "Package not available on this platform" >&2
      return 1
    fi
    echo "Installing '$package' using Homebrew..."
    brew install -- "$package"
    return $?
  else
    echo "Error: No suitable package manager found." >&2
    return 1
  fi
}

is_sourced || {
  set -ue

  # Get the package name from the command line argument
  if [ "$#" -eq 0 ]; then
    echo "Usage: $0 <package_name>" >&2
    exit 1
  fi

  package_name="$1"

  # Call the install function
  install_package "$package_name"
}
