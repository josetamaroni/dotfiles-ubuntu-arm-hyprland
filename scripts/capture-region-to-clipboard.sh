#!/usr/bin/env bash
set -euo pipefail

for command in grim slurp swappy; do
    command -v "${command}" >/dev/null 2>&1 || { printf 'Missing command: %s\n' "${command}" >&2; exit 1; }
done

geometry="$(slurp)" || exit 0
[[ -n "${geometry}" ]] || exit 0
grim -g "${geometry}" - | swappy -f -
