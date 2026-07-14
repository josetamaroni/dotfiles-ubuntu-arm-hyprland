#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly TARGET_DIR="${CAPTURE_CLIPBOARD_TARGET_DIR:-${HOME}/.local/bin}"
readonly SWAPPY_SOURCE="${SCRIPT_DIR}/../swappy/config"
readonly SWAPPY_TARGET="${SWAPPY_CONFIG_TARGET:-${XDG_CONFIG_HOME:-${HOME}/.config}/swappy/config}"
readonly HELPERS=(capture-region-to-clipboard show-clipboard-history clear-clipboard-history watch-clipboard-history)
readonly MANAGED_CACHE_HOME="${CLIPHIST_CACHE_HOME:-${XDG_CACHE_HOME:-${HOME}/.cache}/hyprland-dotfiles}"
readonly PROCESS_ROOT="${CLIPHIST_PROCESS_ROOT:-/proc}"

usage() {
    printf 'Usage: %s [--dry-run]\n' "${0##*/}"
}

direct_watcher_exists() {
    local process_arguments pid

    command -v pgrep >/dev/null 2>&1 || return 1
    while IFS= read -r pid; do
        [[ "${pid}" =~ ^[0-9]+$ ]] || continue
        [[ -r "${PROCESS_ROOT}/${pid}/cmdline" ]] || continue
        process_arguments="$(tr '\000' '\n' <"${PROCESS_ROOT}/${pid}/cmdline")" || continue
        grep -Fqx -- "${TARGET_DIR}/watch-clipboard-history" <<<"${process_arguments}" && return 0
    done < <(pgrep -u "$(id -u)" -f -- 'watch-clipboard-history' || true)

    return 1
}

dry_run=false
case "${1:-}" in
    '') ;;
    --dry-run) dry_run=true ;;
    *) usage >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || { usage >&2; exit 2; }

for command in grim slurp swappy wl-copy wl-paste cliphist fuzzel; do
    command -v "${command}" >/dev/null 2>&1 || {
        printf 'Missing prerequisite: %s\nInstall with: sudo apt install grim slurp swappy wl-clipboard cliphist fuzzel\nNothing was modified.\n' "${command}" >&2
        exit 1
    }
done
[[ -s "${SWAPPY_SOURCE}" ]] || { printf 'Missing Swappy config: %s\n' "${SWAPPY_SOURCE}" >&2; exit 1; }
for helper in "${HELPERS[@]}"; do
    source_file="${SCRIPT_DIR}/${helper}.sh"
    [[ -s "${source_file}" ]] || { printf 'Missing helper: %s\n' "${source_file}" >&2; exit 1; }
    bash -n "${source_file}"
done

if [[ "${dry_run}" == true ]]; then
    printf 'Target directory: %s\n' "${TARGET_DIR}"
    for helper in "${HELPERS[@]}"; do printf 'Would install: %s/%s\n' "${TARGET_DIR}" "${helper}"; done
    printf 'Would install: %s\n' "${SWAPPY_TARGET}"
    exit 0
fi

rollback_dir="$(mktemp -d)"
runtime_replacement_started=false
previous_service_active=false
swappy_existed=false
recover() {
    local status=$?
    trap - ERR EXIT
    for helper in "${HELPERS[@]}"; do
        target="${TARGET_DIR}/${helper}"
        if [[ -e "${rollback_dir}/${helper}" ]]; then
            cp --preserve=mode,timestamps -- "${rollback_dir}/${helper}" "${target}"
        else
            rm -f -- "${target}"
        fi
    done
    if [[ "${swappy_existed}" == true ]]; then
        cp --preserve=mode,timestamps -- "${rollback_dir}/swappy-config" "${SWAPPY_TARGET}"
    else
        rm -f -- "${SWAPPY_TARGET}"
    fi
    if [[ "${runtime_replacement_started}" == true ]]; then
        systemctl --user stop cliphist-custom.service >/dev/null 2>&1 || true
        if [[ "${previous_service_active}" == true ]]; then
            systemd-run --user --unit=cliphist-custom --collect \
                --property=Restart=on-failure --property=RestartSec=2 \
                --setenv="WAYLAND_DISPLAY=${WAYLAND_DISPLAY}" \
                --setenv="XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
                --setenv="CLIPHIST_CACHE_HOME=${MANAGED_CACHE_HOME}" \
                "${TARGET_DIR}/watch-clipboard-history" >/dev/null || true
        fi
    fi
    rm -rf -- "${rollback_dir}"
    printf 'Clipboard helper replacement failed; the previous helpers%s were restored.\n' \
        "$([[ "${previous_service_active}" == true ]] && printf ' and watcher' || true)" >&2
    exit "${status}"
}
trap 'rm -rf -- "${rollback_dir}"' EXIT

