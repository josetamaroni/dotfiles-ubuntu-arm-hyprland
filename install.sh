#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_NAME="${0##*/}"
readonly REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

is_true() {
    case "${1:-false}" in
        1|true|TRUE|yes|YES|on|ON) return 0 ;;
        *) return 1 ;;
    esac
}

if is_true "${INSTALL_TEST_MODE:-false}"; then
    readonly INSTALL_TEST_MODE=true
else
    readonly INSTALL_TEST_MODE=false
fi

if [[ "${INSTALL_TEST_MODE}" == true ]]; then
    readonly OS_RELEASE_FILE="${INSTALL_OS_RELEASE_FILE:-/etc/os-release}"
    readonly UNAME_CMD="${INSTALL_UNAME_CMD:-uname}"
    readonly DPKG_CMD="${INSTALL_DPKG_CMD:-dpkg}"
    readonly LSB_RELEASE_CMD="${INSTALL_LSB_RELEASE_CMD:-lsb_release}"
else
    readonly OS_RELEASE_FILE='/etc/os-release'
    readonly UNAME_CMD='/usr/bin/uname'
    readonly DPKG_CMD='/usr/bin/dpkg'
    readonly LSB_RELEASE_CMD='/usr/bin/lsb_release'
fi
readonly PRODUCTION_SUDO_BIN='/usr/bin/sudo'
readonly PRODUCTION_APT_GET_BIN='/usr/bin/apt-get'
readonly APPLY_SCRIPT_DIR_DEFAULT="${REPO_ROOT}/scripts"
readonly APPLY_SCRIPT_DIR="${INSTALL_APPLY_SCRIPT_DIR:-${APPLY_SCRIPT_DIR_DEFAULT}}"
readonly APPLY_SCRIPT_RUNNER="${INSTALL_APPLY_SCRIPT_RUNNER:-${BASH}}"

usage() {
    printf 'Usage: %s [--dry-run] [--apply] [--activate-runtime] [--force-unsupported] [--help]\n' "${SCRIPT_NAME}"
    printf 'Default and --dry-run are planner-only and non-mutating.\n'
    printf -- '--apply installs packages and stages static repository components.\n'
    printf -- '--activate-runtime is only valid with --apply; it completes runtime components and installs the final Hyprland configuration.\n'
    printf -- '--force-unsupported is planner-only and cannot be combined with --apply.\n'
}

fail() {
    printf '%s\n' "$1" >&2
    exit "${2:-1}"
}

if [[ "${INSTALL_TEST_MODE}" == false ]] && [[ -v INSTALL_OS_RELEASE_FILE || -v INSTALL_UNAME_CMD || -v INSTALL_DPKG_CMD || -v INSTALL_LSB_RELEASE_CMD || -v INSTALL_ARCH_OVERRIDE ]]; then
    fail 'INSTALL_OS_RELEASE_FILE, INSTALL_UNAME_CMD, INSTALL_DPKG_CMD, INSTALL_LSB_RELEASE_CMD, and INSTALL_ARCH_OVERRIDE are test-only; set INSTALL_TEST_MODE=true to use them.' 2
fi

journal_append() {
    local event=$1 status=$2 detail=$3 record

    printf -v record 'timestamp=%(%Y-%m-%dT%H:%M:%SZ)T event=%q status=%q detail=%q\n' -1 "${event}" "${status}" "${detail}"
    printf '%s' "${record}" >> "${INSTALL_STATE_FILE}"
}

initialize_journal() {
    local state_directory

    state_directory=$(dirname -- "${INSTALL_STATE_FILE}")
    umask 077
    mkdir -p -- "${state_directory}"
    : >> "${INSTALL_STATE_FILE}"
}

strip_quotes() {
    local value=$1
    [[ ${value:0:1} == '"' && ${value: -1} == '"' ]] && value=${value:1:-1}
    printf '%s' "${value}"
}

