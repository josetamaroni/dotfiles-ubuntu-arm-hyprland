#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT
mkdir -p "${SANDBOX}/bin" "${SANDBOX}/home"

for command in grim slurp swappy wl-copy wl-paste cliphist fuzzel; do
    cat >"${SANDBOX}/bin/${command}" <<'EOF'
#!/usr/bin/env bash
case "${0##*/}" in
  slurp) [[ -z "${SLURP_CANCEL:-}" ]] && printf '10,20 30x40\n' || exit 1 ;;
  grim) [[ -z "${GRIM_FAIL:-}" ]] || exit 1; printf 'png-data' ;;
  swappy)
    [[ "$*" == '-f -' ]] || exit 42
    payload="$(cat)"
    [[ "${payload}" == 'png-data' ]] || exit 43
    [[ -z "${SWAPPY_CANCEL:-}" ]] || exit 0
    printf '%s' "${payload}-annotated" >"${SWAPPY_COPY_CAPTURE}"
    ;;
  fuzzel) head -n 1 ;;
  cliphist)
    case "${1:-}" in
      list) printf '7\tsecret value\n' ;;
      decode) sed 's/^7[[:space:]]*//' ;;
      wipe) : ;;
      store) cat >/dev/null ;;
    esac ;;
  wl-copy) cat >"${WL_COPY_CAPTURE}" ;;
  wl-paste) exit 0 ;;
esac
EOF
    chmod +x "${SANDBOX}/bin/${command}"
done

WAYLAND_DISPLAY= PATH="${SANDBOX}/bin:${PATH}" CAPTURE_CLIPBOARD_TARGET_DIR="${SANDBOX}/home/.local/bin" \
    SWAPPY_CONFIG_TARGET="${SANDBOX}/home/.config/swappy/config" \
    "${ROOT}/scripts/apply-capture-clipboard.sh" --dry-run >/dev/null
WAYLAND_DISPLAY= PATH="${SANDBOX}/bin:${PATH}" CAPTURE_CLIPBOARD_TARGET_DIR="${SANDBOX}/home/.local/bin" \
    SWAPPY_CONFIG_TARGET="${SANDBOX}/home/.config/swappy/config" \
    "${ROOT}/scripts/apply-capture-clipboard.sh" >/dev/null
for helper in capture-region-to-clipboard show-clipboard-history clear-clipboard-history watch-clipboard-history; do
    [[ -x "${SANDBOX}/home/.local/bin/${helper}" ]]
done
cmp --silent "${ROOT}/swappy/config" "${SANDBOX}/home/.config/swappy/config"

SWAPPY_COPY_CAPTURE="${SANDBOX}/screenshot" PATH="${SANDBOX}/bin:${PATH}" \
    "${ROOT}/scripts/capture-region-to-clipboard.sh"
grep -q 'png-data-annotated' "${SANDBOX}/screenshot"

# Cancelling the picker or editor leaves the clipboard untouched; a Grim failure is not hidden.
rm -f "${SANDBOX}/cancelled"
SLURP_CANCEL=1 SWAPPY_COPY_CAPTURE="${SANDBOX}/cancelled" PATH="${SANDBOX}/bin:${PATH}" \
    "${ROOT}/scripts/capture-region-to-clipboard.sh"
[[ ! -e "${SANDBOX}/cancelled" ]]
SWAPPY_CANCEL=1 SWAPPY_COPY_CAPTURE="${SANDBOX}/cancelled" PATH="${SANDBOX}/bin:${PATH}" \
    "${ROOT}/scripts/capture-region-to-clipboard.sh"
[[ ! -e "${SANDBOX}/cancelled" ]]
if GRIM_FAIL=1 SWAPPY_COPY_CAPTURE="${SANDBOX}/cancelled" PATH="${SANDBOX}/bin:${PATH}" \
    "${ROOT}/scripts/capture-region-to-clipboard.sh" 2>/dev/null; then
    printf 'Expected Grim failure\n' >&2; exit 1
fi
WL_COPY_CAPTURE="${SANDBOX}/history" PATH="${SANDBOX}/bin:${PATH}" \
    "${ROOT}/scripts/show-clipboard-history.sh"
grep -q 'secret value' "${SANDBOX}/history"

# Every history operation must use the isolated managed database.
grep -Fq 'hyprland-dotfiles' "${ROOT}/scripts/watch-clipboard-history.sh"
grep -Fq 'hyprland-dotfiles' "${ROOT}/scripts/show-clipboard-history.sh"
grep -Fq 'hyprland-dotfiles' "${ROOT}/scripts/clear-clipboard-history.sh"

