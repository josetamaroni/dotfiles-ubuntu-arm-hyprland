#!/usr/bin/env bash
set -euo pipefail

readonly CONFIG="${HYPR_KEYBINDINGS_CONFIG:-${HOME}/.config/hypr/hyprland.conf}"
readonly FUZZEL_BIN="${FUZZEL_BIN:-fuzzel}"

[[ -r "${CONFIG}" ]] || { printf 'Hyprland config is not readable: %s\n' "${CONFIG}" >&2; exit 1; }
command -v "${FUZZEL_BIN}" >/dev/null 2>&1 || { printf 'Fuzzel not found: %s\n' "${FUZZEL_BIN}" >&2; exit 1; }

bindings="$({
    awk -F',' '
        /^[[:space:]]*bindd[[:space:]]*=/ {
            modifiers = $1
            sub(/^[[:space:]]*bindd[[:space:]]*=[[:space:]]*/, "", modifiers)
            key = $2
            description = $3
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", modifiers)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", key)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", description)
            gsub(/\$mainMod/, "Super", modifiers)
            gsub(/[[:space:]]+/, " + ", modifiers)
            printf "%-24s %s\n", modifiers " + " key, description
        }
    ' "${CONFIG}"
} || true)"

[[ -n "${bindings}" ]] || { printf 'No described keybindings found in: %s\n' "${CONFIG}" >&2; exit 1; }

printf '%s\n' "${bindings}" | "${FUZZEL_BIN}" --dmenu --prompt='Keybindings  ' --placeholder='Type to filter…' --lines=16 --width=64 >/dev/null
