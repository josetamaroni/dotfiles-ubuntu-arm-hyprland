#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly TARGET_DIR="${OSD_TARGET_DIR:-${HOME}/.local/bin}"
readonly HELPERS=(volume-osd brightness-osd)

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

for command in wpctl brightnessctl notify-send; do
    command -v "${command}" >/dev/null 2>&1 || {
        printf 'Missing prerequisite: %s\nInstall with: sudo apt install brightnessctl libnotify-bin\nNothing was modified.\n' "${command}" >&2
        exit 1
    }
done
for helper in "${HELPERS[@]}"; do bash -n "${SCRIPT_DIR}/${helper}.sh"; done
if [[ "${dry_run}" == true ]]; then
    for helper in "${HELPERS[@]}"; do printf 'Would install: %s/%s\n' "${TARGET_DIR}" "${helper}"; done
    exit 0
fi

mkdir -p -- "${TARGET_DIR}"
rollback_dir="$(mktemp -d)"
recover() {
    local status=$?
    trap - ERR EXIT
    for helper in "${HELPERS[@]}"; do
        if [[ -e "${rollback_dir}/${helper}" ]]; then
            cp --preserve=mode,timestamps -- "${rollback_dir}/${helper}" "${TARGET_DIR}/${helper}"
        else
            rm -f -- "${TARGET_DIR}/${helper}"
        fi
    done
    rm -rf -- "${rollback_dir}"
    printf 'OSD helper installation failed; previous helpers were restored.\n' >&2
    exit "${status}"
}
trap 'rm -rf -- "${rollback_dir}"' EXIT
for helper in "${HELPERS[@]}"; do
    [[ ! -e "${TARGET_DIR}/${helper}" ]] || cp --preserve=mode,timestamps -- "${TARGET_DIR}/${helper}" "${rollback_dir}/${helper}"
done
trap recover ERR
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
trap - ERR
rm -rf -- "${rollback_dir}"
trap - EXIT
printf 'Installed OSD helpers in: %s\n' "${TARGET_DIR}"
