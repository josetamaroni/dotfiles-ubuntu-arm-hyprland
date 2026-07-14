#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly BOOTSTRAP="${ROOT}/bootstrap.sh"
readonly SANDBOX="$(mktemp -d)"
readonly TRUSTED_PATH='/usr/bin:/bin'
readonly SANDBOX_BIN="${SANDBOX}/bin"
readonly REPO_DIR="${SANDBOX}/repo"
readonly CALLS="${SANDBOX}/calls"
trap 'rm -rf -- "${SANDBOX}"' EXIT

mkdir -p -- "${SANDBOX_BIN}" "${REPO_DIR}"
cp -- "${BOOTSTRAP}" "${REPO_DIR}/bootstrap.sh"

cat >"${REPO_DIR}/install.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

printf '%s\n' "install:$0:$*" >>"${CALLS_FILE}"
printf '%s\n' "$#" >>"${CALLS_FILE}"
EOF
chmod 0755 "${REPO_DIR}/install.sh"

run_bootstrap() {
    local output=$1
    shift
    env -i \
        PATH="${SANDBOX_BIN}:${TRUSTED_PATH}" \
        HOME="${SANDBOX}/home" \
        BASH_ENV= ENV= LC_ALL=C \
        CALLS_FILE="${CALLS}" \
        bash "${REPO_DIR}/bootstrap.sh" "$@" >"${output}" 2>&1
}

run_bootstrap "${SANDBOX}/delegation.txt" --alpha beta
grep -Fxq "install:${REPO_DIR}/install.sh:--alpha beta" "${CALLS}"
grep -Fxq '2' "${CALLS}"

chmod 0644 "${REPO_DIR}/install.sh"
if run_bootstrap "${SANDBOX}/not-executable.txt" --dry-run; then
    printf 'Expected bootstrap to fail for non-executable install.sh\n' >&2
    exit 1
fi
grep -Fxq "Sibling install.sh is not executable: ${REPO_DIR}/install.sh" "${SANDBOX}/not-executable.txt"

rm -f -- "${REPO_DIR}/install.sh"
if run_bootstrap "${SANDBOX}/missing.txt"; then
    printf 'Expected bootstrap to fail when install.sh is missing\n' >&2
    exit 1
fi
grep -Fxq "Missing sibling install.sh: ${REPO_DIR}/install.sh" "${SANDBOX}/missing.txt"
