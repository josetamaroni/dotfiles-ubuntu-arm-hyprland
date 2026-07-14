#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
readonly SOURCE="${REPO_ROOT}/fuzzel/fuzzel.ini"
readonly TARGET="${FUZZEL_CONFIG_TARGET:-${HOME}/.config/fuzzel/fuzzel.ini}"
readonly FUZZEL_BIN="${FUZZEL_BIN:-fuzzel}"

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

[[ -s "${SOURCE}" ]] || { printf 'Source config missing or empty: %s\n' "${SOURCE}" >&2; exit 1; }
command -v "${FUZZEL_BIN}" >/dev/null 2>&1 || {
    printf 'Fuzzel validator not found: %s\n' "${FUZZEL_BIN}" >&2
    exit 1
}
"${FUZZEL_BIN}" --config="${SOURCE}" --check-config || {
    printf 'Candidate Fuzzel config is invalid; target was not modified.\n' >&2
    exit 1
}

if [[ "${dry_run}" == true ]]; then
    printf 'Source: %s\nTarget: %s\n' "${SOURCE}" "${TARGET}"
    [[ ! -e "${TARGET}" ]] || diff --unified "${TARGET}" "${SOURCE}" || true
    exit 0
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

temporary="$(mktemp "$(dirname -- "${TARGET}")/.fuzzel.ini.XXXXXX")"
restore() {
    rm -f -- "${temporary}"
    if [[ -n "${backup}" ]]; then
        cp -- "${backup}" "${TARGET}"
    else
        rm -f -- "${TARGET}"
    fi
}
trap 'restore' ERR
cp -- "${SOURCE}" "${temporary}"
chmod --reference="${SOURCE}" "${temporary}"
mv -- "${temporary}" "${TARGET}"
trap - ERR

[[ -z "${backup}" ]] || printf 'Backup: %s\n' "${backup}"
printf 'Installed: %s\n' "${TARGET}"
