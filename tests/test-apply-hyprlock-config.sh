#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly APPLY="${ROOT}/scripts/apply-hyprlock-config.sh"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT

home="${SANDBOX}/home"
config="${home}/.config/hypr/hyprlock.conf"
wallpaper="${home}/wallpaper.png"
mkdir -p -- "$(dirname -- "${config}")"
printf 'previous config\n' >"${config}"
cp -- "${ROOT}/wallpapers/omarchy-inspired-dark.png" "${wallpaper}"

HOME="${home}" WALLPAPER_TARGET="${wallpaper}" "${APPLY}" --dry-run >/dev/null
[[ "$(cat "${config}")" == 'previous config' ]]

HOME="${home}" WALLPAPER_TARGET="${wallpaper}" "${APPLY}" >/dev/null
grep -Fq "path = ${wallpaper}" "${config}"
grep -Fq 'blur_passes = 3' "${config}"
grep -Fq 'text = $TIME' "${config}"
grep -Fq 'Enter password' "${config}"
! grep -Fq '@WALLPAPER_PATH@' "${config}"
backups=("${config}".backup.*)
[[ ${#backups[@]} -eq 1 ]]
grep -q '^previous config$' "${backups[0]}"

HOME="${home}" WALLPAPER_TARGET="${wallpaper}" "${APPLY}" >/dev/null
backups=("${config}".backup.*)
[[ ${#backups[@]} -eq 1 ]]

missing="${SANDBOX}/missing.png"
before="$(sha256sum "${config}")"
if HOME="${home}" WALLPAPER_TARGET="${missing}" "${APPLY}" >/dev/null 2>&1; then
    printf 'Apply unexpectedly accepted a missing wallpaper\n' >&2
    exit 1
fi
[[ "$(sha256sum "${config}")" == "${before}" ]]

printf 'PASS: dry-run is inert; apply renders, backs up, repeats safely, and fails closed\n'
