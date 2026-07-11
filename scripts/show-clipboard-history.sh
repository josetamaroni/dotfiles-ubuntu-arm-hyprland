#!/usr/bin/env bash
set -euo pipefail

for command in cliphist fuzzel wl-copy; do
    command -v "${command}" >/dev/null 2>&1 || { printf 'Missing command: %s\n' "${command}" >&2; exit 1; }
done
export XDG_CACHE_HOME="${CLIPHIST_CACHE_HOME:-${XDG_CACHE_HOME:-${HOME}/.cache}/hyprland-dotfiles}"

selection="$(cliphist list | fuzzel --dmenu --prompt='Clipboard  ' --placeholder='Type to filter…' --lines=16 --width=72)" || exit 0
[[ -n "${selection}" ]] || exit 0
printf '%s\n' "${selection}" | cliphist decode | wl-copy
