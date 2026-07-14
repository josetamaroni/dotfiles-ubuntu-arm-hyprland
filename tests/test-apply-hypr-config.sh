#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly APPLY="${ROOT}/scripts/apply-hypr-config.sh"
readonly EXPECTED="${ROOT}/hypr/hyprland.conf"
readonly BASELINE="${ROOT}/hypr/baseline.conf"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT
shopt -s nullglob

target="${SANDBOX}/home/.config/hypr/hyprland.conf"
mkdir -p -- "$(dirname -- "${target}")"
cp "${BASELINE}" "${target}"

initial_target="${SANDBOX}/initial/.config/hypr/hyprland.conf"
HOME="${SANDBOX}/initial" "${APPLY}" --initial-install >/dev/null
cmp --silent "${EXPECTED}" "${initial_target}"
initial_backup=("${initial_target}".backup.*)
[[ ${#initial_backup[@]} -eq 0 ]]
HOME="${SANDBOX}/initial" "${APPLY}" --initial-install >/dev/null
initial_backup=("${initial_target}".backup.*)
[[ ${#initial_backup[@]} -eq 0 ]]
printf 'machine-specific initial setting\n' > "${initial_target}"
if HOME="${SANDBOX}/initial" "${APPLY}" --initial-install >/dev/null 2>"${SANDBOX}/initial-mismatch.err"; then
    printf 'Expected divergent initial target to fail\n' >&2
    exit 1
fi
grep -q 'Refusing initial installation' "${SANDBOX}/initial-mismatch.err"
[[ "$(cat "${initial_target}")" == 'machine-specific initial setting' ]]

dry_output="$(HOME="${SANDBOX}/home" "${APPLY}" --dry-run)"
grep -q '^Source:' <<< "${dry_output}"
grep -q '^-# Ejecutar al iniciar' <<< "${dry_output}"
cmp --silent "${BASELINE}" "${target}"

HOME="${SANDBOX}/home" "${APPLY}" >/dev/null
cmp --silent "${EXPECTED}" "${target}"
backup=("${target}".backup.*)
[[ ${#backup[@]} -eq 1 ]]
cmp --silent "${BASELINE}" "${backup[0]}"

# An already-managed target is a valid idempotent input without --force.
HOME="${SANDBOX}/home" "${APPLY}" --dry-run >/dev/null
HOME="${SANDBOX}/home" "${APPLY}" >/dev/null
cmp --silent "${EXPECTED}" "${target}"
backup=("${target}".backup.*)
[[ ${#backup[@]} -eq 2 ]]

printf 'machine-specific setting\n' > "${target}"
if HOME="${SANDBOX}/home" "${APPLY}" >/dev/null 2>"${SANDBOX}/mismatch.err"; then
    printf 'Expected baseline mismatch to fail\n' >&2
    exit 1
fi
grep -q 'does not match the captured baseline' "${SANDBOX}/mismatch.err"
[[ "$(cat "${target}")" == 'machine-specific setting' ]]

validator="${SANDBOX}/invalid-hyprland"
cat >"${validator}" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "${validator}"
if HOME="${SANDBOX}/home" HYPRLAND_BIN="${validator}" "${APPLY}" --force >/dev/null 2>"${SANDBOX}/invalid.err"; then
    printf 'Expected invalid candidate to fail\n' >&2
    exit 1
fi
grep -q 'Candidate config is invalid' "${SANDBOX}/invalid.err"
[[ "$(cat "${target}")" == 'machine-specific setting' ]]

printf 'PASS: validation, baseline guard, and initial-install guard protect targets; managed re-apply is idempotent without force\n'