detect_distro() {
    local line value os_id='' version_id='' version_codename=''
    if [[ -r "${OS_RELEASE_FILE}" ]]; then
        while IFS= read -r line; do
            case "${line}" in
                ID=*) value=${line#ID=}; os_id=$(strip_quotes "${value}"); os_id=${os_id,,} ;;
                VERSION_ID=*) value=${line#VERSION_ID=}; version_id=$(strip_quotes "${value}") ;;
                VERSION_CODENAME=*) value=${line#VERSION_CODENAME=}; version_codename=$(strip_quotes "${value}") ;;
            esac
        done < "${OS_RELEASE_FILE}"
    fi
    if [[ -z "${os_id}" || ( -z "${version_id}" && -z "${version_codename}" ) ]] && command -v "${LSB_RELEASE_CMD}" >/dev/null 2>&1; then
        [[ -n "${os_id}" ]] || os_id="$(${LSB_RELEASE_CMD} -is 2>/dev/null || true)"
        os_id=${os_id,,}
        [[ -n "${version_id}" ]] || version_id="$(${LSB_RELEASE_CMD} -rs 2>/dev/null || true)"
        [[ -n "${version_codename}" ]] || version_codename="$(${LSB_RELEASE_CMD} -cs 2>/dev/null || true)"
    fi
    version_codename=${version_codename,,}
    printf '%s|%s|%s' "${os_id}" "${version_id}" "${version_codename}"
}

detect_arch() {
    local arch=''
    if [[ -n "${INSTALL_ARCH_OVERRIDE:-}" ]]; then
        arch=${INSTALL_ARCH_OVERRIDE}
    elif command -v "${DPKG_CMD}" >/dev/null 2>&1; then
        arch="$(${DPKG_CMD} --print-architecture 2>/dev/null || true)"
    fi
    if [[ -z "${arch}" ]] && command -v "${UNAME_CMD}" >/dev/null 2>&1; then
        arch="$(${UNAME_CMD} -m 2>/dev/null || true)"
    fi
    case "${arch}" in
        aarch64) arch=arm64 ;;
        x86_64) arch=amd64 ;;
    esac
    printf '%s' "${arch}"
}

require_command() {
    local command_name=$1 description=$2
    if ! command -v "${command_name}" >/dev/null 2>&1; then
        printf 'Missing %s: %s\n' "${description}" "${command_name}" >&2
        return 1
    fi
}

run_apply_step() {
    local label=$1 script_name=$2 runtime_sensitive=$3 script_path status
    shift 3
    if [[ "${runtime_sensitive}" == true ]] && [[ "${activate_runtime}" != true ]]; then
        printf 'Skipped runtime step: %s (use --apply --activate-runtime)\n' "${label}"
        return 0
    fi

    script_path="${APPLY_SCRIPT_DIR}/${script_name}"
    if [[ ! -x "${script_path}" ]]; then
        journal_append 'failed' 1 "apply:${script_name}:missing"
        fail "Apply script not found or not executable: ${script_path}"
    fi
    printf 'Applying: %s\n' "${label}"
    if "${APPLY_SCRIPT_RUNNER}" "${script_path}" "$@"; then
        journal_append 'apply-complete' 0 "${script_name}"
    else
        status=$?
        journal_append 'failed' "${status}" "apply:${script_name}"
        fail "Apply step failed: ${label}"
    fi
}

