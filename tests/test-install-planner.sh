#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly INSTALL="${ROOT}/install.sh"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT

readonly TRUSTED_PATH="/usr/bin:/bin"
readonly FAKE_BIN="${SANDBOX}/bin"
readonly APPLY_DIR="${SANDBOX}/apply-scripts"
readonly LOG_DIR="${SANDBOX}/logs"
readonly EVENT_LOG="${SANDBOX}/events"
readonly STATE_FILE="${SANDBOX}/state/install-state.log"
readonly HOME_DIR="${SANDBOX}/home"
readonly OS_RELEASE="${SANDBOX}/os-release"
mkdir -p -- "${FAKE_BIN}" "${APPLY_DIR}" "${LOG_DIR}" "${HOME_DIR}"

cat >"${FAKE_BIN}/uname" <<'EOF'
#!/usr/bin/env bash
printf 'aarch64\n'
EOF
cat >"${FAKE_BIN}/dpkg" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == '--print-architecture' ]]; then
    printf 'arm64\n'
    exit 0
fi
exit 1
EOF
cat >"${FAKE_BIN}/lsb_release" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    -is) printf 'Ubuntu\n' ;;
    -rs) printf '26.04\n' ;;
    -cs) printf 'resolute\n' ;;
esac
EOF
cat >"${FAKE_BIN}/sudo" <<'EOF'
#!/usr/bin/env bash
command_name=$1
shift
exec "${command_name}" "$@"
EOF
cat >"${FAKE_BIN}/apt-get" <<EOF
#!/usr/bin/env bash
printf 'apt-get %s\n' "\$*" >>'${EVENT_LOG}'
if [[ "\${APT_FAIL_STEP:-}" == "\$1" ]]; then
    exit 1
fi
exit 0
EOF
cat >"${FAKE_BIN}/apply-runner" <<'EOF'
#!/usr/bin/env bash
exec "$@"
EOF
for host_binary in systemctl systemd-run loginctl hyprctl dbus-update-activation-environment waybar mako hypridle cliphist; do
    cat >"${FAKE_BIN}/${host_binary}" <<EOF
