#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly APPLY="${ROOT}/scripts/apply-wayland-portal.sh"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT

home="${SANDBOX}/home"
target="${home}/.config/xdg-desktop-portal/hyprland-portals.conf"
fake_bin="${SANDBOX}/bin"
mkdir -p -- "${fake_bin}" "$(dirname -- "${target}")"
printf 'old portal config\n' >"${target}"

cat >"${fake_bin}/dpkg-query" <<'EOF'
#!/usr/bin/env bash
printf 'install ok installed'
EOF
cat >"${fake_bin}/dbus-update-activation-environment" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >'${SANDBOX}/dbus-call'
EOF
cat >"${fake_bin}/systemctl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>'${SANDBOX}/systemctl-calls'
exit 0
EOF
chmod +x "${fake_bin}"/*

PATH="${fake_bin}:${PATH}" HOME="${home}" XDG_CURRENT_DESKTOP=Hyprland WAYLAND_DISPLAY=wayland-test XDG_SESSION_TYPE=wayland "${APPLY}" --dry-run >/dev/null
grep -q '^old portal config$' "${target}"

PATH="${fake_bin}:${PATH}" HOME="${home}" XDG_CURRENT_DESKTOP=Hyprland WAYLAND_DISPLAY=wayland-test XDG_SESSION_TYPE=wayland "${APPLY}" >/dev/null
grep -Fqx 'org.freedesktop.impl.portal.ScreenCast=hyprland' "${target}"
grep -Fqx 'org.freedesktop.impl.portal.FileChooser=gtk' "${target}"
grep -Fq -- '--systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE' "${SANDBOX}/dbus-call"
grep -Fq -- '--user restart xdg-desktop-portal-hyprland.service xdg-desktop-portal-gtk.service xdg-desktop-portal.service' "${SANDBOX}/systemctl-calls"
[[ "$(find "$(dirname -- "${target}")" -name 'hyprland-portals.conf.backup.*' | wc -l)" -eq 1 ]]

PATH="${fake_bin}:${PATH}" HOME="${home}" XDG_CURRENT_DESKTOP=Hyprland WAYLAND_DISPLAY=wayland-test XDG_SESSION_TYPE=wayland "${APPLY}" >/dev/null
[[ "$(find "$(dirname -- "${target}")" -name 'hyprland-portals.conf.backup.*' | wc -l)" -eq 1 ]]

printf 'PASS: Wayland portal apply is explicit, idempotent, and session-scoped\n'

# A failed first activation must not leave a new config behind.
rm -f -- "${target}"
cat >"${fake_bin}/systemctl" <<'EOF'
#!/usr/bin/env bash
[[ "$*" != *' restart '* ]]
EOF
chmod +x "${fake_bin}/systemctl"
if PATH="${fake_bin}:${PATH}" HOME="${home}" XDG_CURRENT_DESKTOP=Hyprland WAYLAND_DISPLAY=wayland-test XDG_SESSION_TYPE=wayland "${APPLY}" >/dev/null 2>&1; then
    printf 'Apply unexpectedly succeeded after portal restart failure\n' >&2
    exit 1
fi
[[ ! -e "${target}" ]]

# A DBus environment import failure must also remove a first installation and
# attempt runtime recovery against the prior (absent) preference.
cat >"${fake_bin}/dbus-update-activation-environment" <<EOF
#!/usr/bin/env bash
count_file='${SANDBOX}/dbus-failure-count'
count=0
[[ ! -e "\${count_file}" ]] || count="\$(cat "\${count_file}")"
printf '%s\n' "\$((count + 1))" >"\${count_file}"
exit 1
EOF
cat >"${fake_bin}/systemctl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>'${SANDBOX}/dbus-recovery-systemctl'
exit 0
EOF
chmod +x "${fake_bin}"/*
if PATH="${fake_bin}:${PATH}" HOME="${home}" XDG_CURRENT_DESKTOP=Hyprland WAYLAND_DISPLAY=wayland-test XDG_SESSION_TYPE=wayland "${APPLY}" >/dev/null 2>&1; then
    printf 'Apply unexpectedly succeeded after DBus import failure\n' >&2
    exit 1
fi
[[ ! -e "${target}" ]]
[[ "$(cat "${SANDBOX}/dbus-failure-count")" -eq 2 ]]
grep -Fq -- '--user restart xdg-desktop-portal-hyprland.service xdg-desktop-portal-gtk.service xdg-desktop-portal.service' "${SANDBOX}/dbus-recovery-systemctl"

# A health-check failure after a successful restart must restore an exact
# pre-existing config, then restart the runtime against that restored state.
printf 'exact prior portal config\n' >"${target}"
cp -- "${target}" "${SANDBOX}/expected-prior"
cat >"${fake_bin}/dbus-update-activation-environment" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat >"${fake_bin}/systemctl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>'${SANDBOX}/health-systemctl'
if [[ "\$*" == *' is-active '* ]]; then
    exit 1
fi
exit 0
EOF
chmod +x "${fake_bin}"/*
if PATH="${fake_bin}:${PATH}" HOME="${home}" XDG_CURRENT_DESKTOP=Hyprland WAYLAND_DISPLAY=wayland-test XDG_SESSION_TYPE=wayland "${APPLY}" >/dev/null 2>&1; then
    printf 'Apply unexpectedly succeeded after portal health failure\n' >&2
    exit 1
fi
cmp --silent "${SANDBOX}/expected-prior" "${target}"
[[ "$(grep -Fc -- '--user restart xdg-desktop-portal-hyprland.service xdg-desktop-portal-gtk.service xdg-desktop-portal.service' "${SANDBOX}/health-systemctl")" -eq 2 ]]
