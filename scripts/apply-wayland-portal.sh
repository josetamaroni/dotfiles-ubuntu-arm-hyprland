#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
readonly SOURCE="${REPO_ROOT}/xdg-desktop-portal/hyprland-portals.conf"
readonly TARGET="${PORTAL_CONFIG_TARGET:-${HOME}/.config/xdg-desktop-portal/hyprland-portals.conf}"
readonly REQUIRED_PACKAGES=(xdg-desktop-portal xdg-desktop-portal-hyprland xdg-desktop-portal-gtk pipewire wireplumber)

usage() { printf 'Usage: %s [--dry-run]\n' "${0##*/}"; }

dry_run=false
for argument in "$@"; do
    case "${argument}" in
        --dry-run) dry_run=true ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

[[ -f "${SOURCE}" ]] || { printf 'Source config not found: %s\n' "${SOURCE}" >&2; exit 1; }
grep -Fqx 'org.freedesktop.impl.portal.ScreenCast=hyprland' "${SOURCE}" || { printf 'ScreenCast must use the Hyprland backend.\n' >&2; exit 1; }
grep -Fqx 'org.freedesktop.impl.portal.FileChooser=gtk' "${SOURCE}" || { printf 'FileChooser must use the GTK backend.\n' >&2; exit 1; }

missing=()
if command -v dpkg-query >/dev/null 2>&1; then
    for package in "${REQUIRED_PACKAGES[@]}"; do
        dpkg-query -W -f='${Status}' "${package}" 2>/dev/null | grep -Fq 'install ok installed' || missing+=("${package}")
    done
fi
if ((${#missing[@]})); then
    printf 'Missing packages: %s\n' "${missing[*]}" >&2
    printf 'Install them with: sudo apt install %s\n' "${missing[*]}" >&2
    exit 1
fi

if [[ "${dry_run}" == true ]]; then
    printf 'Source: %s\nTarget: %s\n' "${SOURCE}" "${TARGET}"
    [[ ! -f "${TARGET}" ]] || diff --unified "${TARGET}" "${SOURCE}" || true
    exit 0
fi

mkdir -p -- "$(dirname -- "${TARGET}")"
backup=''
had_target=false
[[ ! -e "${TARGET}" ]] || had_target=true
if [[ -e "${TARGET}" ]] && ! cmp --silent "${SOURCE}" "${TARGET}"; then
    backup="${TARGET}.backup.$(date -u +%Y%m%dT%H%M%SZ)"
    cp --preserve=mode,timestamps -- "${TARGET}" "${backup}"
    printf 'Backup: %s\n' "${backup}"
fi
if [[ ! -e "${TARGET}" ]] || ! cmp --silent "${SOURCE}" "${TARGET}"; then
    temporary="$(mktemp "$(dirname -- "${TARGET}")/.hyprland-portals.conf.XXXXXX")"
    trap 'rm -f -- "${temporary:-}"' EXIT
    cp -- "${SOURCE}" "${temporary}"
    chmod 0644 "${temporary}"
    mv -- "${temporary}" "${TARGET}"
    trap - EXIT
fi
printf 'Installed: %s\n' "${TARGET}"

# Portal activation must see the compositor socket and desktop identity. This
# changes only the current user manager/DBus session, never other login types.
activate_portals() {
    if command -v dbus-update-activation-environment >/dev/null 2>&1; then
        dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE || return 1
    fi
    if command -v systemctl >/dev/null 2>&1; then
        systemctl --user restart xdg-desktop-portal-hyprland.service xdg-desktop-portal-gtk.service xdg-desktop-portal.service || return 1
        systemctl --user is-active --quiet pipewire.service wireplumber.service xdg-desktop-portal-hyprland.service xdg-desktop-portal-gtk.service xdg-desktop-portal.service || return 1
    fi
}

if [[ "${XDG_CURRENT_DESKTOP:-}" == *Hyprland* ]] && [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    if ! activate_portals; then
        # Publishing and activating the preference is one transaction. Restore
        # the exact prior file state before recovering the portal processes.
            if [[ -n "${backup}" ]]; then
                cp -- "${backup}" "${TARGET}"
            elif [[ "${had_target}" == false ]]; then
                rm -f -- "${TARGET}"
            fi
        if command -v dbus-update-activation-environment >/dev/null 2>&1; then
            dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE || true
        fi
        if command -v systemctl >/dev/null 2>&1; then
            systemctl --user restart xdg-desktop-portal-hyprland.service xdg-desktop-portal-gtk.service xdg-desktop-portal.service || true
        fi
        printf 'Portal activation failed; the previous config and runtime were recovered when available.\n' >&2
        exit 1
    fi
else
    printf 'Portal config installed; log into Hyprland to activate it.\n'
fi
