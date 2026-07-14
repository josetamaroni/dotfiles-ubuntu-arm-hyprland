#!/usr/bin/env bash
set -euo pipefail

readonly FUZZEL_BIN="${FUZZEL_BIN:-fuzzel}"
readonly HYPRLOCK_BIN="${HYPRLOCK_BIN:-hyprlock}"
readonly HYPRCTL_BIN="${HYPRCTL_BIN:-hyprctl}"
readonly SYSTEMCTL_BIN="${SYSTEMCTL_BIN:-systemctl}"

command -v "${FUZZEL_BIN}" >/dev/null 2>&1 || { printf 'Missing command: %s\n' "${FUZZEL_BIN}" >&2; exit 1; }

require_command() {
    local action_label="$1"
    local command="$2"

    command -v "${command}" >/dev/null 2>&1 || {
        printf 'Selected action unavailable: %s requires %s\n' "${action_label}" "${command}" >&2
        exit 1
    }
}

choose() {
    printf '%s\n' "$@" | "${FUZZEL_BIN}" --dmenu --prompt='Session  ' --placeholder='Select an action…' --lines=5 --width=26
}

confirm() {
    local action_label="$1"
    local selection
    selection="$(printf 'Cancel\nConfirm\n' | "${FUZZEL_BIN}" --dmenu --prompt='Confirm  ' --placeholder="Confirm ${action_label}…" --lines=2 --width=28)" || return 1
    [[ "${selection}" == 'Confirm' ]]
}

action="$(choose Lock Suspend 'Log out' Reboot 'Power off')" || exit 0
[[ -n "${action}" ]] || exit 0

case "${action}" in
    Lock)
        require_command 'Lock' "${HYPRLOCK_BIN}"
        "${HYPRLOCK_BIN}"
        ;;
    Suspend)
        require_command 'Suspend' "${SYSTEMCTL_BIN}"
        "${SYSTEMCTL_BIN}" suspend
        ;;
    'Log out')
        if confirm 'log out'; then
            require_command 'Log out' "${HYPRCTL_BIN}"
            "${HYPRCTL_BIN}" dispatch exit
        fi
        ;;
    Reboot)
        if confirm 'reboot'; then
            require_command 'Reboot' "${SYSTEMCTL_BIN}"
            "${SYSTEMCTL_BIN}" reboot
        fi
        ;;
    'Power off')
        if confirm 'power off'; then
            require_command 'Power off' "${SYSTEMCTL_BIN}"
            "${SYSTEMCTL_BIN}" poweroff
        fi
        ;;
esac
