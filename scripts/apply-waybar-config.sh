#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
readonly SOURCE_DIR="${REPO_ROOT}/waybar"
readonly TARGET_DIR="${WAYBAR_CONFIG_DIR:-${HOME}/.config/waybar}"
readonly WAYBAR_BIN="${WAYBAR_BIN:-waybar}"
readonly PYTHON_BIN="${PYTHON_BIN:-python3}"

usage() {
    printf 'Usage: %s [--dry-run]\n' "${0##*/}"
}

dry_run=false
case "${1:-}" in
    '') ;;
    --dry-run) dry_run=true ;;
    *) usage >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || { usage >&2; exit 2; }

for file in config.jsonc style.css; do
    [[ -s "${SOURCE_DIR}/${file}" ]] || { printf 'Source file missing or empty: %s\n' "${SOURCE_DIR}/${file}" >&2; exit 1; }
done
command -v "${PYTHON_BIN}" >/dev/null 2>&1 || { printf 'JSON validator not found: %s\n' "${PYTHON_BIN}" >&2; exit 1; }
"${PYTHON_BIN}" -m json.tool "${SOURCE_DIR}/config.jsonc" >/dev/null || {
    printf 'Candidate Waybar config is invalid; targets were not modified.\n' >&2
    exit 1
}
grep -q 'window#waybar' "${SOURCE_DIR}/style.css" || {
    printf 'Candidate Waybar stylesheet is missing the window rule; targets were not modified.\n' >&2
    exit 1
}

if [[ "${dry_run}" == true ]]; then
    printf 'Source: %s\nTarget: %s\n' "${SOURCE_DIR}" "${TARGET_DIR}"
    for file in config.jsonc style.css; do
        [[ ! -e "${TARGET_DIR}/${file}" ]] || diff --unified "${TARGET_DIR}/${file}" "${SOURCE_DIR}/${file}" || true
    done
    exit 0
fi

mkdir -p -- "${TARGET_DIR}"
backup_dir="${TARGET_DIR}/backup.$(date -u +%Y%m%dT%H%M%SZ)"
counter=0
while [[ -e "${backup_dir}" ]]; do
    ((counter += 1))
    backup_dir="${TARGET_DIR}/backup.$(date -u +%Y%m%dT%H%M%SZ).${counter}"
done
mkdir -- "${backup_dir}"
for file in config.jsonc style.css; do
    [[ ! -e "${TARGET_DIR}/${file}" ]] || cp --preserve=mode,timestamps -- "${TARGET_DIR}/${file}" "${backup_dir}/${file}"
done

restore() {
    for file in config.jsonc style.css; do
        if [[ -e "${backup_dir}/${file}" ]]; then
            cp -- "${backup_dir}/${file}" "${TARGET_DIR}/${file}"
        else
            rm -f -- "${TARGET_DIR}/${file}"
        fi
    done
}
trap 'restore' ERR
for file in config.jsonc style.css; do
    temporary="$(mktemp "${TARGET_DIR}/.${file}.XXXXXX")"
    cp -- "${SOURCE_DIR}/${file}" "${temporary}"
    chmod --reference="${SOURCE_DIR}/${file}" "${temporary}"
    mv -- "${temporary}" "${TARGET_DIR}/${file}"
done

if command -v "${WAYBAR_BIN}" >/dev/null 2>&1 && [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    waybar_path="$(command -v "${WAYBAR_BIN}")"
    if command -v systemd-run >/dev/null 2>&1 && command -v systemctl >/dev/null 2>&1 \
        && systemctl --user show-environment >/dev/null 2>&1; then
        previous_service_active=false
        previous_direct_active=false
        systemctl --user is-active --quiet waybar-custom.service && previous_service_active=true
        if [[ "${previous_service_active}" == false ]] && command -v pgrep >/dev/null 2>&1 \
            && pgrep -x waybar >/dev/null 2>&1; then
            previous_direct_active=true
        fi
        restore_runtime() {
            local status=$?
            trap - ERR
            restore
            systemctl --user stop waybar-custom.service >/dev/null 2>&1 || true
            pkill -x waybar 2>/dev/null || true
            if [[ "${previous_service_active}" == true ]]; then
                systemd-run --user --unit=waybar-custom --collect \
                    --property=Restart=on-failure --property=RestartSec=1 \
                    --setenv="WAYLAND_DISPLAY=${WAYLAND_DISPLAY}" \
                    --setenv="HYPRLAND_INSTANCE_SIGNATURE=${HYPRLAND_INSTANCE_SIGNATURE:-}" \
                    --setenv="XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
                    "${waybar_path}" -c "${TARGET_DIR}/config.jsonc" -s "${TARGET_DIR}/style.css" >/dev/null || true
            elif [[ "${previous_direct_active}" == true ]]; then
                nohup "${waybar_path}" -c "${TARGET_DIR}/config.jsonc" -s "${TARGET_DIR}/style.css" \
                    </dev/null >/dev/null 2>"${TARGET_DIR}/waybar.log" &
            fi
            printf 'Waybar replacement failed; the previous files and runtime were restored.\n' >&2
            exit "${status}"
        }
        trap restore_runtime ERR
        systemctl --user stop waybar-custom.service >/dev/null 2>&1 || true
        pkill -x waybar 2>/dev/null || true
        systemd-run --user --unit=waybar-custom --collect \
            --property=Restart=on-failure --property=RestartSec=1 \
            --setenv="WAYLAND_DISPLAY=${WAYLAND_DISPLAY}" \
            --setenv="HYPRLAND_INSTANCE_SIGNATURE=${HYPRLAND_INSTANCE_SIGNATURE:-}" \
            --setenv="XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
            "${waybar_path}" -c "${TARGET_DIR}/config.jsonc" -s "${TARGET_DIR}/style.css" >/dev/null
        sleep 2
        systemctl --user is-active --quiet waybar-custom.service
        trap 'restore' ERR
        printf 'Waybar restarted as waybar-custom.service.\n'
    else
        previous_direct_active=false
        command -v pgrep >/dev/null 2>&1 && pgrep -x waybar >/dev/null 2>&1 && previous_direct_active=true
        restore_direct() {
            local status=$?
            trap - ERR
            restore
            pkill -x waybar 2>/dev/null || true
            if [[ "${previous_direct_active}" == true ]]; then
                nohup "${waybar_path}" -c "${TARGET_DIR}/config.jsonc" -s "${TARGET_DIR}/style.css" \
                    </dev/null >/dev/null 2>"${TARGET_DIR}/waybar.log" &
            fi
            printf 'Waybar replacement failed; the previous files and runtime were restored.\n' >&2
            exit "${status}"
        }
        trap restore_direct ERR
        pkill -x waybar 2>/dev/null || true
        nohup "${waybar_path}" -c "${TARGET_DIR}/config.jsonc" -s "${TARGET_DIR}/style.css" \
            </dev/null >/dev/null 2>"${TARGET_DIR}/waybar.log" &
        waybar_pid=$!
        sleep 2
        kill -0 "${waybar_pid}" 2>/dev/null || { wait "${waybar_pid}"; exit 1; }
        trap 'restore' ERR
        printf 'Waybar restarted directly (PID %s); user systemd was unavailable.\n' "${waybar_pid}"
    fi
else
    printf 'Waybar was not restarted because no Wayland session or binary is available.\n'
fi
trap - ERR
printf 'Backup: %s\nInstalled: %s\n' "${backup_dir}" "${TARGET_DIR}"
