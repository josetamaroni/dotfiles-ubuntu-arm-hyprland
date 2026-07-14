#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
readonly SOURCE="${REPO_ROOT}/hypr/hyprland.conf"
readonly BASELINE="${REPO_ROOT}/hypr/baseline.conf"
readonly TARGET="${HYPR_CONFIG_TARGET:-${HOME}/.config/hypr/hyprland.conf}"
readonly HYPRLAND_BIN="${HYPRLAND_BIN:-Hyprland}"

usage() {
    printf 'Usage: %s [--dry-run] [--initial-install] [--force]\n' "${0##*/}"
}

dry_run=false
initial_install=false
force=false
for argument in "$@"; do
    case "${argument}" in
        --dry-run) dry_run=true ;;
        --initial-install) initial_install=true ;;
        --force) force=true ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

if [[ "${initial_install}" == true && "${force}" == true ]]; then
    printf '%s\n' '--initial-install and --force cannot be combined.' >&2
    exit 2
fi

[[ -f "${SOURCE}" ]] || { printf 'Source config not found: %s\n' "${SOURCE}" >&2; exit 1; }
[[ -f "${BASELINE}" ]] || { printf 'Baseline config not found: %s\n' "${BASELINE}" >&2; exit 1; }
command -v "${HYPRLAND_BIN}" >/dev/null 2>&1 || {
    printf 'Hyprland validator not found: %s\n' "${HYPRLAND_BIN}" >&2
    exit 1
}
"${HYPRLAND_BIN}" --verify-config --config "${SOURCE}" >/dev/null || {
    printf 'Candidate config is invalid; target was not modified.\n' >&2
    exit 1
}

if [[ "${force}" == false ]]; then
    if [[ "${initial_install}" == true ]]; then
        if [[ -e "${TARGET}" || -L "${TARGET}" ]] && ! cmp --silent "${SOURCE}" "${TARGET}"; then
            printf 'Refusing initial installation of %s: an existing target differs from managed content.\n' "${TARGET}" >&2
            printf 'Review the diff and preserve machine-specific settings. Use --force only for an intentional full replacement.\n' >&2
            exit 1
        fi
    elif [[ ! -f "${TARGET}" ]] || { ! cmp --silent "${BASELINE}" "${TARGET}" && ! cmp --silent "${SOURCE}" "${TARGET}"; }; then
        printf 'Refusing to replace %s: it does not match the captured baseline.\n' "${TARGET}" >&2
        printf 'Review the diff and preserve machine-specific settings. Use --force only for an intentional full replacement.\n' >&2
        exit 1
    fi
fi

if [[ "${dry_run}" == true ]]; then
    printf 'Source: %s\nTarget: %s\n' "${SOURCE}" "${TARGET}"
    if [[ -f "${TARGET}" ]]; then
        diff --unified "${TARGET}" "${SOURCE}" || true
    else
        printf 'Target does not exist; --initial-install or --force is required to create it.\n'
    fi
    exit 0
fi

if [[ "${initial_install}" == true ]] && [[ -e "${TARGET}" || -L "${TARGET}" ]]; then
    printf 'Already installed: %s\n' "${TARGET}"
    exit 0
fi

mkdir -p -- "$(dirname -- "${TARGET}")"
if [[ -e "${TARGET}" ]]; then
    backup="${TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ)"
    counter=0
    while [[ -e "${backup}" ]]; do
        ((counter += 1))
        backup="${TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ).${counter}"
    done
    cp --preserve=mode,timestamps -- "${TARGET}" "${backup}"
    printf 'Backup: %s\n' "${backup}"
fi

temporary="$(mktemp "$(dirname -- "${TARGET}")/.hyprland.conf.XXXXXX")"
trap 'rm -f -- "${temporary}"' EXIT
cp -- "${SOURCE}" "${temporary}"
chmod --reference="${SOURCE}" "${temporary}"
mv -- "${temporary}" "${TARGET}"
trap - EXIT
printf 'Installed: %s\n' "${TARGET}"
