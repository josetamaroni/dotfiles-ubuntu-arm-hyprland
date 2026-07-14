#!/usr/bin/env bash
set -euo pipefail

readonly NOTIFICATION_ID=91001
readonly SINK='@DEFAULT_AUDIO_SINK@'

for command in wpctl notify-send; do
    command -v "${command}" >/dev/null 2>&1 || { printf 'Missing command: %s\n' "${command}" >&2; exit 1; }
done

case "${1:-}" in
    up) wpctl set-volume --limit 1.0 "${SINK}" 5%+ ;;
    down) wpctl set-volume "${SINK}" 5%- ;;
    mute) wpctl set-mute "${SINK}" toggle ;;
    *) printf 'Usage: %s {up|down|mute}\n' "${0##*/}" >&2; exit 2 ;;
esac

state="$(wpctl get-volume "${SINK}")"
volume="$(LC_ALL=C awk '{ printf "%d", ($2 * 100) + 0.5 }' <<<"${state}")"
if [[ "${state}" == *'[MUTED]'* ]]; then
    notify-send --replace-id="${NOTIFICATION_ID}" --app-name='System OSD' \
        --hint=int:value:0 --expire-time=1200 'Volume muted' 'Audio output is muted'
else
    notify-send --replace-id="${NOTIFICATION_ID}" --app-name='System OSD' \
        --hint=int:value:"${volume}" --expire-time=1200 'Volume' "${volume}%"
fi