# Snapshot every managed target before the first fallible mutation. Recovery must
# never infer prior state from how far an installation happened to progress.
for helper in "${HELPERS[@]}"; do
    target="${TARGET_DIR}/${helper}"
    [[ ! -e "${target}" ]] || cp --preserve=mode,timestamps -- "${target}" "${rollback_dir}/${helper}"
done
if [[ -e "${SWAPPY_TARGET}" ]]; then
    swappy_existed=true
    cp --preserve=mode,timestamps -- "${SWAPPY_TARGET}" "${rollback_dir}/swappy-config"
fi

trap recover ERR
mkdir -p -- "${TARGET_DIR}"
for helper in "${HELPERS[@]}"; do
    source_file="${SCRIPT_DIR}/${helper}.sh"
    target="${TARGET_DIR}/${helper}"
    if [[ -e "${target}" ]] && ! cmp --silent -- "${source_file}" "${target}"; then
        cp --preserve=mode,timestamps -- "${target}" "${target}.backup.$(date -u +%Y%m%dT%H%M%SZ)"
    fi
    temporary="$(mktemp "${TARGET_DIR}/.${helper}.XXXXXX")"
    install -m 0755 -- "${source_file}" "${temporary}"
    mv -- "${temporary}" "${target}"
done

mkdir -p -- "$(dirname -- "${SWAPPY_TARGET}")"
if [[ "${swappy_existed}" == true ]]; then
    if ! cmp --silent -- "${SWAPPY_SOURCE}" "${SWAPPY_TARGET}"; then
        cp --preserve=mode,timestamps -- "${SWAPPY_TARGET}" "${SWAPPY_TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ)"
    fi
fi
swappy_temporary="$(mktemp "$(dirname -- "${SWAPPY_TARGET}")/.config.XXXXXX")"
install -m 0644 -- "${SWAPPY_SOURCE}" "${swappy_temporary}"
mv -- "${swappy_temporary}" "${SWAPPY_TARGET}"

if command -v systemd-run >/dev/null 2>&1 && command -v systemctl >/dev/null 2>&1 \
    && [[ -n "${WAYLAND_DISPLAY:-}" ]] && systemctl --user show-environment >/dev/null 2>&1; then
    systemctl --user is-active --quiet cliphist-custom.service && previous_service_active=true
    if [[ "${previous_service_active}" == false ]] && direct_watcher_exists; then
        printf 'Existing direct clipboard watcher remains active.\n'
    else
        runtime_replacement_started=true
        systemctl --user stop cliphist-custom.service >/dev/null 2>&1 || true
        systemd-run --user --unit=cliphist-custom --collect \
            --property=Restart=on-failure --property=RestartSec=2 \
            --setenv="WAYLAND_DISPLAY=${WAYLAND_DISPLAY}" \
            --setenv="XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
            --setenv="CLIPHIST_CACHE_HOME=${MANAGED_CACHE_HOME}" \
            "${TARGET_DIR}/watch-clipboard-history" >/dev/null
        sleep 1
        systemctl --user is-active --quiet cliphist-custom.service
        printf 'Clipboard watcher started as cliphist-custom.service.\n'
    fi
else
    printf 'Helpers installed; watcher was not started because user systemd or an active Wayland session is missing.\n'
fi
trap - ERR
rm -rf -- "${rollback_dir}"
trap - EXIT
printf 'Installed clipboard and screenshot helpers in: %s\n' "${TARGET_DIR}"
printf 'Installed Swappy config: %s\n' "${SWAPPY_TARGET}"
