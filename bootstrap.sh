#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly INSTALL_SH="${SCRIPT_DIR}/install.sh"

if [[ ! -e "${INSTALL_SH}" ]]; then
    printf 'Missing sibling install.sh: %s\n' "${INSTALL_SH}" >&2
    exit 1
fi

if [[ ! -x "${INSTALL_SH}" ]]; then
    printf 'Sibling install.sh is not executable: %s\n' "${INSTALL_SH}" >&2
    exit 1
fi

exec "${INSTALL_SH}" "$@"
