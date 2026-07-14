#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "${SANDBOX}"' EXIT

mkdir -p "${SANDBOX}/bin" "${SANDBOX}/home/.config/hypr"
cat >"${SANDBOX}/bin/fuzzel" <<'EOF'
#!/usr/bin/env bash
cat >"${FUZZEL_CAPTURE}"
printf '%s\n' "$*" >"${FUZZEL_ARGS}"
EOF
chmod +x "${SANDBOX}/bin/fuzzel"
cat >"${SANDBOX}/home/.config/hypr/hyprland.conf" <<'EOF'
$mainMod = SUPER
bindd = $mainMod, Return, Open terminal, exec, foot
bindd = $mainMod SHIFT, E, Open session menu, exec, ~/.local/bin/show-session-menu
bind = $mainMod, X, exec, ignored
EOF

FUZZEL_CAPTURE="${SANDBOX}/capture" FUZZEL_ARGS="${SANDBOX}/args" \
PATH="${SANDBOX}/bin:${PATH}" HOME="${SANDBOX}/home" "${ROOT}/scripts/show-keybindings.sh"
grep -q 'Super + Return.*Open terminal' "${SANDBOX}/capture"
grep -q 'Super + SHIFT + E.*Open session menu' "${SANDBOX}/capture"
! grep -q 'ignored' "${SANDBOX}/capture"
grep -q -- '--dmenu' "${SANDBOX}/args"
grep -Fxq 'bindd = $mainMod SHIFT, E, Open session menu, exec, ~/.local/bin/show-session-menu' "${ROOT}/hypr/hyprland.conf"

grep -Fxq 'bindd = $mainMod SHIFT, left, Move window left, swapwindow, l' "${ROOT}/hypr/hyprland.conf"
grep -Fxq 'bindd = $mainMod SHIFT, right, Move window right, swapwindow, r' "${ROOT}/hypr/hyprland.conf"
grep -Fxq 'bindd = $mainMod SHIFT, up, Move window up, swapwindow, u' "${ROOT}/hypr/hyprland.conf"
grep -Fxq 'bindd = $mainMod SHIFT, down, Move window down, swapwindow, d' "${ROOT}/hypr/hyprland.conf"
duplicate_bindings="$(awk -F ',' '
    /^[[:space:]]*bindd[[:space:]]*=/ {
        modifiers = $1
        sub(/^[^=]*=[[:space:]]*/, "", modifiers)
        key = $2
        gsub(/[[:space:]]+/, " ", modifiers)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", modifiers)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", key)
        binding = tolower(modifiers "," key)
        count[binding]++
    }
    END {
        for (binding in count) {
            if (count[binding] > 1) print binding
        }
    }
' "${ROOT}/hypr/hyprland.conf")"
[[ -z "${duplicate_bindings}" ]] || {
    printf 'Duplicate described bindings found:\n%s\n' "${duplicate_bindings}" >&2
    exit 1
}

target="${SANDBOX}/home/.local/bin/show-keybindings"
HOME="${SANDBOX}/home" "${ROOT}/scripts/apply-keybindings-viewer.sh" --dry-run >/dev/null
HOME="${SANDBOX}/home" "${ROOT}/scripts/apply-keybindings-viewer.sh" >/dev/null
cmp --silent "${ROOT}/scripts/show-keybindings.sh" "${target}"
[[ -x "${target}" ]]
HOME="${SANDBOX}/home" "${ROOT}/scripts/apply-keybindings-viewer.sh" >/dev/null
compgen -G "${target}.backup.*" >/dev/null && { printf 'Idempotent apply created a backup\n' >&2; exit 1; }

printf 'PASS: described bindings render through Fuzzel, directional swaps stay collision-free, and apply is idempotent\n'