# A failed replacement restores every previous helper and the previous watcher.
mkdir -p "${SANDBOX}/failure-bin" "${SANDBOX}/failure-home/.local/bin"
for command in grim slurp swappy wl-copy wl-paste cliphist fuzzel; do ln -s "${SANDBOX}/bin/${command}" "${SANDBOX}/failure-bin/${command}"; done
cat >"${SANDBOX}/failure-bin/systemctl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *show-environment*|*is-active*) exit 0 ;;
  *) exit 0 ;;
esac
EOF
cat >"${SANDBOX}/failure-bin/systemd-run" <<'EOF'
#!/usr/bin/env bash
count=0
[[ ! -e "${SYSTEMD_RUN_COUNT}" ]] || read -r count <"${SYSTEMD_RUN_COUNT}"
count=$((count + 1)); printf '%s\n' "${count}" >"${SYSTEMD_RUN_COUNT}"
[[ "${count}" -gt 1 ]]
EOF
chmod +x "${SANDBOX}/failure-bin/systemctl" "${SANDBOX}/failure-bin/systemd-run"
for helper in capture-region-to-clipboard show-clipboard-history clear-clipboard-history watch-clipboard-history; do
    printf 'previous-%s\n' "${helper}" >"${SANDBOX}/failure-home/.local/bin/${helper}"
    chmod +x "${SANDBOX}/failure-home/.local/bin/${helper}"
done
if WAYLAND_DISPLAY=wayland-test SYSTEMD_RUN_COUNT="${SANDBOX}/run-count" \
    PATH="${SANDBOX}/failure-bin:/usr/bin:/bin" HOME="${SANDBOX}/failure-home" \
    CAPTURE_CLIPBOARD_TARGET_DIR="${SANDBOX}/failure-home/.local/bin" \
    SWAPPY_CONFIG_TARGET="${SANDBOX}/failure-home/.config/swappy/config" \
    "${ROOT}/scripts/apply-capture-clipboard.sh" >/dev/null 2>&1; then
    printf 'Expected replacement failure\n' >&2; exit 1
fi
for helper in capture-region-to-clipboard show-clipboard-history clear-clipboard-history watch-clipboard-history; do
    grep -Fxq "previous-${helper}" "${SANDBOX}/failure-home/.local/bin/${helper}"
done
[[ "$(cat "${SANDBOX}/run-count")" -eq 2 ]]

[[ ! -e "${SANDBOX}/failure-home/.config/swappy/config" ]]

# An early helper installation failure preserves a pre-existing Swappy config
# byte-for-byte, including its mode and timestamps.
mkdir -p "${SANDBOX}/early-failure-bin" \
    "${SANDBOX}/early-failure-home/.local/bin" \
    "${SANDBOX}/early-failure-home/.config/swappy"
for command in grim slurp swappy wl-copy wl-paste cliphist fuzzel; do
    ln -s "${SANDBOX}/bin/${command}" "${SANDBOX}/early-failure-bin/${command}"
done
cat >"${SANDBOX}/early-failure-bin/install" <<'EOF'
#!/usr/bin/env bash
exit 71
EOF
chmod +x "${SANDBOX}/early-failure-bin/install"
printf 'pre-existing-swappy-config\n' >"${SANDBOX}/early-failure-home/.config/swappy/config"
chmod 0600 "${SANDBOX}/early-failure-home/.config/swappy/config"
touch -t 202401020304.05 "${SANDBOX}/early-failure-home/.config/swappy/config"
before_swappy_hash="$(sha256sum "${SANDBOX}/early-failure-home/.config/swappy/config")"
before_swappy_stat="$(stat -c '%a:%Y' "${SANDBOX}/early-failure-home/.config/swappy/config")"
if WAYLAND_DISPLAY= PATH="${SANDBOX}/early-failure-bin:/usr/bin:/bin" \
    HOME="${SANDBOX}/early-failure-home" \
    CAPTURE_CLIPBOARD_TARGET_DIR="${SANDBOX}/early-failure-home/.local/bin" \
    SWAPPY_CONFIG_TARGET="${SANDBOX}/early-failure-home/.config/swappy/config" \
    "${ROOT}/scripts/apply-capture-clipboard.sh" >/dev/null 2>&1; then
    printf 'Expected early helper installation failure\n' >&2; exit 1
fi
[[ "$(sha256sum "${SANDBOX}/early-failure-home/.config/swappy/config")" == "${before_swappy_hash}" ]]
[[ "$(stat -c '%a:%Y' "${SANDBOX}/early-failure-home/.config/swappy/config")" == "${before_swappy_stat}" ]]

grep -Fq 'Capture region to clipboard' "${ROOT}/hypr/hyprland.conf"
grep -Fq 'Search clipboard history' "${ROOT}/hypr/hyprland.conf"
grep -Fq 'Clear clipboard history' "${ROOT}/hypr/hyprland.conf"
printf 'PASS: annotated screenshots and session-scoped clipboard helpers are safe and installable\n'
