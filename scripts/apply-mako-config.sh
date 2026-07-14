#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
readonly SOURCE="${REPO_ROOT}/mako/config"
readonly TARGET="${MAKO_CONFIG_TARGET:-${HOME}/.config/mako/config}"
readonly MAKO_BIN="${MAKO_BIN:-mako}"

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
for required in 'background-color=#1e1e2eff' 'text-color=#cdd6f4ff' 'border-color=#89b4faff' '[urgency=high]'; do
    grep -Fq "${required}" "${SOURCE}" || { printf 'Required theme setting missing: %s\nNothing was modified.\n' "${required}" >&2; exit 1; }
done

if [[ "${dry_run}" == true ]]; then
    printf 'Source: %s\nTarget: %s\n' "${SOURCE}" "${TARGET}"
    [[ ! -e "${TARGET}" ]] || diff --unified "${TARGET}" "${SOURCE}" || true
    exit 0
fi

mkdir -p -- "$(dirname -- "${TARGET}")"
backup=''
target_existed=false
[[ -e "${TARGET}" ]] && target_existed=true
if [[ -e "${TARGET}" ]] && ! cmp --silent -- "${SOURCE}" "${TARGET}"; then
    backup="${TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ)"
    counter=0
    while [[ -e "${backup}" ]]; do ((counter += 1)); backup="${TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ).${counter}"; done
    cp --preserve=mode,timestamps -- "${TARGET}" "${backup}"
fi
if [[ ! -e "${TARGET}" ]] || ! cmp --silent -- "${SOURCE}" "${TARGET}"; then
    temporary="$(mktemp "$(dirname -- "${TARGET}")/.config.XXXXXX")"
    trap 'rm -f -- "${temporary:-}"' EXIT
    cp -- "${SOURCE}" "${temporary}"
    chmod --reference="${SOURCE}" "${temporary}"
    mv -- "${temporary}" "${TARGET}"
    trap - EXIT
fi

if command -v "${MAKO_BIN}" >/dev/null 2>&1 && command -v systemd-run >/dev/null 2>&1 \
    && command -v systemctl >/dev/null 2>&1 && [[ -n "${WAYLAND_DISPLAY:-}" ]] \
    && systemctl --user show-environment >/dev/null 2>&1; then
    mako_path="$(command -v "${MAKO_BIN}")"
    previous_service_active=false
    previous_direct_active=false
    systemctl --user is-active --quiet mako-custom.service && previous_service_active=true
    if [[ "${previous_service_active}" == false ]] && command -v pgrep >/dev/null 2>&1 \
        && pgrep -x mako >/dev/null 2>&1; then
        previous_direct_active=true
    fi
    restore_runtime() {
        local status=$?
        trap - ERR
        systemctl --user stop mako-custom.service >/dev/null 2>&1 || true
        pkill -x mako 2>/dev/null || true
        if [[ -n "${backup}" ]]; then
            cp --preserve=mode,timestamps -- "${backup}" "${TARGET}"
        elif [[ "${target_existed:-false}" == false ]]; then
            rm -f -- "${TARGET}"
        fi
        if [[ "${previous_service_active}" == true ]]; then
            systemd-run --user --unit=mako-custom --collect \
                --property=Restart=on-failure --property=RestartSec=2 \
                --setenv="WAYLAND_DISPLAY=${WAYLAND_DISPLAY}" \
                --setenv="XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
                "${mako_path}" -c "${TARGET}" >/dev/null || true
        elif [[ "${previous_direct_active}" == true ]]; then
            nohup "${mako_path}" -c "${TARGET}" </dev/null >/dev/null 2>&1 &
        fi
        printf 'Mako replacement failed; the previous config and runtime were restored.\n' >&2
        exit "${status}"
    }
    trap restore_runtime ERR
    systemctl --user stop mako-custom.service >/dev/null 2>&1 || true
    pkill -x mako 2>/dev/null || true
    systemd-run --user --unit=mako-custom --collect \
        --property=Restart=on-failure --property=RestartSec=2 \
        --setenv="WAYLAND_DISPLAY=${WAYLAND_DISPLAY}" \
        --setenv="XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
        "${mako_path}" -c "${TARGET}" >/dev/null
    sleep 1
    systemctl --user is-active --quiet mako-custom.service
    trap - ERR
    printf 'Mako started as mako-custom.service.\n'
else
    printf 'Mako was not started because mako-notifier, user systemd, or an active Wayland session is missing.\n'
fi
[[ -z "${backup}" ]] || printf 'Backup: %s\n' "${backup}"
printf 'Installed: %s\n' "${TARGET}"
