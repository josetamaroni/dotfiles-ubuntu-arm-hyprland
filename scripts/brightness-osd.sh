#!/usr/bin/env bash
set -euo pipefail

readonly NOTIFICATION_ID=91002

for command in brightnessctl notify-send; do
    command -v "${command}" >/dev/null 2>&1 || { printf 'Missing command: %s\n' "${command}" >&2; exit 1; }
done

if ! state="$(brightnessctl --class=backlight --machine-readable info 2>/dev/null)" || [[ -z "${state}" ]]; then
    message='No controllable backlight is exposed by this system.'
    printf 'Brightness unavailable: %s\n' "${message}" >&2
    notify-send --replace-id="${NOTIFICATION_ID}" --app-name='System OSD' \
        --urgency=critical --expire-time=2500 'Brightness unavailable' "${message}"
    exit 1
fi

case "${1:-}" in
    up) brightnessctl --class=backlight set 5%+ >/dev/null ;;
    down) brightnessctl --class=backlight set 5%- >/dev/null ;;
    *) printf 'Usage: %s {up|down}\n' "${0##*/}" >&2; exit 2 ;;
esac

state="$(brightnessctl --class=backlight --machine-readable info)"
percent="$(awk -F, 'NR == 1 { gsub(/%/, "", $4); print $4 }' <<<"${state}")"
[[ "${percent}" =~ ^[0-9]+$ ]] || { printf 'Could not read resulting brightness state.\n' >&2; exit 1; }
notify-send --replace-id="${NOTIFICATION_ID}" --app-name='System OSD' \
    --hint=int:value:"${percent}" --expire-time=1200 'Brightness' "${percent}%"