preflight_apply_steps() {
    local runtime_enabled=$1 step step_label step_rest step_script step_runtime script_path
    local -a missing_scripts=()

    for step in "${STATIC_APPLY_STEPS[@]}"; do
        step_label=${step%%|*}
        step_rest=${step#*|}
        step_script=${step_rest%%|*}
        script_path="${APPLY_SCRIPT_DIR}/${step_script}"
        [[ -x "${script_path}" ]] || missing_scripts+=("${step_label}: ${script_path}")
    done

    if [[ "${runtime_enabled}" == true ]]; then
        for step in "${RUNTIME_APPLY_STEPS[@]}"; do
            step_label=${step%%|*}
            step_rest=${step#*|}
            step_script=${step_rest%%|*}
            script_path="${APPLY_SCRIPT_DIR}/${step_script}"
            [[ -x "${script_path}" ]] || missing_scripts+=("${step_label}: ${script_path}")
        done
    fi

    if ((${#missing_scripts[@]})); then
        printf 'Apply preflight failed; missing or non-executable scripts:\n' >&2
        printf '  - %s\n' "${missing_scripts[@]}" >&2
        return 1
    fi
}

readonly MANIFEST_SECTIONS=(
    "Core desktop shell|Hyprland compositor and terminal/launcher stack|hyprland foot waybar fuzzel procps"
    "Session and notification helpers|Wallpaper, lock, idle, and notifications|hyprpaper hyprlock hypridle mako-notifier libnotify-bin"
    "App launch and media controls|Files, browser handoff, and MPRIS control|nautilus sensible-utils playerctl"
    "Capture and clipboard tools|Screenshots, annotation, and clipboard history|grim slurp swappy wl-clipboard cliphist"
    "Display and portal stack|Brightness control, portal backends, and desktop plumbing|brightnessctl xdg-desktop-portal xdg-desktop-portal-hyprland xdg-desktop-portal-gtk pipewire wireplumber"
    "Theme and compatibility assets|Icon themes and desktop metadata|yaru-theme-icon papirus-icon-theme desktop-file-utils python3 fonts-font-awesome pavucontrol"
)
readonly APT_PACKAGES=(
    hyprland
    foot
    waybar
    fuzzel
    procps
    hyprpaper
    hyprlock
    hypridle
    mako-notifier
    libnotify-bin
    nautilus
    sensible-utils
    playerctl
    grim
    slurp
    swappy
    wl-clipboard
    cliphist
    brightnessctl
    xdg-desktop-portal
    xdg-desktop-portal-hyprland
    xdg-desktop-portal-gtk
    pipewire
    wireplumber
    yaru-theme-icon
    papirus-icon-theme
    desktop-file-utils
    python3
    fonts-font-awesome
    pavucontrol
)
readonly MANUAL_ASSET_GAPS=(
    "JetBrainsMono Nerd Font (manual asset gap; no Ubuntu package name is declared in Stage 1)"
)
readonly STATIC_APPLY_STEPS=(
    "Launcher icon overrides|apply-launcher-icon-overrides.sh|false"
    "Fuzzel configuration|apply-fuzzel-config.sh|false"
    "Hyprpaper configuration|apply-hyprpaper-config.sh|false"
    "Hyprlock configuration|apply-hyprlock-config.sh|false"
    "Keybindings viewer|apply-keybindings-viewer.sh|false"
    "Session menu helper|apply-session-menu.sh|false"
    "OSD control helpers|apply-osd-controls.sh|false"
)
readonly RUNTIME_APPLY_STEPS=(
    "Waybar configuration|apply-waybar-config.sh|true"
    "Mako configuration|apply-mako-config.sh|true"
    "Hypridle configuration|apply-hypridle-config.sh|true"
    "Cliphist helpers and watcher|apply-capture-clipboard.sh|true"
    "Wayland portals|apply-wayland-portal.sh|true"
    "Hyprland configuration|apply-hypr-config.sh|true"
)

dry_run=true
apply_mode=false
activate_runtime=false
force_unsupported=false
seen_dry_run=false
seen_apply=false
for argument in "$@"; do
    case "${argument}" in
        --dry-run) dry_run=true; seen_dry_run=true ;;
        --apply) apply_mode=true; dry_run=false; seen_apply=true ;;
        --activate-runtime) activate_runtime=true ;;
        --force-unsupported) force_unsupported=true ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

if [[ "${seen_dry_run}" == true && "${seen_apply}" == true ]]; then
    fail 'Choose either --dry-run or --apply, not both.' 2
fi
if [[ "${activate_runtime}" == true ]] && [[ "${apply_mode}" != true ]]; then
    fail '--activate-runtime is only valid with --apply.' 2
fi
if [[ "${force_unsupported}" == true ]] && [[ "${apply_mode}" == true ]]; then
    fail '--force-unsupported is planner-only and cannot be combined with --apply.' 2
fi

if [[ -n "${INSTALL_APPLY_SCRIPT_DIR:-}" || -n "${INSTALL_APPLY_SCRIPT_RUNNER:-}" ]]; then
    is_true "${INSTALL_TEST_MODE:-false}" || fail 'INSTALL_APPLY_SCRIPT_DIR and INSTALL_APPLY_SCRIPT_RUNNER are test-only; set INSTALL_TEST_MODE=true to use them.' 2
fi
if [[ -n "${SUDO_BIN:-}" || -n "${APT_GET_BIN:-}" || -n "${INSTALL_STATE_FILE:-}" ]]; then
    is_true "${INSTALL_TEST_MODE:-false}" || fail 'SUDO_BIN, APT_GET_BIN, and INSTALL_STATE_FILE are test-only; set INSTALL_TEST_MODE=true to use them.' 2
fi

if is_true "${INSTALL_TEST_MODE:-false}"; then
    readonly SUDO_BIN="${SUDO_BIN:-${PRODUCTION_SUDO_BIN}}"
    readonly APT_GET_BIN="${APT_GET_BIN:-${PRODUCTION_APT_GET_BIN}}"
    readonly INSTALL_STATE_FILE="${INSTALL_STATE_FILE:-${HOME}/.local/state/ubuntu-arm64-hyprland/install-state.log}"
else
    readonly SUDO_BIN="${PRODUCTION_SUDO_BIN}"
    readonly APT_GET_BIN="${PRODUCTION_APT_GET_BIN}"
    readonly INSTALL_STATE_FILE="${XDG_STATE_HOME:-${HOME}/.local/state}/ubuntu-arm64-hyprland/install-state.log"
fi

readonly DISTRO_INFO="$(detect_distro)"
readonly DISTRO_ID="${DISTRO_INFO%%|*}"
readonly DISTRO_RELEASE_INFO="${DISTRO_INFO#*|}"
readonly DISTRO_VERSION_ID="${DISTRO_RELEASE_INFO%%|*}"
readonly DISTRO_CODENAME="${DISTRO_RELEASE_INFO#*|}"
readonly ARCHITECTURE="$(detect_arch)"

supported=false
if [[ "${DISTRO_ID}" == ubuntu ]] && [[ "${ARCHITECTURE}" == arm64 ]] \
    && [[ "${DISTRO_VERSION_ID}" == 26.04 || "${DISTRO_CODENAME}" == resolute ]] \
    && [[ -z "${DISTRO_VERSION_ID}" || "${DISTRO_VERSION_ID}" == 26.04 ]] \
    && [[ -z "${DISTRO_CODENAME}" || "${DISTRO_CODENAME}" == resolute ]]; then
    supported=true
fi

if [[ "${supported}" == false ]] && [[ "${force_unsupported}" == false ]]; then
    fail "Unsupported platform: distro='${DISTRO_ID:-unknown}' release='${DISTRO_VERSION_ID:-unknown}' codename='${DISTRO_CODENAME:-unknown}' arch='${ARCHITECTURE:-unknown}'. Required: Ubuntu 26.04 Resolute on ARM64/aarch64. Use --force-unsupported to print the plan anyway."
fi

printf 'Stage 1 install plan (planner only)\n'
printf 'Distro: %s%s\n' "${DISTRO_ID:-unknown}" "${DISTRO_CODENAME:+ (${DISTRO_CODENAME})}"
printf 'Release: %s\n' "${DISTRO_VERSION_ID:-unknown}"
printf 'Architecture: %s\n' "${ARCHITECTURE:-unknown}"
printf 'Required platform: Ubuntu 26.04 Resolute on ARM64/aarch64\n'
printf 'Platform status: %s\n' "$( [[ "${supported}" == true ]] && printf 'supported' || printf 'unsupported (forced plan only)' )"
printf 'Mutation: %s\n' "$([[ "${apply_mode}" == true ]] && printf 'apt packages + apply scripts' || printf 'none')"
printf 'Dry-run flag: %s\n' "$([[ "${apply_mode}" == true ]] && printf 'false' || printf 'true')"
printf '\nPackage manifest\n'
for section in "${MANIFEST_SECTIONS[@]}"; do
    section_title=${section%%|*}
    section_detail=${section#*|}
    section_packages=${section_detail#*|}
    section_summary=${section_detail%%|*}
    printf -- '- %s\n' "${section_title}"
    printf '  %s\n' "${section_summary}"
    printf '  Packages: %s\n' "${section_packages}"
done
printf '\nManual asset gaps\n'
for gap in "${MANUAL_ASSET_GAPS[@]}"; do
    printf -- '- %s\n' "${gap}"
done
printf '\nNext stage\n'
printf '  Use --apply to run apt update/install and stage static repository components.\n'
printf '  Add --activate-runtime with --apply to apply runtime components and install the final Hyprland configuration for this or the next session.\n'
printf '  This planner never invokes session menu, OSD helpers, or other user-action scripts.\n'

if [[ "${apply_mode}" != true ]]; then
    exit 0
fi

printf '\nApply mode\n'
printf '  Package manager: %s %s\n' "${SUDO_BIN}" "${APT_GET_BIN}"
printf '  Apply script directory: %s\n' "${APPLY_SCRIPT_DIR}"
printf '  Apply script runner: %s\n' "${APPLY_SCRIPT_RUNNER}"
printf '  Runtime activation for this run: %s\n' "$([[ "${activate_runtime}" == true ]] && printf 'enabled' || printf 'not requested')"

initialize_journal
journal_append 'start' 0 'apply'
if ! require_command "${SUDO_BIN}" 'sudo wrapper'; then
    journal_append 'failed' 1 'command:sudo'
    exit 1
fi
if ! require_command "${APT_GET_BIN}" 'apt-get binary'; then
    journal_append 'failed' 1 'command:apt-get'
    exit 1
fi
printf 'Running: apt-get update\n'
if ! preflight_apply_steps "${activate_runtime}"; then
    journal_append 'failed' 1 'preflight'
    exit 1
fi
if "${SUDO_BIN}" "${APT_GET_BIN}" update; then
    :
else
    status=$?
    journal_append 'failed' "${status}" 'package-update'
    fail 'Package installation failed during apt-get update; no apply steps were attempted.'
fi
printf 'Running: apt-get install -y --no-install-recommends %s\n' "${APT_PACKAGES[*]}"
if "${SUDO_BIN}" "${APT_GET_BIN}" install -y --no-install-recommends "${APT_PACKAGES[@]}"; then
    journal_append 'packages-complete' 0 'apt-get-install'
else
    status=$?
    journal_append 'failed' "${status}" 'package-install'
    fail 'Package installation failed during apt-get install; no apply steps were attempted.'
fi

printf '\nApplying static repository configuration\n'
for step in "${STATIC_APPLY_STEPS[@]}"; do
    step_label=${step%%|*}
    step_rest=${step#*|}
    step_script=${step_rest%%|*}
    step_runtime=${step_rest##*|}
    run_apply_step "${step_label}" "${step_script}" "${step_runtime}"
done

if [[ "${activate_runtime}" == true ]]; then
    printf '\nApplying runtime-sensitive repository configuration\n'
    for step in "${RUNTIME_APPLY_STEPS[@]}"; do
        step_label=${step%%|*}
        step_rest=${step#*|}
        step_script=${step_rest%%|*}
        step_runtime=${step_rest##*|}
        if [[ "${step_script}" == apply-hypr-config.sh ]]; then
            run_apply_step "${step_label}" "${step_script}" "${step_runtime}" --initial-install
        else
            run_apply_step "${step_label}" "${step_script}" "${step_runtime}"
        fi
    done
else
    printf '\nRuntime-sensitive steps were not applied in this run (use --apply --activate-runtime):\n'
    for step in "${RUNTIME_APPLY_STEPS[@]}"; do
        printf '  - %s\n' "${step%%|*}"
    done
fi

printf '\nApply complete\n'
journal_append 'success' 0 'apply'
