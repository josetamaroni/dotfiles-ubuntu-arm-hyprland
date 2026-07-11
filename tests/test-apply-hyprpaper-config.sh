#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly APPLY="${ROOT}/scripts/apply-hyprpaper-config.sh"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT

home="${SANDBOX}/home"
config="${home}/.config/hypr/hyprpaper.conf"
wallpaper="${home}/.local/share/dotfiles-ubuntu-arm-hyprland/wallpapers/omarchy-inspired-dark.png"
mkdir -p -- "$(dirname -- "${config}")" "$(dirname -- "${wallpaper}")"
printf 'previous config\n' >"${config}"
printf 'previous wallpaper\n' >"${wallpaper}"

HOME="${home}" "${APPLY}" --dry-run >/dev/null
[[ "$(cat "${config}")" == 'previous config' ]]

HOME="${home}" "${APPLY}" >/dev/null
grep -Fq 'wallpaper {' "${config}"
grep -Fq "path = ${wallpaper}" "${config}"
grep -Fq 'fit_mode = cover' "${config}"
if grep -Fq '@WALLPAPER_PATH@' "${config}"; then
    printf 'Template placeholder leaked into installed config\n' >&2
    exit 1
fi
cmp --silent "${ROOT}/wallpapers/omarchy-inspired-dark.png" "${wallpaper}"
config_backups=("${config}".backup.*)
wallpaper_backups=("${wallpaper}".backup.*)
[[ ${#config_backups[@]} -eq 1 && ${#wallpaper_backups[@]} -eq 1 ]]
grep -q '^previous config$' "${config_backups[0]}"
grep -q '^previous wallpaper$' "${wallpaper_backups[0]}"

HOME="${home}" "${APPLY}" >/dev/null
wallpaper_backups=("${wallpaper}".backup.*)
[[ ${#wallpaper_backups[@]} -eq 1 ]]

printf 'PASS: dry-run is inert; apply backs up changed targets and installs idempotently\n'