#!/usr/bin/env bash
printf '%s\n' '${host_binary}' >>'${LOG_DIR}/unexpected-host-binaries'
exit 99
EOF
done
chmod +x "${FAKE_BIN}"/*

cat >"${OS_RELEASE}" <<'EOF'
ID=ubuntu
VERSION_ID=26.04
VERSION_CODENAME=resolute
EOF

create_apply_script() {
    local name=$1
    cat >"${APPLY_DIR}/${name}" <<EOF
#!/usr/bin/env bash
printf '%s%s\n' '${name}' "\${1:+ \$*}" >>'${EVENT_LOG}'
if [[ "\${FAIL_STEP:-}" == '${name}' ]]; then
    exit 1
fi
exit 0
EOF
    chmod +x "${APPLY_DIR}/${name}"
}

static_steps=(
    apply-launcher-icon-overrides.sh
    apply-fuzzel-config.sh
    apply-hyprpaper-config.sh
    apply-hyprlock-config.sh
    apply-keybindings-viewer.sh
    apply-session-menu.sh
    apply-osd-controls.sh
)
runtime_steps=(
    apply-waybar-config.sh
    apply-mako-config.sh
    apply-hypridle-config.sh
    apply-capture-clipboard.sh
    apply-wayland-portal.sh
    apply-hypr-config.sh
)
for step in "${static_steps[@]}" "${runtime_steps[@]}"; do
    create_apply_script "${step}"
done

run_install() {
    local output=$1 os_release_file=$2
    shift 2
    local -a env_args=(
        env -i
        PATH="${FAKE_BIN}:${TRUSTED_PATH}"
        HOME="${HOME_DIR}"
        BASH_ENV=
        ENV=
        LC_ALL=C
        INSTALL_TEST_MODE=true
        INSTALL_APPLY_SCRIPT_DIR="${APPLY_DIR}"
        INSTALL_APPLY_SCRIPT_RUNNER="${FAKE_BIN}/apply-runner"
        INSTALL_OS_RELEASE_FILE="${os_release_file}"
        INSTALL_UNAME_CMD=uname
        INSTALL_DPKG_CMD=dpkg
        INSTALL_LSB_RELEASE_CMD=lsb_release
        SUDO_BIN=sudo
        APT_GET_BIN=apt-get
        INSTALL_STATE_FILE="${STATE_FILE}"
    )
    [[ -n "${APT_FAIL_STEP:-}" ]] && env_args+=(APT_FAIL_STEP="${APT_FAIL_STEP}")
    [[ -n "${FAIL_STEP:-}" ]] && env_args+=(FAIL_STEP="${FAIL_STEP}")
    "${env_args[@]}" "${INSTALL}" "$@" >"${output}" 2>&1
}

run_install_expect_fail() {
    local output=$1 os_release_file=$2
    shift 2
    set +e
    run_install "${output}" "${os_release_file}" "$@"
    local status=$?
    set -e
    printf '%s' "${status}"
}

assert_exact_events() {
    local log_file=$1
    shift
    local -a expected=("$@")
    local -a actual=()
    mapfile -t actual <"${log_file}"
    [[ ${#actual[@]} -eq ${#expected[@]} ]]
    local index
    for index in "${!expected[@]}"; do
        [[ "${actual[${index}]}" == "${expected[${index}]}" ]]
    done
}

readonly EXPECTED_INSTALL_LINE='apt-get install -y --no-install-recommends hyprland foot waybar fuzzel procps hyprpaper hyprlock hypridle mako-notifier libnotify-bin nautilus sensible-utils playerctl grim slurp swappy wl-clipboard cliphist brightnessctl xdg-desktop-portal xdg-desktop-portal-hyprland xdg-desktop-portal-gtk pipewire wireplumber yaru-theme-icon papirus-icon-theme desktop-file-utils python3 fonts-font-awesome pavucontrol'
readonly EXPECTED_STATIC_EVENTS=(
    'apt-get update'
    "${EXPECTED_INSTALL_LINE}"
    'apply-launcher-icon-overrides.sh'
    'apply-fuzzel-config.sh'
    'apply-hyprpaper-config.sh'
    'apply-hyprlock-config.sh'
    'apply-keybindings-viewer.sh'
    'apply-session-menu.sh'
    'apply-osd-controls.sh'
)
readonly EXPECTED_RUNTIME_EVENTS=(
    'apt-get update'
    "${EXPECTED_INSTALL_LINE}"
    'apply-launcher-icon-overrides.sh'
    'apply-fuzzel-config.sh'
    'apply-hyprpaper-config.sh'
    'apply-hyprlock-config.sh'
    'apply-keybindings-viewer.sh'
    'apply-session-menu.sh'
    'apply-osd-controls.sh'
    'apply-waybar-config.sh'
    'apply-mako-config.sh'
    'apply-hypridle-config.sh'
    'apply-capture-clipboard.sh'
    'apply-wayland-portal.sh'
    'apply-hypr-config.sh --initial-install'
)

supported_default="${SANDBOX}/supported-default.txt"
supported_dry_run="${SANDBOX}/supported-dry-run.txt"
run_install "${supported_default}" "${OS_RELEASE}"
run_install "${supported_dry_run}" "${OS_RELEASE}" --dry-run
cmp --silent "${supported_default}" "${supported_dry_run}"
grep -Fqx 'Platform status: supported' "${supported_default}"
grep -Fqx 'Stage 1 install plan (planner only)' "${supported_default}"
grep -Fqx 'Distro: ubuntu (resolute)' "${supported_default}"
grep -Fqx 'Release: 26.04' "${supported_default}"
grep -Fqx 'Architecture: arm64' "${supported_default}"
grep -Fqx 'Required platform: Ubuntu 26.04 Resolute on ARM64/aarch64' "${supported_default}"
grep -Fqx 'Mutation: none' "${supported_default}"
grep -Fqx 'Dry-run flag: true' "${supported_default}"
grep -Fqx '  Use --apply to run apt update/install and stage static repository components.' "${supported_default}"
grep -Fqx '  Add --activate-runtime with --apply to apply runtime components and install the final Hyprland configuration for this or the next session.' "${supported_default}"
grep -Fqx '  This planner never invokes session menu, OSD helpers, or other user-action scripts.' "${supported_default}"
grep -Fqx -- '- JetBrainsMono Nerd Font (manual asset gap; no Ubuntu package name is declared in Stage 1)' "${supported_default}"
[[ ! -e "${EVENT_LOG}" ]]
[[ ! -e "${LOG_DIR}/unexpected-host-binaries" ]]

fallback_os="${SANDBOX}/missing-os-release"
run_install "${SANDBOX}/supported-lsb-release.txt" "${fallback_os}"
grep -Fqx 'Platform status: supported' "${SANDBOX}/supported-lsb-release.txt"
grep -Fqx 'Distro: ubuntu (resolute)' "${SANDBOX}/supported-lsb-release.txt"
grep -Fqx 'Release: 26.04' "${SANDBOX}/supported-lsb-release.txt"
grep -Fqx 'Architecture: arm64' "${SANDBOX}/supported-lsb-release.txt"

help_output="${SANDBOX}/help.txt"
run_install "${help_output}" "${OS_RELEASE}" --help
grep -Fqx 'Usage: install.sh [--dry-run] [--apply] [--activate-runtime] [--force-unsupported] [--help]' "${help_output}"
grep -Fqx -- '--force-unsupported is planner-only and cannot be combined with --apply.' "${help_output}"
grep -Fqx -- '--apply installs packages and stages static repository components.' "${help_output}"
grep -Fqx -- '--activate-runtime is only valid with --apply; it completes runtime components and installs the final Hyprland configuration.' "${help_output}"

if status="$(run_install_expect_fail "${SANDBOX}/conflicting-flags.txt" "${OS_RELEASE}" --dry-run --apply)"; [[ "${status}" -ne 2 ]]; then
    printf 'Conflicting --dry-run/--apply unexpectedly returned %s\n' "${status}" >&2
    exit 1
fi
grep -Fqx 'Choose either --dry-run or --apply, not both.' "${SANDBOX}/conflicting-flags.txt"

if status="$(run_install_expect_fail "${SANDBOX}/runtime-alone.txt" "${OS_RELEASE}" --activate-runtime)"; [[ "${status}" -ne 2 ]]; then
    printf '--activate-runtime unexpectedly returned %s without --apply\n' "${status}" >&2
    exit 1
fi
grep -Fqx -- '--activate-runtime is only valid with --apply.' "${SANDBOX}/runtime-alone.txt"

if status="$(run_install_expect_fail "${SANDBOX}/unknown-arg.txt" "${OS_RELEASE}" --unknown-flag)"; [[ "${status}" -ne 2 ]]; then
    printf 'Unknown argument unexpectedly returned %s\n' "${status}" >&2
    exit 1
fi
grep -Fqx 'Usage: install.sh [--dry-run] [--apply] [--activate-runtime] [--force-unsupported] [--help]' "${SANDBOX}/unknown-arg.txt"

if status="$(run_install_expect_fail "${SANDBOX}/force-apply.txt" "${OS_RELEASE}" --force-unsupported --apply)"; [[ "${status}" -ne 2 ]]; then
    printf '--force-unsupported --apply unexpectedly returned %s\n' "${status}" >&2
    exit 1
fi
grep -Fqx -- '--force-unsupported is planner-only and cannot be combined with --apply.' "${SANDBOX}/force-apply.txt"

if env -i PATH="${FAKE_BIN}:${TRUSTED_PATH}" HOME="${HOME_DIR}" BASH_ENV= ENV= LC_ALL=C \
    INSTALL_APPLY_SCRIPT_DIR="${APPLY_DIR}" \
    "${INSTALL}" --dry-run >"${SANDBOX}/production-dir-override.txt" 2>&1; then
    printf 'Production override via INSTALL_APPLY_SCRIPT_DIR unexpectedly succeeded\n' >&2
    exit 1
fi
grep -Fqx 'INSTALL_APPLY_SCRIPT_DIR and INSTALL_APPLY_SCRIPT_RUNNER are test-only; set INSTALL_TEST_MODE=true to use them.' "${SANDBOX}/production-dir-override.txt"

if env -i PATH="${FAKE_BIN}:${TRUSTED_PATH}" HOME="${HOME_DIR}" BASH_ENV= ENV= LC_ALL=C \
    INSTALL_APPLY_SCRIPT_RUNNER="${FAKE_BIN}/apply-runner" \
    "${INSTALL}" --dry-run >"${SANDBOX}/production-runner-override.txt" 2>&1; then
    printf 'Production override via INSTALL_APPLY_SCRIPT_RUNNER unexpectedly succeeded\n' >&2
    exit 1
fi
grep -Fqx 'INSTALL_APPLY_SCRIPT_DIR and INSTALL_APPLY_SCRIPT_RUNNER are test-only; set INSTALL_TEST_MODE=true to use them.' "${SANDBOX}/production-runner-override.txt"

if env -i PATH="${FAKE_BIN}:${TRUSTED_PATH}" HOME="${HOME_DIR}" BASH_ENV= ENV= LC_ALL=C \
    SUDO_BIN="${FAKE_BIN}/sudo" APT_GET_BIN="${FAKE_BIN}/apt-get" INSTALL_STATE_FILE="${STATE_FILE}" \
    "${INSTALL}" --apply >"${SANDBOX}/production-privileged-overrides.txt" 2>&1; then
    printf 'Production privileged executable overrides unexpectedly succeeded\n' >&2
    exit 1
fi
grep -Fqx 'SUDO_BIN, APT_GET_BIN, and INSTALL_STATE_FILE are test-only; set INSTALL_TEST_MODE=true to use them.' "${SANDBOX}/production-privileged-overrides.txt"

readonly DETECTION_OVERRIDE_ERROR='INSTALL_OS_RELEASE_FILE, INSTALL_UNAME_CMD, INSTALL_DPKG_CMD, INSTALL_LSB_RELEASE_CMD, and INSTALL_ARCH_OVERRIDE are test-only; set INSTALL_TEST_MODE=true to use them.'
readonly DETECTION_OVERRIDES=(
    "INSTALL_OS_RELEASE_FILE=${OS_RELEASE}"
    'INSTALL_UNAME_CMD=uname'
    'INSTALL_DPKG_CMD=dpkg'
    'INSTALL_LSB_RELEASE_CMD=lsb_release'
    'INSTALL_ARCH_OVERRIDE=aarch64'
)
for detection_override in "${DETECTION_OVERRIDES[@]}"; do
    override_name=${detection_override%%=*}
    production_override_output="${SANDBOX}/production-${override_name}.txt"
    if env -i PATH="${FAKE_BIN}:${TRUSTED_PATH}" HOME="${HOME_DIR}" BASH_ENV= ENV= LC_ALL=C \
        "${detection_override}" "${INSTALL}" --dry-run >"${production_override_output}" 2>&1; then
        printf 'Production detection override %s unexpectedly succeeded\n' "${override_name}" >&2
        exit 1
    fi
    grep -Fqx "${DETECTION_OVERRIDE_ERROR}" "${production_override_output}"
done

for detection_override in "${DETECTION_OVERRIDES[@]}"; do
    override_name=${detection_override%%=*}
    test_mode_override_output="${SANDBOX}/test-mode-${override_name}.txt"
    if [[ "${override_name}" == INSTALL_LSB_RELEASE_CMD ]]; then
        env -i PATH="${FAKE_BIN}:${TRUSTED_PATH}" HOME="${HOME_DIR}" BASH_ENV= ENV= LC_ALL=C \
            INSTALL_TEST_MODE=true INSTALL_OS_RELEASE_FILE="${fallback_os}" "${detection_override}" "${INSTALL}" --dry-run >"${test_mode_override_output}" 2>&1
    else
        env -i PATH="${FAKE_BIN}:${TRUSTED_PATH}" HOME="${HOME_DIR}" BASH_ENV= ENV= LC_ALL=C \
            INSTALL_TEST_MODE=true INSTALL_OS_RELEASE_FILE="${OS_RELEASE}" "${detection_override}" "${INSTALL}" --dry-run >"${test_mode_override_output}" 2>&1
    fi
    grep -Fqx 'Platform status: supported' "${test_mode_override_output}"
done

unsupported_os="${SANDBOX}/os-release-noble"
cat >"${unsupported_os}" <<'EOF'
ID=ubuntu
VERSION_ID=24.04
VERSION_CODENAME=noble
EOF
if env -i PATH="${FAKE_BIN}:${TRUSTED_PATH}" HOME="${HOME_DIR}" BASH_ENV= ENV= LC_ALL=C \
    INSTALL_TEST_MODE=true INSTALL_OS_RELEASE_FILE="${unsupported_os}" INSTALL_UNAME_CMD=uname INSTALL_DPKG_CMD=dpkg INSTALL_LSB_RELEASE_CMD=lsb_release \
    "${INSTALL}" --dry-run >"${SANDBOX}/unsupported-fail.txt" 2>&1; then
    printf 'Noble dry-run unexpectedly succeeded without force\n' >&2
    exit 1
fi
grep -Fqx "Unsupported platform: distro='ubuntu' release='24.04' codename='noble' arch='arm64'. Required: Ubuntu 26.04 Resolute on ARM64/aarch64. Use --force-unsupported to print the plan anyway." "${SANDBOX}/unsupported-fail.txt"

env -i PATH="${FAKE_BIN}:${TRUSTED_PATH}" HOME="${HOME_DIR}" BASH_ENV= ENV= LC_ALL=C \
    INSTALL_TEST_MODE=true INSTALL_OS_RELEASE_FILE="${unsupported_os}" INSTALL_UNAME_CMD=uname INSTALL_DPKG_CMD=dpkg INSTALL_LSB_RELEASE_CMD=lsb_release \
    "${INSTALL}" --dry-run --force-unsupported >"${SANDBOX}/unsupported-forced.txt" 2>&1
grep -Fqx 'Distro: ubuntu (noble)' "${SANDBOX}/unsupported-forced.txt"
grep -Fqx 'Release: 24.04' "${SANDBOX}/unsupported-forced.txt"
grep -Fqx 'Required platform: Ubuntu 26.04 Resolute on ARM64/aarch64' "${SANDBOX}/unsupported-forced.txt"
grep -Fqx 'Platform status: unsupported (forced plan only)' "${SANDBOX}/unsupported-forced.txt"
grep -Fqx 'Next stage' "${SANDBOX}/unsupported-forced.txt"

if status="$(run_install_expect_fail "${SANDBOX}/unsupported-force-apply.txt" "${unsupported_os}" --force-unsupported --apply)"; [[ "${status}" -ne 2 ]]; then
    printf '--force-unsupported --apply unexpectedly returned %s on unsupported platform\n' "${status}" >&2
    exit 1
fi
grep -Fqx -- '--force-unsupported is planner-only and cannot be combined with --apply.' "${SANDBOX}/unsupported-force-apply.txt"
[[ ! -e "${EVENT_LOG}" ]]

rm -f -- "${EVENT_LOG}" "${LOG_DIR}/unexpected-host-binaries"
rm -f -- "${STATE_FILE}"
runtime_hypr_config="${APPLY_DIR}/apply-hypr-config.sh"
mv -- "${runtime_hypr_config}" "${runtime_hypr_config}.disabled"
run_install "${SANDBOX}/apply-no-runtime.txt" "${OS_RELEASE}" --apply
assert_exact_events "${EVENT_LOG}" "${EXPECTED_STATIC_EVENTS[@]}"
grep -Fqx 'Runtime-sensitive steps were not applied in this run (use --apply --activate-runtime):' "${SANDBOX}/apply-no-runtime.txt"
grep -Fqx '  - Waybar configuration' "${SANDBOX}/apply-no-runtime.txt"
grep -Fqx '  - Cliphist helpers and watcher' "${SANDBOX}/apply-no-runtime.txt"
grep -Fqx '  - Hyprland configuration' "${SANDBOX}/apply-no-runtime.txt"
grep -Fq 'event=apply-complete status=0 detail=apply-session-menu.sh' "${STATE_FILE}"
grep -Fq 'event=apply-complete status=0 detail=apply-osd-controls.sh' "${STATE_FILE}"
! grep -Fq 'detail=apply-hypr-config.sh' "${STATE_FILE}"
grep -Fq 'event=success status=0 detail=apply' "${STATE_FILE}"
[[ ! -e "${LOG_DIR}/unexpected-host-binaries" ]]
mv -- "${runtime_hypr_config}.disabled" "${runtime_hypr_config}"

rm -f -- "${EVENT_LOG}" "${LOG_DIR}/unexpected-host-binaries"
rm -f -- "${STATE_FILE}"
status="$(APT_FAIL_STEP=install run_install_expect_fail "${SANDBOX}/package-fail.txt" "${OS_RELEASE}" --apply)"
[[ "${status}" -ne 0 ]]
assert_exact_events "${EVENT_LOG}" 'apt-get update' "${EXPECTED_INSTALL_LINE}"
grep -Fqx 'Package installation failed during apt-get install; no apply steps were attempted.' "${SANDBOX}/package-fail.txt"
grep -Fq 'event=start status=0 detail=apply' "${STATE_FILE}"
grep -Fq 'event=failed status=1 detail=package-install' "${STATE_FILE}"
! grep -Fq 'event=packages-complete' "${STATE_FILE}"
! grep -Fq 'event=apply-complete' "${STATE_FILE}"
[[ ! -e "${LOG_DIR}/unexpected-host-binaries" ]]

static_missing="${APPLY_DIR}/apply-osd-controls.sh"
mv -- "${static_missing}" "${static_missing}.disabled"
rm -f -- "${EVENT_LOG}" "${LOG_DIR}/unexpected-host-binaries"
status="$(run_install_expect_fail "${SANDBOX}/static-missing.txt" "${OS_RELEASE}" --apply)"
[[ "${status}" -ne 0 ]]
grep -Fqx 'Apply preflight failed; missing or non-executable scripts:' "${SANDBOX}/static-missing.txt"
grep -Fqx "  - OSD control helpers: ${static_missing}" "${SANDBOX}/static-missing.txt"
[[ ! -e "${EVENT_LOG}" ]]
mv -- "${static_missing}.disabled" "${static_missing}"

runtime_missing="${APPLY_DIR}/apply-hypr-config.sh"
chmod 644 "${runtime_missing}"
rm -f -- "${EVENT_LOG}" "${LOG_DIR}/unexpected-host-binaries"
status="$(run_install_expect_fail "${SANDBOX}/runtime-missing.txt" "${OS_RELEASE}" --apply --activate-runtime)"
[[ "${status}" -ne 0 ]]
grep -Fqx 'Apply preflight failed; missing or non-executable scripts:' "${SANDBOX}/runtime-missing.txt"
grep -Fqx "  - Hyprland configuration: ${runtime_missing}" "${SANDBOX}/runtime-missing.txt"
[[ ! -e "${EVENT_LOG}" ]]
chmod +x "${runtime_missing}"

rm -f -- "${EVENT_LOG}" "${LOG_DIR}/unexpected-host-binaries"
rm -f -- "${STATE_FILE}"
status="$(FAIL_STEP=apply-hyprpaper-config.sh run_install_expect_fail "${SANDBOX}/apply-fail.txt" "${OS_RELEASE}" --apply)"
[[ "${status}" -ne 0 ]]
assert_exact_events "${EVENT_LOG}" 'apt-get update' "${EXPECTED_INSTALL_LINE}" 'apply-launcher-icon-overrides.sh' 'apply-fuzzel-config.sh' 'apply-hyprpaper-config.sh'
grep -Fqx 'Apply step failed: Hyprpaper configuration' "${SANDBOX}/apply-fail.txt"
grep -Fq 'event=packages-complete status=0 detail=apt-get-install' "${STATE_FILE}"
grep -Fq 'event=apply-complete status=0 detail=apply-launcher-icon-overrides.sh' "${STATE_FILE}"
grep -Fq 'event=apply-complete status=0 detail=apply-fuzzel-config.sh' "${STATE_FILE}"
grep -Fq 'event=failed status=1 detail=apply:apply-hyprpaper-config.sh' "${STATE_FILE}"
! grep -Fq 'detail=apply-hyprlock-config.sh' "${STATE_FILE}"
! grep -Fq 'detail=apply-session-menu.sh' "${STATE_FILE}"
[[ ! -e "${LOG_DIR}/unexpected-host-binaries" ]]

rm -f -- "${EVENT_LOG}" "${LOG_DIR}/unexpected-host-binaries"
run_install "${SANDBOX}/apply-runtime.txt" "${OS_RELEASE}" --apply --activate-runtime
assert_exact_events "${EVENT_LOG}" "${EXPECTED_RUNTIME_EVENTS[@]}"
grep -Fqx 'Applying runtime-sensitive repository configuration' "${SANDBOX}/apply-runtime.txt"
grep -Fqx '  Runtime activation for this run: enabled' "${SANDBOX}/apply-runtime.txt"
grep -Fq 'event=apply-complete status=0 detail=apply-hypr-config.sh' "${STATE_FILE}"
[[ ! -e "${LOG_DIR}/unexpected-host-binaries" ]]

printf 'PASS: Resolute ARM64 planner detection is deterministic, Noble fails closed unless forced, and apply orchestration is ordered and fail-safe\n'
