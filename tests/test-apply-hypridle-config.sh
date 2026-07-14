#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly APPLY="${ROOT}/scripts/apply-hypridle-config.sh"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT

home="${SANDBOX}/home"
target="${home}/.config/hypr/hypridle.conf"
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
    grep -Fqx 'Usage: apply-hypridle-config.sh [--dry-run]' <<<"${output}"
}

assert_usage_error --unknown
assert_usage_error --dry-run extra

HOME="${home}" WAYLAND_DISPLAY= HYPRLAND_INSTANCE_SIGNATURE= "${APPLY}" --dry-run >/dev/null
grep -q '^previous config$' "${target}"

HOME="${home}" WAYLAND_DISPLAY= HYPRLAND_INSTANCE_SIGNATURE= "${APPLY}" >/dev/null
grep -Fq 'before_sleep_cmd = loginctl lock-session' "${target}"
grep -Fq 'lock_cmd = pgrep -u "$(id -u)" -x hyprlock >/dev/null || hyprlock' "${target}"
grep -Fq 'on-timeout = hyprctl dispatch dpms off' "${target}"
grep -Fq 'on-resume = hyprctl dispatch dpms on' "${target}"
grep -Fq 'on-timeout = systemctl suspend' "${target}"
[[ "$(grep -c '^listener {' "${target}")" -eq 3 ]]
backups=("${target}".backup.*)
[[ ${#backups[@]} -eq 1 ]]
grep -q '^previous config$' "${backups[0]}"

HOME="${home}" WAYLAND_DISPLAY= HYPRLAND_INSTANCE_SIGNATURE= "${APPLY}" >/dev/null
backups=("${target}".backup.*)
[[ ${#backups[@]} -eq 1 ]]

# A failed replacement must restore both the previous config and active daemon.
fake_bin="${SANDBOX}/bin"
state="${SANDBOX}/runtime-state"
mkdir -p -- "${fake_bin}"
printf 'old active config\n' >"${target}"
printf 'active\n' >"${state}"
for command in hypridle hyprlock hyprctl loginctl; do
    cat >"${fake_bin}/${command}" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
done
cat >"${fake_bin}/systemctl" <<EOF
#!/usr/bin/env bash
case "\$*" in
    *show-environment*) exit 0 ;;
    *is-active*) [[ "\$(cat '${state}')" == active ]] ;;
    *stop*) printf 'inactive\n' >'${state}' ;;
esac
EOF
cat >"${fake_bin}/systemd-run" <<EOF
#!/usr/bin/env bash
count_file='${SANDBOX}/systemd-run-count'
count=0
[[ ! -e "\${count_file}" ]] || count="\$(cat "\${count_file}")"
count=\$((count + 1))
printf '%s\n' "\${count}" >"\${count_file}"
if [[ "\${count}" -eq 1 ]]; then
    exit 1
fi
printf 'active\n' >'${state}'
EOF
cat >"${fake_bin}/pkill" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "${fake_bin}"/*

if PATH="${fake_bin}:${PATH}" HOME="${home}" WAYLAND_DISPLAY=wayland-test \
    HYPRLAND_INSTANCE_SIGNATURE=test HYPRIDLE_BIN=hypridle "${APPLY}" >/dev/null 2>&1; then
    printf 'Apply unexpectedly succeeded after replacement startup failure\n' >&2
    exit 1
fi
grep -q '^old active config$' "${target}"
[[ "$(cat "${state}")" == active ]]
[[ "$(cat "${SANDBOX}/systemd-run-count")" -eq 2 ]]

# A compositor-owned daemon (not the custom service) must also be recovered.
printf 'old compositor config\n' >"${target}"
printf 'inactive\n' >"${state}"
rm -f -- "${SANDBOX}/systemd-run-count"
cat >"${fake_bin}/pgrep" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == '-x hypridle' ]]
EOF
cat >"${fake_bin}/hypridle" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>'${SANDBOX}/direct-hypridle.log'
exit 0
EOF
cat >"${fake_bin}/systemd-run" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "${fake_bin}/pgrep" "${fake_bin}/hypridle" "${fake_bin}/systemd-run"
if PATH="${fake_bin}:${PATH}" HOME="${home}" WAYLAND_DISPLAY=wayland-test \
    HYPRLAND_INSTANCE_SIGNATURE=test HYPRIDLE_BIN=hypridle "${APPLY}" >/dev/null 2>&1; then
    printf 'Apply unexpectedly succeeded after compositor-owned replacement failure\n' >&2
    exit 1
fi
grep -q '^old compositor config$' "${target}"
for _ in {1..20}; do [[ -s "${SANDBOX}/direct-hypridle.log" ]] && break; sleep 0.05; done
grep -q -- "-c ${target}" "${SANDBOX}/direct-hypridle.log"

printf 'PASS: Hypridle restores prior config and service- or compositor-owned daemon after failure\n'
