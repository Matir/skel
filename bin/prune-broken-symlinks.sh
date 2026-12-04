#!/bin/sh

set -eu

usage() {
    cat <<EOF
Usage: $(basename "$0") [-y] [-q] [-h] [TARGET_DIRECTORY]
  -y  Automatically remove broken symlinks without confirmation.
  -q  Quiet mode (suppress non-error output; requires -y).
  -h  Show this help message.
EOF
}

prune_broken_symlinks() {
    ask=1
    quiet=0
    dir="."

    OPTIND=1
    while getopts "yqh" opt; do
        case "$opt" in
            y) ask=0 ;;
            q) quiet=1 ;;
            h) usage; exit 0 ;;
            *) usage >&2; exit 1 ;;
        esac
    done
    shift $((OPTIND - 1))

    if [ "$#" -gt 1 ]; then
        echo "Error: Too many arguments." >&2
        usage >&2
        exit 1
    fi

    if [ "$#" -eq 1 ]; then
        dir="$1"
    fi

    if [ "$quiet" -eq 1 ] && [ "$ask" -eq 1 ]; then
        echo "Error: -q (quiet) requires -y (yes)." >&2
        exit 1
    fi

    if [ ! -d "$dir" ]; then
        echo "Error: Directory '$dir' not found." >&2
        exit 1
    fi

    # Avoid leading '-' being parsed as a find option
    case "$dir" in
        -*) find_dir="./$dir" ;;
        *)  find_dir="$dir" ;;
    esac

    if [ "$ask" -eq 0 ]; then
        # Single-pass deletion without following directory symlinks
        find "$find_dir" -xdev -type l ! -exec test -e {} \; -exec rm -- {} +
        return 0
    fi

    tmpfile=$(mktemp)
    trap 'rm -f -- "$tmpfile"' EXIT INT TERM

    find "$find_dir" -xdev -type l ! -exec test -e {} \; -print > "$tmpfile"
    if [ ! -s "$tmpfile" ]; then
        return 0
    fi

    cat "$tmpfile"
    printf "Delete these broken symlinks? [y/N] "
    if ! read -r reply; then
        echo "Aborted."
        return 0
    fi

    case "$reply" in
        [yY]|[yY][eE][sS])
            while IFS= read -r link; do
                if [ -L "$link" ] && [ ! -e "$link" ]; then
                    rm -- "$link"
                fi
            done < "$tmpfile"
            ;;
        *)
            echo "Aborted."
            return 0
            ;;
    esac
}

prune_broken_symlinks "$@"
