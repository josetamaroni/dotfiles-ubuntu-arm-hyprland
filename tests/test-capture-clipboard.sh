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

assert_usage_error() {
    local output status
    if output="$("${ROOT}/scripts/apply-capture-clipboard.sh" "$@" 2>&1)"; then
        printf 'Expected argument rejection: %s\n' "$*" >&2
        exit 1
    else
        status=$?
    fi
    [[ "${status}" -eq 2 ]]
    grep -Fqx 'Usage: apply-capture-clipboard.sh [--dry-run]' <<<"${output}"
}

assert_usage_error --unknown
assert_usage_error --dry-run extra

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

# An existing direct watcher remains in place when the managed service is inactive.
mkdir -p "${SANDBOX}/convergence-bin" "${SANDBOX}/convergence-home/.local/bin" \
    "${SANDBOX}/convergence-proc/4242" "${SANDBOX}/convergence-proc/4343"
for command in grim slurp swappy wl-copy wl-paste cliphist fuzzel; do
    ln -s "${SANDBOX}/bin/${command}" "${SANDBOX}/convergence-bin/${command}"
done
cat >"${SANDBOX}/convergence-bin/systemctl" <<'EOF'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >>"${COMMAND_LOG}"
case "$*" in
  *show-environment*) exit 0 ;;
  *is-active*)
    if [[ -n "${SYSTEMCTL_ACTIVE_COUNT:-}" ]]; then
        count=0
        [[ ! -e "${SYSTEMCTL_ACTIVE_COUNT}" ]] || read -r count <"${SYSTEMCTL_ACTIVE_COUNT}"
        count=$((count + 1))
        printf '%s\n' "${count}" >"${SYSTEMCTL_ACTIVE_COUNT}"
        [[ "${count}" -gt 1 ]] && exit 0
    fi
    exit 3
    ;;
  *) exit 0 ;;
esac
EOF
cat >"${SANDBOX}/convergence-bin/systemd-run" <<'EOF'
#!/usr/bin/env bash
printf 'systemd-run %s\n' "$*" >>"${COMMAND_LOG}"
EOF
cat >"${SANDBOX}/convergence-bin/pgrep" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == '-u' && "$2" == "$(id -u)" && "$3" == '-f' && "$4" == '--' && "$5" == 'watch-clipboard-history' ]] || exit 64
printf '4242\n4343\n'
EOF
cat >"${SANDBOX}/convergence-bin/kill" <<'EOF'
#!/usr/bin/env bash
printf 'kill %s\n' "$*" >>"${COMMAND_LOG}"
EOF
chmod +x "${SANDBOX}/convergence-bin/systemctl" "${SANDBOX}/convergence-bin/systemd-run" \
    "${SANDBOX}/convergence-bin/pgrep" "${SANDBOX}/convergence-bin/kill"
printf 'bash\0%s\0' "${SANDBOX}/convergence-home/.local/bin/watch-clipboard-history" \
    >"${SANDBOX}/convergence-proc/4242/cmdline"
printf 'cliphist\0store\0' >"${SANDBOX}/convergence-proc/4343/cmdline"
COMMAND_LOG="${SANDBOX}/convergence-calls" WAYLAND_DISPLAY=wayland-test \
    PATH="${SANDBOX}/convergence-bin:/usr/bin:/bin" HOME="${SANDBOX}/convergence-home" \
    CAPTURE_CLIPBOARD_TARGET_DIR="${SANDBOX}/convergence-home/.local/bin" \
    SWAPPY_CONFIG_TARGET="${SANDBOX}/convergence-home/.config/swappy/config" \
    CLIPHIST_PROCESS_ROOT="${SANDBOX}/convergence-proc" \
    "${ROOT}/scripts/apply-capture-clipboard.sh" >"${SANDBOX}/convergence-output"
grep -Fqx 'Existing direct clipboard watcher remains active.' "${SANDBOX}/convergence-output"
! grep -Fq 'systemd-run' "${SANDBOX}/convergence-calls"
! grep -Fq 'kill ' "${SANDBOX}/convergence-calls"

# A process without the exact installed helper argument does not block service startup.
mkdir -p "${SANDBOX}/unrelated-bin" "${SANDBOX}/unrelated-home/.local/bin" \
    "${SANDBOX}/unrelated-proc/4444"
for command in grim slurp swappy wl-copy wl-paste cliphist fuzzel systemctl systemd-run kill; do
    ln -s "${SANDBOX}/convergence-bin/${command}" "${SANDBOX}/unrelated-bin/${command}"
done
cat >"${SANDBOX}/unrelated-bin/pgrep" <<'EOF'
#!/usr/bin/env bash
printf '4444\n'
EOF
chmod +x "${SANDBOX}/unrelated-bin/pgrep"
printf 'cliphist\0store\0' >"${SANDBOX}/unrelated-proc/4444/cmdline"
COMMAND_LOG="${SANDBOX}/unrelated-calls" WAYLAND_DISPLAY=wayland-test \
    PATH="${SANDBOX}/unrelated-bin:/usr/bin:/bin" HOME="${SANDBOX}/unrelated-home" \
    CAPTURE_CLIPBOARD_TARGET_DIR="${SANDBOX}/unrelated-home/.local/bin" \
    SWAPPY_CONFIG_TARGET="${SANDBOX}/unrelated-home/.config/swappy/config" \
    CLIPHIST_PROCESS_ROOT="${SANDBOX}/unrelated-proc" \
    SYSTEMCTL_ACTIVE_COUNT="${SANDBOX}/unrelated-active-count" \
    "${ROOT}/scripts/apply-capture-clipboard.sh" >/dev/null
grep -Fq 'systemd-run --user --unit=cliphist-custom' "${SANDBOX}/unrelated-calls"

grep -Fq 'Capture region to clipboard' "${ROOT}/hypr/hyprland.conf"
grep -Fq 'Search clipboard history' "${ROOT}/hypr/hyprland.conf"
grep -Fq 'Clear clipboard history' "${ROOT}/hypr/hyprland.conf"
grep -Fqx "exec-once = sh -c 'systemctl --user is-active --quiet cliphist-custom.service || exec \"\$HOME/.local/bin/watch-clipboard-history\"'" "${ROOT}/hypr/hyprland.conf"
printf 'PASS: annotated screenshots and session-scoped clipboard helpers are safe and installable\n'
