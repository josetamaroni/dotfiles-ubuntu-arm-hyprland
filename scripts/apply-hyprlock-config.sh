#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
readonly SOURCE_CONFIG="${REPO_ROOT}/hyprlock/hyprlock.conf"
readonly DEFAULT_WALLPAPER="${HOME}/.local/share/dotfiles-ubuntu-arm-hyprland/wallpapers/omarchy-inspired-dark.png"
readonly TARGET_CONFIG="${HYPRLOCK_CONFIG_TARGET:-${HOME}/.config/hypr/hyprlock.conf}"
readonly TARGET_WALLPAPER="${WALLPAPER_TARGET:-${DEFAULT_WALLPAPER}}"

dry_run=false
[[ "${1:-}" == "--dry-run" ]] && dry_run=true
if [[ $# -gt 1 || ( $# -eq 1 && "${1}" != "--dry-run" ) ]]; then
    printf 'Usage: %s [--dry-run]\n' "${0##*/}" >&2
    exit 2
fi

[[ -s "${SOURCE_CONFIG}" ]] || { printf 'Source config not found: %s\n' "${SOURCE_CONFIG}" >&2; exit 1; }
[[ -s "${TARGET_WALLPAPER}" ]] || { printf 'Managed wallpaper not found: %s\nNothing was modified.\n' "${TARGET_WALLPAPER}" >&2; exit 1; }
grep -Fq '@WALLPAPER_PATH@' "${SOURCE_CONFIG}" || {
    printf 'Wallpaper placeholder not found; nothing was modified.\n' >&2
    exit 1
}

if [[ "${dry_run}" == true ]]; then
    printf 'Config: %s -> %s\nWallpaper reference: %s\n' "${SOURCE_CONFIG}" "${TARGET_CONFIG}" "${TARGET_WALLPAPER}"
    exit 0
fi

backup_file() {
    local target="$1" backup timestamp counter=0
    [[ -e "${target}" ]] || return 0
    timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
    backup="${target}.backup.${timestamp}"
    while [[ -e "${backup}" ]]; do
        ((counter += 1))
        backup="${target}.backup.${timestamp}.${counter}"
    done
    cp --preserve=mode,timestamps -- "${target}" "${backup}"
    printf 'Backup: %s\n' "${backup}"
}

render_config() {
    local temporary escaped_path
    mkdir -p -- "$(dirname -- "${TARGET_CONFIG}")"
    temporary="$(mktemp "$(dirname -- "${TARGET_CONFIG}")/.${TARGET_CONFIG##*/}.XXXXXX")"
    trap 'rm -f -- "${temporary:-}"' RETURN
    escaped_path="${TARGET_WALLPAPER//\/\\}"
    escaped_path="${escaped_path//&/\\&}"
    escaped_path="${escaped_path//|/\\|}"
    sed "s|@WALLPAPER_PATH@|${escaped_path}|g" "${SOURCE_CONFIG}" >"${temporary}"
    if grep -Fq '@WALLPAPER_PATH@' "${temporary}" || ! grep -Fq "path = ${TARGET_WALLPAPER}" "${temporary}"; then
        printf 'Rendered config is invalid; target was not modified.\n' >&2
        exit 1
    fi
    chmod --reference="${SOURCE_CONFIG}" "${temporary}"
    if [[ -e "${TARGET_CONFIG}" ]] && cmp --silent -- "${temporary}" "${TARGET_CONFIG}"; then
        rm -f -- "${temporary}"
        trap - RETURN
        return 0
    fi
    backup_file "${TARGET_CONFIG}"
    mv -- "${temporary}" "${TARGET_CONFIG}"
    trap - RETURN
}

render_config
printf 'Installed: %s\n' "${TARGET_CONFIG}"
