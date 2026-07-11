#!/usr/bin/env bash
set -euo pipefail

for command in cliphist wl-paste; do
    command -v "${command}" >/dev/null 2>&1 || { printf 'Missing command: %s\n' "${command}" >&2; exit 1; }
done
export XDG_CACHE_HOME="${CLIPHIST_CACHE_HOME:-${XDG_CACHE_HOME:-${HOME}/.cache}/hyprland-dotfiles}"
mkdir -p -- "${XDG_CACHE_HOME}"

# History is deliberately session-scoped and text-only. Never print clipboard data.
cliphist wipe
cleanup() { cliphist wipe >/dev/null 2>&1 || true; }
trap cleanup EXIT HUP INT TERM
wl-paste --type text --watch cliphist store
