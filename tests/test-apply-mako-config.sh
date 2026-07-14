#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly APPLY="${ROOT}/scripts/apply-mako-config.sh"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT

home="${SANDBOX}/home"
target="${home}/.config/mako/config"
mkdir -p -- "$(dirname -- "${target}")"
printf 'previous config\n' >"${target}"

assert_usage_error() {
    local output status
    if output="$("${APPLY}" "$@" 2>&1)"; then
        printf 'Expected argument rejection: %s\n' "$*" >&2
        exit 1
    else
        status=$?
    fi
    [[ "${status}" -eq 2 ]]
    grep -Fqx 'Usage: apply-mako-config.sh [--dry-run]' <<<"${output}"
}

assert_usage_error --unknown
assert_usage_error --dry-run extra

HOME="${home}" WAYLAND_DISPLAY= MAKO_BIN=missing-mako "${APPLY}" --dry-run >/dev/null
grep -q '^previous config$' "${target}"

HOME="${home}" WAYLAND_DISPLAY= MAKO_BIN=missing-mako "${APPLY}" >/dev/null
grep -Fq 'background-color=#1e1e2eff' "${target}"
grep -Fq 'border-radius=10' "${target}"
grep -Fq '[urgency=high]' "${target}"
backups=("${target}".backup.*)
[[ ${#backups[@]} -eq 1 ]]
grep -q '^previous config$' "${backups[0]}"

HOME="${home}" WAYLAND_DISPLAY= MAKO_BIN=missing-mako "${APPLY}" >/dev/null
backups=("${target}".backup.*)
[[ ${#backups[@]} -eq 1 ]]

# Failed startup must restore both the replaced config and prior service runtime.
fake_bin="${SANDBOX}/bin"
state="${SANDBOX}/mako-state"
command_log="${SANDBOX}/mako-commands.log"
mkdir -p -- "${fake_bin}"
printf 'previous active config\n' >"${target}"
printf 'active\n' >"${state}"
cat >"${fake_bin}/mako-test" <<EOF
#!/usr/bin/env bash
exit 0
EOF
cat >"${fake_bin}/systemctl" <<EOF
#!/usr/bin/env bash
printf 'systemctl %s\n' "\$*" >>'${command_log}'
case "\$*" in
    *show-environment*) exit 0 ;;
    *is-active*) [[ "\$(cat '${state}')" == active ]] ;;
    *stop*) printf 'inactive\n' >'${state}' ;;
esac
EOF
cat >"${fake_bin}/systemd-run" <<EOF
#!/usr/bin/env bash
printf 'systemd-run %s\n' "\$*" >>'${command_log}'
count_file='${SANDBOX}/mako-run-count'
count=0; [[ ! -e "\${count_file}" ]] || count="\$(cat "\${count_file}")"
count=\$((count + 1)); printf '%s\n' "\${count}" >"\${count_file}"
[[ "\${count}" -ne 1 ]] || exit 1
printf 'active\n' >'${state}'
EOF
cat >"${fake_bin}/pkill" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat >"${fake_bin}/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "${fake_bin}"/*
if PATH="${fake_bin}:${PATH}" HOME="${home}" WAYLAND_DISPLAY=wayland-test \
    XDG_RUNTIME_DIR="${SANDBOX}/run" MAKO_BIN=mako-test "${APPLY}" >/dev/null 2>&1; then
    printf 'Mako apply unexpectedly succeeded after startup failure\n' >&2
    exit 1
fi
grep -q '^previous active config$' "${target}"
[[ "$(cat "${state}")" == active ]]
[[ "$(cat "${SANDBOX}/mako-run-count")" -eq 2 ]]

# A previously direct-launched daemon must be recovered too.
printf 'previous direct config\n' >"${target}"
printf 'inactive\n' >"${state}"
cat >"${fake_bin}/pgrep" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == '-x mako' ]]
EOF
cat >"${fake_bin}/mako-test" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>'${SANDBOX}/direct-mako.log'
exit 0
EOF
cat >"${fake_bin}/systemd-run" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "${fake_bin}/pgrep" "${fake_bin}/mako-test" "${fake_bin}/systemd-run"
if PATH="${fake_bin}:${PATH}" HOME="${home}" WAYLAND_DISPLAY=wayland-test \
    XDG_RUNTIME_DIR="${SANDBOX}/run" MAKO_BIN=mako-test "${APPLY}" >/dev/null 2>&1; then
    printf 'Mako apply unexpectedly succeeded after direct-runtime replacement failure\n' >&2
    exit 1
fi
grep -q '^previous direct config$' "${target}"
for _ in {1..20}; do [[ -s "${SANDBOX}/direct-mako.log" ]] && break; sleep 0.05; done
grep -q -- "-c ${target}" "${SANDBOX}/direct-mako.log"

printf 'PASS: Mako apply restores prior config and service/direct runtime after startup failure\n'
