# Ubuntu ARM64 Hyprland dotfiles

A reproducible Hyprland desktop for Ubuntu 26.04 Resolute ARM64/aarch64 running on Apple Silicon through UTM. The visual direction follows Omarchy where practical, but Ubuntu compatibility and stability take priority over copying Arch-specific integrations.

## Current state

| Component | Implemented behavior |
| --- | --- |
| Hyprland | Dark Omarchy-inspired gaps, borders, rounding, opacity, blur, shadows, and animations while preserving the working UTM Wayland/OpenGL setup |
| Waybar | Compact dark bar with workspaces, active window, tray, system indicators, and Nerd Font glyphs; runs through a persistent user systemd unit when available |
| Fuzzel | Dark application launcher on `Super+D`, with `Yaru-blue` application icons |
| Icon compatibility | Yaru is the primary launcher theme; Cursor uses a local Papirus fallback and Volume Control uses Yaru's symbolic icon |
| Wallpaper | Original dark wallpaper managed by Hyprpaper; it is inspired by Omarchy rather than copied from it |
| Hyprlock | Matching blurred wallpaper, clock, date, and password field |
| Hypridle | Autostarted, inhibitor-aware idle policy: lock after 5 minutes, display off after 5.5 minutes, and suspend after 30 minutes, with lock-before-sleep and DPMS recovery |
| Mako | Autostarted dark notification theme with urgency-specific borders and persistent high-priority notifications |
| Keybindings help | Searchable Fuzzel viewer on `Super+K`, generated from Hyprland `bindd` descriptions |
| Session menu | Fuzzel session menu on `Super+Shift+E` for Lock, Suspend, Log out, Reboot, and Power off; reboot and power off require explicit confirmation |
| Application and media bindings | `Super+E` opens Nautilus, `Super+B` opens the default browser via `sensible-browser`, `Super+Shift+1..5` moves the active window and follows it to workspaces `1..5`, and media keys control MPRIS playback with `playerctl` |
| Window navigation | Focus tiled windows with `Super+Arrow`; swap the active tiled window with `Super+Shift+Arrow` |
| Screenshots and clipboard | Region capture and Swappy annotation on `Super+Shift+S`; text-only, session-scoped Cliphist picker on `Super+Shift+V`; clear operation on `Super+Shift+Delete`; watcher starts at each Hyprland session |
| Volume and brightness OSD | Media keys adjust PipeWire output with a safe 100% cap and show replaceable Mako progress notifications; brightness reports unsupported UTM backlights without changing anything |
| Wayland portals | Hyprland handles ScreenCast, Screenshot, and GlobalShortcuts; GTK handles FileChooser while PipeWire/WirePlumber transport shared video |

## Operator flow

Supported production installation target: Ubuntu 26.04 Resolute on ARM64/aarch64. Other Ubuntu releases, including 24.04 Noble, fail closed; `--force-unsupported` may show their non-mutating plan only.

1. Inspect the plan first with `./install.sh --dry-run`.
2. Stage packages and static components with `./install.sh --apply`; this does not produce a complete desktop and does not install the final Hyprland configuration.
3. Complete runtime components and install the final Hyprland configuration with `./install.sh --apply --activate-runtime`. Existing apply scripts perform their immediate restart or activation behavior when an eligible session is available; the final configuration applies to the current or next Hyprland session.
4. On unsupported hosts, `--force-unsupported` is planner-only: it prints the plan, but it does not unlock mutation.
5. After installation, verify the manual checks: Hyprlock PAM/unlock flow, UTM suspend/resume, Chromium/Electron screen sharing, the session menu, and the daily bindings for app launch, window movement, screenshots, clipboard, media, volume, and brightness.
6. JetBrainsMono Nerd Font remains unresolved/manual; install or map a fallback font before treating the glyph coverage as complete.

`install.sh` still starts in planner mode. `--apply` is the explicit package and static-component staging path; `--apply --activate-runtime` then applies every managed runtime configuration and installs the final Hyprland configuration last. The static sequence installs the session-menu and OSD helper files, but never invokes their user-action commands. The lower-level apply scripts validate inputs where possible, create timestamped backups, and stop on the first failure. Apply progress is journaled at `$XDG_STATE_HOME/ubuntu-arm64-hyprland/install-state.log`, or `$HOME/.local/state/ubuntu-arm64-hyprland/install-state.log` when `XDG_STATE_HOME` is unset; inspect it after a failure, correct the reported issue, and rerun the appropriate installation command to idempotently apply its sequence. The installer does not remove packages to roll back a partial run. Final Hyprland installation uses an initial-install guard: it creates an absent target or accepts identical managed content, but refuses a divergent existing target unless `--force` is intentionally used. Reload Hyprland manually after reviewing the output with `hyprctl reload`.

`bootstrap.sh` is a thin compatibility wrapper for first entry only: it checks that the sibling `install.sh` exists and is executable, then hands off to it with the original arguments.

### Manual checks to keep

- Hyprlock PAM unlock flow and appearance.
- UTM suspend/resume behavior.
- Chromium/Electron screen sharing and file chooser routing.
- Session menu actions.
- Daily bindings: app launch, workspace moves, focus/swap, screenshots, clipboard, media, volume, and brightness.

### Notes

- Screenshots, clipboard history, portal routing, and OSD behavior remain privacy-sensitive manual checks.
- JetBrainsMono Nerd Font is still a manual/unresolved asset gap.
