#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly APPLY="${ROOT}/scripts/apply-fuzzel-config.sh"
readonly TMP="$(mktemp -d)"
trap 'rm -rf -- "${TMP}"' EXIT

fake_bin="${TMP}/bin"
target="${TMP}/config/fuzzel.ini"
mkdir -p -- "${fake_bin}" "$(dirname -- "${target}")"
cat >"${fake_bin}/fuzzel" <<'EOF'
#!/usr/bin/env bash
[[ "${FAKE_FUZZEL_FAIL:-0}" != 1 ]]
EOF
chmod +x "${fake_bin}/fuzzel"

run_apply() {
    PATH="${fake_bin}:${PATH}" FUZZEL_BIN=fuzzel FUZZEL_CONFIG_TARGET="${target}" "${APPLY}" "$@"
}

assert_usage_error() {
    local output status
    if output="$(run_apply "$@" 2>&1)"; then
        printf 'Expected argument rejection: %s\n' "$*" >&2
        exit 1
    else
        status=$?
    fi
    [[ "${status}" -eq 2 ]]
    grep -Fqx 'Usage: apply-fuzzel-config.sh [--dry-run]' <<<"${output}"
}

assert_usage_error --unknown
assert_usage_error --dry-run extra

printf 'original\n' >"${target}"
run_apply --dry-run >/dev/null
grep -qx original "${target}"

if FAKE_FUZZEL_FAIL=1 run_apply >/dev/null 2>&1; then
    printf 'Expected invalid candidate validation to fail.\n' >&2
    exit 1
fi
grep -qx original "${target}"
[[ -z "$(find "$(dirname -- "${target}")" -name 'fuzzel.ini.backup.*' -print -quit)" ]]

run_apply >/dev/null
cmp --silent "${ROOT}/fuzzel/fuzzel.ini" "${target}"
backup="$(find "$(dirname -- "${target}")" -name 'fuzzel.ini.backup.*' -print -quit)"
[[ -n "${backup}" ]]
grep -qx original "${backup}"

printf 'Fuzzel apply tests passed.\n'
