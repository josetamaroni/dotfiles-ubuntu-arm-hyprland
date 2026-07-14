#!/usr/bin/env bash
set -euo pipefail

readonly APPLICATIONS_DIR="${APPLICATIONS_DIR:-${HOME}/.local/share/applications}"
readonly SYSTEM_APPLICATIONS_DIR="${SYSTEM_APPLICATIONS_DIR:-/usr/share/applications}"
readonly VALIDATOR="${DESKTOP_FILE_VALIDATE_BIN:-desktop-file-validate}"
readonly ICONS_DIR="${ICONS_DIR:-${HOME}/.local/share/icons/dotfiles-ubuntu-arm-hyprland}"
readonly CURSOR_ICON_SOURCE="${CURSOR_ICON_SOURCE:-/usr/share/icons/Papirus/64x64/apps/cursor.svg}"

command -v "${VALIDATOR}" >/dev/null 2>&1 || { printf 'Missing validator: %s\n' "${VALIDATOR}" >&2; exit 1; }
mkdir -p -- "${APPLICATIONS_DIR}"
readonly CURSOR_DESKTOP_SOURCE="${APPLICATIONS_DIR}/cursor.desktop"
readonly PAVUCONTROL_DESKTOP_SOURCE="${SYSTEM_APPLICATIONS_DIR}/org.pulseaudio.pavucontrol.desktop"

[[ -s "${PAVUCONTROL_DESKTOP_SOURCE}" ]] || { printf 'Desktop entry missing: %s\n' "${PAVUCONTROL_DESKTOP_SOURCE}" >&2; exit 1; }
if [[ -e "${CURSOR_DESKTOP_SOURCE}" ]]; then
    [[ -s "${CURSOR_DESKTOP_SOURCE}" ]] || { printf 'Desktop entry missing: %s\n' "${CURSOR_DESKTOP_SOURCE}" >&2; exit 1; }
    [[ -s "${CURSOR_ICON_SOURCE}" ]] || { printf 'Cursor fallback icon missing: %s\n' "${CURSOR_ICON_SOURCE}" >&2; exit 1; }
fi

install_override() {
    local source="$1" target="$2" icon="$3" temporary backup=''
    [[ -s "${source}" ]] || { printf 'Desktop entry missing: %s\n' "${source}" >&2; return 1; }
    temporary="$(mktemp --suffix=.desktop "${APPLICATIONS_DIR}/.desktop-override.XXXXXX")"
    awk -v icon="${icon}" 'BEGIN { changed=0 } /^Icon=/ && !changed { print "Icon=" icon; changed=1; next } { print } END { if (!changed) exit 2 }' "${source}" >"${temporary}"
    if ! "${VALIDATOR}" "${temporary}"; then
        rm -f -- "${temporary}"
        return 1
    fi
    if [[ -e "${target}" ]]; then
        backup="${target}.backup.$(date -u +%Y%m%dT%H%M%SZ)"
        cp --preserve=mode,timestamps -- "${target}" "${backup}"
    fi
    chmod 0644 "${temporary}"
    mv -- "${temporary}" "${target}"
    printf 'Installed: %s\n' "${target}"
    [[ -z "${backup}" ]] || printf 'Backup: %s\n' "${backup}"
}

if [[ -e "${CURSOR_DESKTOP_SOURCE}" ]]; then
    mkdir -p -- "${ICONS_DIR}"
    cursor_icon="${ICONS_DIR}/cursor.svg"
    if [[ -e "${cursor_icon}" ]] && ! cmp --silent "${CURSOR_ICON_SOURCE}" "${cursor_icon}"; then
        cp --preserve=mode,timestamps -- "${cursor_icon}" "${cursor_icon}.backup.$(date -u +%Y%m%dT%H%M%SZ)"
    fi
    install -m 0644 -- "${CURSOR_ICON_SOURCE}" "${cursor_icon}"
    install_override "${CURSOR_DESKTOP_SOURCE}" "${CURSOR_DESKTOP_SOURCE}" "${cursor_icon}"
else
    printf 'Skipped optional override: Cursor desktop entry not found: %s\n' "${CURSOR_DESKTOP_SOURCE}"
fi
install_override "${PAVUCONTROL_DESKTOP_SOURCE}" \
    "${APPLICATIONS_DIR}/org.pulseaudio.pavucontrol.desktop" multimedia-volume-control-symbolic

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "${APPLICATIONS_DIR}"
fi
