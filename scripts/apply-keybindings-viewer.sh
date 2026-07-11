#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly SOURCE="${SCRIPT_DIR}/show-keybindings.sh"
readonly TARGET="${KEYBINDINGS_VIEWER_TARGET:-${HOME}/.local/bin/show-keybindings}"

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

if [[ "${dry_run}" == true ]]; then
    printf 'Source: %s\nTarget: %s\n' "${SOURCE}" "${TARGET}"
    [[ ! -f "${TARGET}" ]] || diff --unified "${TARGET}" "${SOURCE}" || true
    exit 0
fi

mkdir -p -- "$(dirname -- "${TARGET}")"
if [[ -e "${TARGET}" ]] && ! cmp --silent "${SOURCE}" "${TARGET}"; then
    backup="${TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ)"
    cp --preserve=mode,timestamps -- "${TARGET}" "${backup}"
    printf 'Backup: %s\n' "${backup}"
fi
temporary="$(mktemp "$(dirname -- "${TARGET}")/.show-keybindings.XXXXXX")"
trap 'rm -f -- "${temporary}"' EXIT
install -m 0755 -- "${SOURCE}" "${temporary}"
mv -- "${temporary}" "${TARGET}"
trap - EXIT
printf 'Installed: %s\n' "${TARGET}"
