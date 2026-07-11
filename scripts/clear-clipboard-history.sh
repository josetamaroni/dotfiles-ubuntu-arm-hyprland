#!/usr/bin/env bash
set -euo pipefail

command -v cliphist >/dev/null 2>&1 || { printf 'Missing command: cliphist\n' >&2; exit 1; }
export XDG_CACHE_HOME="${CLIPHIST_CACHE_HOME:-${XDG_CACHE_HOME:-${HOME}/.cache}/hyprland-dotfiles}"
cliphist wipe
command -v wl-copy >/dev/null 2>&1 && wl-copy --clear || true
command -v notify-send >/dev/null 2>&1 && notify-send 'Clipboard history' 'History cleared' || true
