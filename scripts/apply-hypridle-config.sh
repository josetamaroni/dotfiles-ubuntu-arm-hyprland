#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
readonly SOURCE="${REPO_ROOT}/hypridle/hypridle.conf"
readonly TARGET="${HYPRIDLE_CONFIG_TARGET:-${HOME}/.config/hypr/hypridle.conf}"
readonly HYPRIDLE_BIN="${HYPRIDLE_BIN:-hypridle}"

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

[[ -s "${SOURCE}" ]] || { printf 'Source config not found: %s\n' "${SOURCE}" >&2; exit 1; }
for required in 'lock_cmd = pgrep -u "$(id -u)" -x hyprlock >/dev/null || hyprlock' 'before_sleep_cmd = loginctl lock-session' \
    'after_sleep_cmd = hyprctl dispatch dpms on' 'ignore_dbus_inhibit = false' \
    'on-timeout = hyprctl dispatch dpms off' 'on-resume = hyprctl dispatch dpms on' \
    'on-timeout = systemctl suspend'; do
    grep -Fq "${required}" "${SOURCE}" || { printf 'Required safety setting missing: %s\nNothing was modified.\n' "${required}" >&2; exit 1; }
done
[[ "$(grep -c '^listener {' "${SOURCE}")" -eq 3 ]] || { printf 'Expected exactly three listeners; nothing was modified.\n' >&2; exit 1; }

if [[ "${dry_run}" == true ]]; then
    printf 'Source: %s\nTarget: %s\n' "${SOURCE}" "${TARGET}"
    [[ ! -e "${TARGET}" ]] || diff --unified "${TARGET}" "${SOURCE}" || true
    exit 0
fi

mkdir -p -- "$(dirname -- "${TARGET}")"
backup=''
target_existed=false
rollback_config="$(mktemp "$(dirname -- "${TARGET}")/.hypridle.rollback.XXXXXX")"
if [[ -e "${TARGET}" ]]; then
    target_existed=true
    cp --preserve=mode,timestamps -- "${TARGET}" "${rollback_config}"
fi

runtime_started=false
previous_service_active=false
previous_direct_active=false
recover() {
    local status=$?
    trap - ERR EXIT
    if [[ "${target_existed}" == true ]]; then
        cp --preserve=mode,timestamps -- "${rollback_config}" "${TARGET}"
    else
        rm -f -- "${TARGET}"
    fi
    if [[ "${runtime_started}" == true ]]; then
        systemctl --user stop hypridle-custom.service >/dev/null 2>&1 || true
        if [[ "${previous_service_active}" == true ]]; then
            systemd-run --user --unit=hypridle-custom --collect \
                --property=Restart=on-failure --property=RestartSec=2 \
                --setenv="WAYLAND_DISPLAY=${WAYLAND_DISPLAY}" \
                --setenv="HYPRLAND_INSTANCE_SIGNATURE=${HYPRLAND_INSTANCE_SIGNATURE}" \
                --setenv="XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
                "${hypridle_path}" -c "${TARGET}" >/dev/null || true
        elif [[ "${previous_direct_active}" == true ]]; then
            nohup "${hypridle_path}" -c "${TARGET}" </dev/null >/dev/null 2>&1 &
        fi
    fi
    rm -f -- "${rollback_config}"
    printf 'Hypridle replacement failed; the previous config%s was restored.\n' \
        "$([[ "${previous_service_active}" == true || "${previous_direct_active}" == true ]] && printf ' and daemon' || true)" >&2
    exit "${status}"
}
trap recover ERR
trap 'rm -f -- "${rollback_config}"' EXIT

if [[ -e "${TARGET}" ]] && ! cmp --silent -- "${SOURCE}" "${TARGET}"; then
    backup="${TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ)"
    counter=0
    while [[ -e "${backup}" ]]; do ((counter += 1)); backup="${TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ).${counter}"; done
    cp --preserve=mode,timestamps -- "${TARGET}" "${backup}"
fi
if [[ ! -e "${TARGET}" ]] || ! cmp --silent -- "${SOURCE}" "${TARGET}"; then
    temporary="$(mktemp "$(dirname -- "${TARGET}")/.hypridle.conf.XXXXXX")"
    trap 'rm -f -- "${temporary:-}"' EXIT
    cp -- "${SOURCE}" "${temporary}"
    chmod --reference="${SOURCE}" "${temporary}"
    mv -- "${temporary}" "${TARGET}"
    trap - EXIT
fi

if command -v "${HYPRIDLE_BIN}" >/dev/null 2>&1 && command -v hyprlock >/dev/null 2>&1 \
    && command -v hyprctl >/dev/null 2>&1 && command -v loginctl >/dev/null 2>&1 \
    && command -v systemctl >/dev/null 2>&1 && [[ -n "${WAYLAND_DISPLAY:-}" ]] \
    && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && systemctl --user show-environment >/dev/null 2>&1; then
    hypridle_path="$(command -v "${HYPRIDLE_BIN}")"
    systemctl --user is-active --quiet hypridle-custom.service && previous_service_active=true
    if [[ "${previous_service_active}" == false ]] && command -v pgrep >/dev/null 2>&1 \
        && pgrep -x hypridle >/dev/null 2>&1; then
        previous_direct_active=true
    fi
    runtime_started=true
    systemctl --user stop hypridle-custom.service >/dev/null 2>&1 || true
    pkill -x hypridle 2>/dev/null || true
    systemd-run --user --unit=hypridle-custom --collect \
        --property=Restart=on-failure --property=RestartSec=2 \
        --setenv="WAYLAND_DISPLAY=${WAYLAND_DISPLAY}" \
        --setenv="HYPRLAND_INSTANCE_SIGNATURE=${HYPRLAND_INSTANCE_SIGNATURE}" \
        --setenv="XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
        "${hypridle_path}" -c "${TARGET}" >/dev/null
    sleep 1
    systemctl --user is-active --quiet hypridle-custom.service
    printf 'Hypridle started as hypridle-custom.service.\n'
else
    printf 'Hypridle was not started because a runtime prerequisite or active Hyprland session is missing.\n'
fi
trap - ERR
rm -f -- "${rollback_config}"
trap - EXIT
[[ -z "${backup}" ]] || printf 'Backup: %s\n' "${backup}"
printf 'Installed: %s\n' "${TARGET}"
