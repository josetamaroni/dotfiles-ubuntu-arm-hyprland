#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT
mkdir -p "${SANDBOX}/bin" "${SANDBOX}/home"

cat >"${SANDBOX}/bin/wpctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${WPCTL_LOG}"
case "${1:-}" in
  get-volume)
    if [[ "${WPCTL_MUTED:-}" == 1 ]]; then printf 'Volume: 0.42 [MUTED]\n'; else printf 'Volume: 0.42\n'; fi
    ;;
esac
EOF
cat >"${SANDBOX}/bin/brightnessctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${BRIGHTNESS_LOG}"
if [[ "$*" == *'info'* ]]; then
  [[ "${NO_BACKLIGHT:-}" != 1 ]] || exit 1
  printf 'display,backlight,50,50%%,100\n'
fi
EOF
cat >"${SANDBOX}/bin/notify-send" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${NOTIFY_LOG}"
EOF
cat >"${SANDBOX}/bin/awk" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${LC_ALL:-}" >>"${AWK_LOCALE_LOG}"
exec /usr/bin/awk "$@"
EOF
chmod +x "${SANDBOX}/bin/"*

assert_usage_error() {
    local output status
    if output="$("${ROOT}/scripts/apply-osd-controls.sh" "$@" 2>&1)"; then
        printf 'Expected argument rejection: %s\n' "$*" >&2
        exit 1
    else
        status=$?
    fi
    [[ "${status}" -eq 2 ]]
    grep -Fqx 'Usage: apply-osd-controls.sh [--dry-run]' <<<"${output}"
}

assert_usage_error --unknown
assert_usage_error --dry-run extra

PATH="${SANDBOX}/bin:/usr/bin:/bin" OSD_TARGET_DIR="${SANDBOX}/home/.local/bin" \
    "${ROOT}/scripts/apply-osd-controls.sh" --dry-run >/dev/null
PATH="${SANDBOX}/bin:/usr/bin:/bin" OSD_TARGET_DIR="${SANDBOX}/home/.local/bin" \
    "${ROOT}/scripts/apply-osd-controls.sh" >/dev/null
[[ -x "${SANDBOX}/home/.local/bin/volume-osd" ]]
[[ -x "${SANDBOX}/home/.local/bin/brightness-osd" ]]

WPCTL_LOG="${SANDBOX}/wpctl" NOTIFY_LOG="${SANDBOX}/notify" AWK_LOCALE_LOG="${SANDBOX}/awk-locale" \
    LC_NUMERIC=es_ES.UTF-8 PATH="${SANDBOX}/bin:/usr/bin:/bin" \
    "${ROOT}/scripts/volume-osd.sh" up
grep -Fq 'set-volume --limit 1.0 @DEFAULT_AUDIO_SINK@ 5%+' "${SANDBOX}/wpctl"
grep -Fq -- '--replace-id=91001' "${SANDBOX}/notify"
grep -Fq '42%' "${SANDBOX}/notify"
grep -Fqx 'C' "${SANDBOX}/awk-locale"

: >"${SANDBOX}/notify"
WPCTL_MUTED=1 WPCTL_LOG="${SANDBOX}/wpctl" NOTIFY_LOG="${SANDBOX}/notify" AWK_LOCALE_LOG="${SANDBOX}/awk-locale" \
    PATH="${SANDBOX}/bin:/usr/bin:/bin" \
    "${ROOT}/scripts/volume-osd.sh" mute
grep -Fq 'Volume muted' "${SANDBOX}/notify"

: >"${SANDBOX}/notify"
BRIGHTNESS_LOG="${SANDBOX}/brightness" NOTIFY_LOG="${SANDBOX}/notify" PATH="${SANDBOX}/bin:/usr/bin:/bin" \
    "${ROOT}/scripts/brightness-osd.sh" down
grep -Fq -- '--class=backlight set 5%-' "${SANDBOX}/brightness"
grep -Fq -- '--replace-id=91002' "${SANDBOX}/notify"
grep -Fq '50%' "${SANDBOX}/notify"

# An absent UTM backlight is reported and never attempts a set operation.
: >"${SANDBOX}/brightness"
if NO_BACKLIGHT=1 BRIGHTNESS_LOG="${SANDBOX}/brightness" NOTIFY_LOG="${SANDBOX}/notify" \
    PATH="${SANDBOX}/bin:/usr/bin:/bin" "${ROOT}/scripts/brightness-osd.sh" up 2>/dev/null; then
    printf 'Expected unavailable backlight failure\n' >&2; exit 1
fi
! grep -Fq ' set ' "${SANDBOX}/brightness"
grep -Fq 'Brightness unavailable' "${SANDBOX}/notify"

for description in 'Increase volume' 'Decrease volume' 'Toggle audio mute' \
    'Increase display brightness' 'Decrease display brightness'; do
    grep -Fq "${description}" "${ROOT}/hypr/hyprland.conf"
done
printf 'PASS: OSD controls report resulting state and handle unavailable backlights safely\n'
