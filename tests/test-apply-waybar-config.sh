#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly APPLY="${ROOT}/scripts/apply-waybar-config.sh"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT

target="${SANDBOX}/home/.config/waybar"
mkdir -p -- "${target}"
printf 'old config\n' >"${target}/config.jsonc"
printf 'old style\n' >"${target}/style.css"

assert_usage_error() {
    local output status
    if output="$("${APPLY}" "$@" 2>&1)"; then
        printf 'Expected argument rejection: %s\n' "$*" >&2
        exit 1
    else
        status=$?
    fi
    [[ "${status}" -eq 2 ]]
    grep -Fqx 'Usage: apply-waybar-config.sh [--dry-run]' <<<"${output}"
}

assert_usage_error --unknown
assert_usage_error --dry-run extra

dry_output="$(HOME="${SANDBOX}/home" WAYLAND_DISPLAY= "${APPLY}" --dry-run)"
grep -q '^Source:' <<<"${dry_output}"
grep -q '^-old config' <<<"${dry_output}"
grep -q '^old config$' "${target}/config.jsonc"

HOME="${SANDBOX}/home" WAYLAND_DISPLAY= "${APPLY}" >/dev/null
cmp --silent "${ROOT}/waybar/config.jsonc" "${target}/config.jsonc"
cmp --silent "${ROOT}/waybar/style.css" "${target}/style.css"
backup=("${target}"/backup.*)
[[ ${#backup[@]} -eq 1 ]]
grep -q '^old config$' "${backup[0]}/config.jsonc"
grep -q '^old style$' "${backup[0]}/style.css"

fake_bin="${SANDBOX}/bin"
mkdir -p "${fake_bin}"
cat >"${fake_bin}/systemctl" <<'EOF'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >>"${COMMAND_LOG}"
exit 0
EOF
cat >"${fake_bin}/systemd-run" <<'EOF'
#!/usr/bin/env bash
printf 'systemd-run %s\n' "$*" >>"${COMMAND_LOG}"
exit 0
EOF
cat >"${fake_bin}/waybar-test" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat >"${fake_bin}/pkill" <<'EOF'
#!/usr/bin/env bash
printf 'pkill %s\n' "$*" >>"${COMMAND_LOG}"
EOF
cat >"${fake_bin}/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "${fake_bin}"/*
command_log="${SANDBOX}/commands.log"
PATH="${fake_bin}:${PATH}" COMMAND_LOG="${command_log}" HOME="${SANDBOX}/home" \
    WAYLAND_DISPLAY=wayland-test HYPRLAND_INSTANCE_SIGNATURE=hypr-test XDG_RUNTIME_DIR="${SANDBOX}/run" \
    WAYBAR_BIN=waybar-test "${APPLY}" >/dev/null
grep -q '^systemctl --user stop waybar-custom.service$' "${command_log}"
grep -q '^pkill -x waybar$' "${command_log}"
grep -q 'systemd-run --user --unit=waybar-custom --collect --property=Restart=on-failure --property=RestartSec=1 --setenv=WAYLAND_DISPLAY=wayland-test --setenv=HYPRLAND_INSTANCE_SIGNATURE=hypr-test' "${command_log}"
grep -q '^systemctl --user is-active --quiet waybar-custom.service$' "${command_log}"

# Failed service startup must restore both files and the previously active service.
printf 'prior service config\n' >"${target}/config.jsonc"
printf 'prior service style\n' >"${target}/style.css"
printf 'active\n' >"${SANDBOX}/waybar-state"
: >"${command_log}"
cat >"${fake_bin}/systemctl" <<EOF
#!/usr/bin/env bash
printf 'systemctl %s\n' "\$*" >>'${command_log}'
case "\$*" in
    *show-environment*) exit 0 ;;
    *is-active*) [[ "\$(cat '${SANDBOX}/waybar-state')" == active ]] ;;
    *stop*) printf 'inactive\n' >'${SANDBOX}/waybar-state' ;;
esac
EOF
cat >"${fake_bin}/systemd-run" <<EOF
#!/usr/bin/env bash
count_file='${SANDBOX}/waybar-run-count'
count=0; [[ ! -e "\${count_file}" ]] || count="\$(cat "\${count_file}")"
count=\$((count + 1)); printf '%s\n' "\${count}" >"\${count_file}"
[[ "\${count}" -ne 1 ]] || exit 1
printf 'active\n' >'${SANDBOX}/waybar-state'
EOF
chmod +x "${fake_bin}/systemctl" "${fake_bin}/systemd-run"
if PATH="${fake_bin}:${PATH}" COMMAND_LOG="${command_log}" HOME="${SANDBOX}/home" \
    WAYLAND_DISPLAY=wayland-test HYPRLAND_INSTANCE_SIGNATURE=hypr-test \
    XDG_RUNTIME_DIR="${SANDBOX}/run" WAYBAR_BIN=waybar-test "${APPLY}" >/dev/null 2>&1; then
    printf 'Waybar apply unexpectedly succeeded after service startup failure\n' >&2
    exit 1
fi
grep -q '^prior service config$' "${target}/config.jsonc"
grep -q '^prior service style$' "${target}/style.css"
[[ "$(cat "${SANDBOX}/waybar-state")" == active ]]
[[ "$(cat "${SANDBOX}/waybar-run-count")" -eq 2 ]]

# The direct-launch fallback has the same rollback guarantee.
printf 'prior direct config\n' >"${target}/config.jsonc"
printf 'prior direct style\n' >"${target}/style.css"
rm -f -- "${SANDBOX}/direct-waybar-count"
cat >"${fake_bin}/systemctl" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat >"${fake_bin}/pgrep" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == '-x waybar' ]]
EOF
cat >"${fake_bin}/waybar-test" <<EOF
#!/usr/bin/env bash
count_file='${SANDBOX}/direct-waybar-count'
count=0; [[ ! -e "\${count_file}" ]] || count="\$(cat "\${count_file}")"
count=\$((count + 1)); printf '%s\n' "\${count}" >"\${count_file}"
[[ "\${count}" -ne 1 ]] || exit 1
sleep 1
EOF
chmod +x "${fake_bin}/systemctl" "${fake_bin}/pgrep" "${fake_bin}/waybar-test"
if PATH="${fake_bin}:${PATH}" HOME="${SANDBOX}/home" WAYLAND_DISPLAY=wayland-test \
    HYPRLAND_INSTANCE_SIGNATURE=hypr-test WAYBAR_BIN=waybar-test "${APPLY}" >/dev/null 2>&1; then
    printf 'Waybar direct apply unexpectedly succeeded after startup failure\n' >&2
    exit 1
fi
grep -q '^prior direct config$' "${target}/config.jsonc"
grep -q '^prior direct style$' "${target}/style.css"
for _ in {1..20}; do [[ "$(cat "${SANDBOX}/direct-waybar-count" 2>/dev/null || true)" == 2 ]] && break; sleep 0.05; done
[[ "$(cat "${SANDBOX}/direct-waybar-count")" -eq 2 ]]

printf 'PASS: Waybar apply restores prior files and service/direct runtime after startup failure\n'
