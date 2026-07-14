#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly SOURCE="${SCRIPT_DIR}/show-session-menu.sh"
readonly TARGET="${SESSION_MENU_TARGET:-${HOME}/.local/bin/show-session-menu}"

usage() { printf 'Usage: %s [--dry-run]\n' "${0##*/}"; }

dry_run=false
case "${1:-}" in
    '') ;;
    --dry-run) dry_run=true ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || { usage >&2; exit 2; }

[[ -f "${SOURCE}" ]] || { printf 'Source script not found: %s\n' "${SOURCE}" >&2; exit 1; }
bash -n "${SOURCE}" || { printf 'Source script is invalid; target was not modified.\n' >&2; exit 1; }

rollback_ready=false
restored=false
cleanup_done=false

cleanup() {
    [[ "${cleanup_done}" == true ]] && return 0
    cleanup_done=true
    rm -f -- "${temporary:-}"
}

restore() {
    [[ "${rollback_ready}" == true ]] || return 0
    [[ "${restored}" == true ]] && return 0
    restored=true

    if [[ -n "${backup}" ]]; then
        cp --preserve=mode,timestamps -- "${backup}" "${TARGET}"
    else
        rm -f -- "${TARGET}"
    fi
}

recover() {
    local status=$?

    trap - ERR INT TERM
    cleanup
    restore
    printf 'Session menu installation failed; previous target was restored.\n' >&2
    (( status == 0 )) && status=1
    exit "${status}"
}

finish() {
    local status=$?

    trap - ERR INT TERM EXIT
    cleanup
    if (( status != 0 )); then
        restore
    fi
    return "${status}"
}

if [[ "${dry_run}" == true ]]; then
    printf 'Source: %s\nTarget: %s\n' "${SOURCE}" "${TARGET}"
    [[ ! -f "${TARGET}" ]] || diff --unified "${TARGET}" "${SOURCE}" || true
    exit 0
fi

if [[ -L "${TARGET}" ]]; then
    printf 'Refusing to replace symlink target: %s\n' "${TARGET}" >&2
    exit 1
fi

if [[ -e "${TARGET}" ]] && cmp --silent "${SOURCE}" "${TARGET}"; then
    if [[ -x "${TARGET}" ]]; then
        printf 'Installed: %s\n' "${TARGET}"
        exit 0
    fi
fi

mkdir -p -- "$(dirname -- "${TARGET}")"
backup=''
if [[ -e "${TARGET}" ]]; then
    backup="${TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ)"
    counter=0
    while [[ -e "${backup}" ]]; do
        ((counter += 1))
        backup="${TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ).${counter}"
    done
    cp --preserve=mode,timestamps -- "${TARGET}" "${backup}"
fi

temporary="$(mktemp "$(dirname -- "${TARGET}")/.show-session-menu.XXXXXX")"
trap finish EXIT
trap recover ERR INT TERM
rollback_ready=true
install -m 0755 -- "${SOURCE}" "${temporary}"
mv -- "${temporary}" "${TARGET}"
trap - ERR INT TERM
printf 'Installed: %s\n' "${TARGET}"
