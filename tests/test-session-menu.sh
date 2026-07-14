#!/usr/bin/env bash
set -euo pipefail

readonly ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly MENU="${ROOT}/scripts/show-session-menu.sh"
readonly APPLY="${ROOT}/scripts/apply-session-menu.sh"
readonly TRUSTED_PATH='/usr/bin:/bin'
PATH="${TRUSTED_PATH}"
readonly SANDBOX="$(mktemp -d)"
readonly SANDBOX_PATH="${SANDBOX}/bin:${TRUSTED_PATH}"
readonly APPLY_TARGET="${SANDBOX}/home/.local/bin/show-session-menu"
readonly REAL_MV="$(PATH="${TRUSTED_PATH}" command -v mv)"
trap 'rm -rf -- "${SANDBOX}"' EXIT
shopt -s nullglob

mkdir -p "${SANDBOX}/bin" "${SANDBOX}/home/.local/bin"

cat >"${SANDBOX}/bin/fuzzel" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

printf '%s\n' "$*" >"${FUZZEL_ARGS_FILE}"
cat >"${FUZZEL_CAPTURE_FILE}"

selection=''
if [[ -n "${FUZZEL_QUEUE_FILE:-}" && -f "${FUZZEL_QUEUE_FILE}" ]]; then
    mapfile -t queue <"${FUZZEL_QUEUE_FILE}"
    selection="${queue[0]:-}"
    if (( ${#queue[@]} > 1 )); then
        printf '%s\n' "${queue[@]:1}" >"${FUZZEL_QUEUE_FILE}"
    else
        : >"${FUZZEL_QUEUE_FILE}"
    fi
else
    selection="${FUZZEL_SELECTION:-}"
fi

printf '%s\n' "${selection}"
EOF
chmod +x "${SANDBOX}/bin/fuzzel"

for tool in hyprlock hyprctl systemctl; do
    cat >"${SANDBOX}/bin/${tool}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

printf '%s\n' "$(basename -- "$0") $*" >>"${CALLS_FILE}"
EOF
    chmod +x "${SANDBOX}/bin/${tool}"
done

cat >"${SANDBOX}/bin/install" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

src=''
dst=''
for argument in "$@"; do
    case "${argument}" in
        --) continue ;;
        -m|0755) continue ;;
        *)
            if [[ -z "${src}" ]]; then
                src="${argument}"
            elif [[ -z "${dst}" ]]; then
                dst="${argument}"
            fi
            ;;
    esac
done
cp -- "${src}" "${dst}"
chmod 0755 "${dst}"
if [[ -n "${INSTALL_FAIL_AFTER_COPY:-}" ]]; then
    exit 1
fi
EOF
chmod +x "${SANDBOX}/bin/install"

cat >"${SANDBOX}/bin/mv" <<EOF
#!/usr/bin/env bash
set -euo pipefail

"${REAL_MV}" "\$@"
if [[ -n "\${MV_EXIT_AFTER_MOVE:-}" ]]; then
    exit "\${MV_EXIT_AFTER_MOVE}"
fi
if [[ -n "\${MV_FAIL_AFTER_MOVE:-}" ]]; then
    exit 1
fi
EOF
chmod +x "${SANDBOX}/bin/mv"

run_menu() {
    run_menu_with_hyprctl "${SANDBOX}/bin/hyprctl" "$@"
}

run_menu_with_hyprctl() {
    local hyprctl_bin=$1
    shift

    : >"${SANDBOX}/calls"
    : >"${SANDBOX}/capture"
    : >"${SANDBOX}/queue"
    printf '%s\n' "$@" >"${SANDBOX}/queue"
    FUZZEL_ARGS_FILE="${SANDBOX}/args" \
    FUZZEL_CAPTURE_FILE="${SANDBOX}/capture" \
    FUZZEL_QUEUE_FILE="${SANDBOX}/queue" \
    CALLS_FILE="${SANDBOX}/calls" \
    FUZZEL_BIN="${SANDBOX}/bin/fuzzel" \
    HYPRLOCK_BIN="${SANDBOX}/bin/hyprlock" \
    HYPRCTL_BIN="${hyprctl_bin}" \
    SYSTEMCTL_BIN="${SANDBOX}/bin/systemctl" \
    BASH_ENV= ENV= PATH="${SANDBOX_PATH}" "${MENU}"
}

run_apply() {
    local target="${APPLY_TARGET}"
    if [[ -n "${1:-}" && "${1}" != -* ]]; then
        target="$1"
        shift
    fi

    HOME="${SANDBOX}/home" \
    SESSION_MENU_TARGET="${target}" \
    BASH_ENV= ENV= PATH="${SANDBOX_PATH}" "${APPLY}" "$@"
}

run_menu ''
grep -q -- '--dmenu' "${SANDBOX}/args"
grep -q -- '--prompt=Session' "${SANDBOX}/args"
grep -Fxq 'Lock' "${SANDBOX}/capture"
grep -Fxq 'Suspend' "${SANDBOX}/capture"
grep -Fxq 'Log out' "${SANDBOX}/capture"
grep -Fxq 'Reboot' "${SANDBOX}/capture"
grep -Fxq 'Power off' "${SANDBOX}/capture"
[[ ! -s "${SANDBOX}/calls" ]]

