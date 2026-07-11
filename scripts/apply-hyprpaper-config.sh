#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
readonly SOURCE_CONFIG="${REPO_ROOT}/hyprpaper/hyprpaper.conf"
readonly SOURCE_WALLPAPER="${REPO_ROOT}/wallpapers/omarchy-inspired-dark.png"
readonly TARGET_CONFIG="${HYPRPAPER_CONFIG_TARGET:-${HOME}/.config/hypr/hyprpaper.conf}"
readonly TARGET_WALLPAPER="${WALLPAPER_TARGET:-${HOME}/.local/share/dotfiles-ubuntu-arm-hyprland/wallpapers/omarchy-inspired-dark.png}"

dry_run=false
[[ "${1:-}" == "--dry-run" ]] && dry_run=true
if [[ $# -gt 1 || ( $# -eq 1 && "${1}" != "--dry-run" ) ]]; then
    printf 'Usage: %s [--dry-run]\n' "${0##*/}" >&2
    exit 2
fi

[[ -s "${SOURCE_CONFIG}" ]] || { printf 'Source config not found: %s\n' "${SOURCE_CONFIG}" >&2; exit 1; }
[[ -s "${SOURCE_WALLPAPER}" ]] || { printf 'Source wallpaper not found: %s\n' "${SOURCE_WALLPAPER}" >&2; exit 1; }
grep -Fq '@WALLPAPER_PATH@' "${SOURCE_CONFIG}" || {
    printf 'Config does not reference the managed wallpaper; nothing was modified.\n' >&2
    exit 1
}

if [[ "${dry_run}" == true ]]; then
    printf 'Wallpaper: %s -> %s\nConfig: %s -> %s\n' "${SOURCE_WALLPAPER}" "${TARGET_WALLPAPER}" "${SOURCE_CONFIG}" "${TARGET_CONFIG}"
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

install_atomic() {
    local source="$1" target="$2" temporary
    mkdir -p -- "$(dirname -- "${target}")"
    temporary="$(mktemp "$(dirname -- "${target}")/.${target##*/}.XXXXXX")"
    cp -- "${source}" "${temporary}"
    chmod --reference="${source}" "${temporary}"
    mv -- "${temporary}" "${target}"
}

render_config() {
    local target="$1" temporary escaped_path
    mkdir -p -- "$(dirname -- "${target}")"
    temporary="$(mktemp "$(dirname -- "${target}")/.${target##*/}.XXXXXX")"
    escaped_path="${TARGET_WALLPAPER//\/\\}"
    escaped_path="${escaped_path//&/\\&}"
    escaped_path="${escaped_path//|/\\|}"
    sed "s|@WALLPAPER_PATH@|${escaped_path}|g" "${SOURCE_CONFIG}" >"${temporary}"
    grep -Fq "${TARGET_WALLPAPER}" "${temporary}" || {
        rm -f -- "${temporary}"
        printf 'Rendered config does not contain the absolute wallpaper path; target was not modified.\n' >&2
        exit 1
    }
    chmod --reference="${SOURCE_CONFIG}" "${temporary}"
    mv -- "${temporary}" "${target}"
}

backup_file "${TARGET_CONFIG}"
if [[ -e "${TARGET_WALLPAPER}" ]] && ! cmp --silent "${SOURCE_WALLPAPER}" "${TARGET_WALLPAPER}"; then
    backup_file "${TARGET_WALLPAPER}"
fi
install_atomic "${SOURCE_WALLPAPER}" "${TARGET_WALLPAPER}"
render_config "${TARGET_CONFIG}"
printf 'Installed: %s\nInstalled: %s\n' "${TARGET_WALLPAPER}" "${TARGET_CONFIG}"
