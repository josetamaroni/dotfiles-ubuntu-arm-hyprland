#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly TMP="$(mktemp -d)"
trap 'rm -rf -- "${TMP}"' EXIT
mkdir -p "${TMP}/local" "${TMP}/system" "${TMP}/bin"
printf '<svg/>\n' >"${TMP}/cursor.svg"

cat >"${TMP}/local/cursor.desktop" <<'EOF'
[Desktop Entry]
Name=Cursor
Exec=/opt/cursor.AppImage --no-sandbox
Icon=/broken/cursor.png
Type=Application
EOF
cat >"${TMP}/system/org.pulseaudio.pavucontrol.desktop" <<'EOF'
[Desktop Entry]
Name=Volume Control
Exec=pavucontrol
Icon=multimedia-volume-control
Type=Application
EOF
cat >"${TMP}/bin/desktop-file-validate" <<'EOF'
#!/usr/bin/env bash
grep -q '^\[Desktop Entry\]$' "$1"
EOF
cat >"${TMP}/bin/update-desktop-database" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "${TMP}/bin/"*

PATH="${TMP}/bin:${PATH}" APPLICATIONS_DIR="${TMP}/local" SYSTEM_APPLICATIONS_DIR="${TMP}/system" \
    ICONS_DIR="${TMP}/icons" CURSOR_ICON_SOURCE="${TMP}/cursor.svg" \
    "${ROOT}/scripts/apply-launcher-icon-overrides.sh" >/dev/null
grep -qx "Icon=${TMP}/icons/cursor.svg" "${TMP}/local/cursor.desktop"
cmp --silent "${TMP}/cursor.svg" "${TMP}/icons/cursor.svg"
grep -qx 'Exec=/opt/cursor.AppImage --no-sandbox' "${TMP}/local/cursor.desktop"
grep -qx 'Icon=multimedia-volume-control-symbolic' "${TMP}/local/org.pulseaudio.pavucontrol.desktop"
grep -qx 'Exec=pavucontrol' "${TMP}/local/org.pulseaudio.pavucontrol.desktop"
[[ -n "$(find "${TMP}/local" -name 'cursor.desktop.backup.*' -print -quit)" ]]

mkdir -p "${TMP}/local-no-cursor"
optional_output="$(PATH="${TMP}/bin:${PATH}" APPLICATIONS_DIR="${TMP}/local-no-cursor" SYSTEM_APPLICATIONS_DIR="${TMP}/system" \
    ICONS_DIR="${TMP}/icons-no-cursor" CURSOR_ICON_SOURCE="${TMP}/missing-cursor.svg" \
    "${ROOT}/scripts/apply-launcher-icon-overrides.sh")"
grep -Fqx "Skipped optional override: Cursor desktop entry not found: ${TMP}/local-no-cursor/cursor.desktop" <<< "${optional_output}"
grep -qx 'Icon=multimedia-volume-control-symbolic' "${TMP}/local-no-cursor/org.pulseaudio.pavucontrol.desktop"
[[ ! -e "${TMP}/icons-no-cursor/cursor.svg" ]]
printf 'Launcher icon override tests passed.\n'