run_menu Lock
grep -Fxq 'hyprlock ' "${SANDBOX}/calls"

run_menu Suspend
grep -Fxq 'systemctl suspend' "${SANDBOX}/calls"

run_menu 'Log out' Cancel
[[ ! -s "${SANDBOX}/calls" ]]
grep -Fxq 'Cancel' "${SANDBOX}/capture"
grep -Fxq 'Confirm' "${SANDBOX}/capture"

run_menu 'Log out' Confirm
grep -Fxq 'hyprctl dispatch exit' "${SANDBOX}/calls"

run_menu Reboot Cancel
[[ ! -s "${SANDBOX}/calls" ]]
grep -Fxq 'Cancel' "${SANDBOX}/capture"
grep -Fxq 'Confirm' "${SANDBOX}/capture"

run_menu Reboot Confirm
grep -Fxq 'systemctl reboot' "${SANDBOX}/calls"

run_menu 'Power off' Confirm
grep -Fxq 'systemctl poweroff' "${SANDBOX}/calls"
grep -Fxq 'Confirm' "${SANDBOX}/capture"

run_menu Lock
grep -Fxq 'hyprlock ' "${SANDBOX}/calls"

if run_menu_with_hyprctl "${SANDBOX}/bin/missing-hyprctl" 'Log out' Confirm >/dev/null 2>"${SANDBOX}/logout.err"; then
    printf 'Expected missing dependency to fail for Log out\n' >&2
    exit 1
fi
grep -Fxq "Selected action unavailable: Log out requires ${SANDBOX}/bin/missing-hyprctl" "${SANDBOX}/logout.err"
[[ ! -s "${SANDBOX}/calls" ]]

target="${APPLY_TARGET}"
printf 'old session menu\n' >"${target}"

run_apply --dry-run >/dev/null
run_apply >/dev/null
cmp --silent "${MENU}" "${target}"
[[ -x "${target}" ]]
backup=("${target}".backup.*)
[[ ${#backup[@]} -eq 1 ]]
cmp --silent <(printf 'old session menu\n') "${backup[0]}"

run_apply >/dev/null
backup=("${target}".backup.*)
[[ ${#backup[@]} -eq 1 ]]
[[ -e "${backup[0]}" ]]

printf 'restorable session menu\n' >"${target}"
if MV_EXIT_AFTER_MOVE=143 run_apply >/dev/null 2>"${SANDBOX}/rollback-term.err"; then
    printf 'Expected apply rollback to fail after exit 143\n' >&2
    exit 1
fi
cmp --silent <(printf 'restorable session menu\n') "${target}"
grep -Fxq 'Session menu installation failed; previous target was restored.' "${SANDBOX}/rollback-term.err"

printf 'interruptible session menu\n' >"${target}"
if MV_EXIT_AFTER_MOVE=130 run_apply >/dev/null 2>"${SANDBOX}/rollback-int.err"; then
    printf 'Expected apply rollback to fail after exit 130\n' >&2
    exit 1
fi
cmp --silent <(printf 'interruptible session menu\n') "${target}"
grep -Fxq 'Session menu installation failed; previous target was restored.' "${SANDBOX}/rollback-int.err"

printf 'err-path session menu\n' >"${target}"
if INSTALL_FAIL_AFTER_COPY=1 run_apply >/dev/null 2>"${SANDBOX}/rollback-err.err"; then
    printf 'Expected apply rollback to fail after install error\n' >&2
    exit 1
fi
cmp --silent <(printf 'err-path session menu\n') "${target}"
grep -Fxq 'Session menu installation failed; previous target was restored.' "${SANDBOX}/rollback-err.err"

chmod 0644 "${target}"
run_apply >/dev/null
cmp --silent "${MENU}" "${target}"
[[ -x "${target}" ]]

symlink_target="${SANDBOX}/home/.local/bin/show-session-menu.link"
symlink_referent="${SANDBOX}/home/.local/bin/show-session-menu.referent"
printf 'symlink referent\n' >"${symlink_referent}"
ln -s -- "${symlink_referent}" "${symlink_target}"
original_symlink_destination="$(readlink -- "${symlink_target}")"
if run_apply "${symlink_target}" >/dev/null 2>"${SANDBOX}/symlink.err"; then
    printf 'Expected apply to refuse symlink target\n' >&2
    exit 1
fi
[[ -L "${symlink_target}" ]]
[[ "$(readlink -- "${symlink_target}")" == "${original_symlink_destination}" ]]
cmp --silent <(printf 'symlink referent\n') "${symlink_referent}"
grep -Fxq "Refusing to replace symlink target: ${symlink_target}" "${SANDBOX}/symlink.err"

printf 'PASS: session menu actions map correctly, destructive actions require confirmation, dependency checks are per-action, and apply repairs executable mode with rollback protection\n'
