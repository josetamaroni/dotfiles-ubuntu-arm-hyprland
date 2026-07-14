# Ubuntu ARM64 Hyprland dotfiles

A reproducible Hyprland desktop for Ubuntu ARM64 running on Apple Silicon through UTM. The visual direction follows Omarchy where practical, but Ubuntu compatibility and stability take priority over copying Arch-specific integrations.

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

## Apply the configuration

Run dry-runs first, then apply each focused component:

```bash
./scripts/apply-hypr-config.sh --dry-run
./scripts/apply-hypr-config.sh

./scripts/apply-waybar-config.sh --dry-run
./scripts/apply-waybar-config.sh

./scripts/apply-fuzzel-config.sh --dry-run
./scripts/apply-fuzzel-config.sh
./scripts/apply-launcher-icon-overrides.sh

./scripts/apply-hyprpaper-config.sh --dry-run
./scripts/apply-hyprpaper-config.sh

./scripts/apply-hyprlock-config.sh --dry-run
./scripts/apply-hyprlock-config.sh

./scripts/apply-hypridle-config.sh --dry-run
./scripts/apply-hypridle-config.sh

./scripts/apply-mako-config.sh --dry-run
./scripts/apply-mako-config.sh

./scripts/apply-keybindings-viewer.sh --dry-run
./scripts/apply-keybindings-viewer.sh

./scripts/apply-capture-clipboard.sh --dry-run
./scripts/apply-capture-clipboard.sh

./scripts/apply-osd-controls.sh --dry-run
./scripts/apply-osd-controls.sh

./scripts/apply-wayland-portal.sh --dry-run
./scripts/apply-wayland-portal.sh
```

The scripts validate their inputs where a validator is available, create timestamped backups, and avoid replacing targets after a failed check. Hyprlock expects the managed wallpaper to have been installed by the Hyprpaper script first. Hypridle starts only when Hypridle, Hyprlock, Hyprctl, loginctl, systemctl, user systemd, and an active Hyprland session are available. Mako's config can be installed without the daemon, but runtime startup is skipped until Ubuntu's `mako-notifier` package is installed.

The Hyprland apply script additionally requires the active config to match `hypr/baseline.conf`. If the guard refuses the change, preserve machine-specific settings. Use `--force` only after reviewing an intentional full replacement; validation and backup still run.

Reload Hyprland after reviewing the apply output:

```bash
hyprctl reload
```

## Verify

Run the isolated apply tests; they use temporary homes and do not change the active desktop:

```bash
for test in tests/test-*.sh; do
  "$test"
done
```

The screenshot and clipboard flow requires the Ubuntu ARM64 packages Grim, Slurp, Swappy, `wl-clipboard`, Cliphist, and Fuzzel. OSD controls use the already installed PipeWire `wpctl`, `brightnessctl`, `libnotify-bin`, and Mako; no additional OSD daemon is needed. The focused apply scripts refuse to modify the active setup until every prerequisite exists. Fuzzel also expects `Yaru-blue`; the Cursor exception expects the Papirus Cursor icon. Waybar and Mako glyphs require JetBrainsMono Nerd Font or a configured Font Awesome fallback.

Wayland integration requires `xdg-desktop-portal`, `xdg-desktop-portal-hyprland`, `xdg-desktop-portal-gtk`, PipeWire, and WirePlumber. The user portal preference deliberately prevents GNOME's backend from competing for ScreenCast: Hyprland owns ScreenCast/Screenshot/GlobalShortcuts, while GTK provides the portable file chooser. The apply script imports only the active Hyprland session variables and restarts the user portal services; it does not alter GNOME sessions. `ELECTRON_OZONE_PLATFORM_HINT=auto` is scoped to Hyprland so current Electron/Chromium applications can choose native Wayland without breaking fallback sessions. Reapply the Hyprland config and log out/in before expecting that variable in newly launched applications.

### Manual visual checks

1. Confirm the wallpaper appears after restarting Hyprpaper or logging into Hyprland again.
2. Confirm Waybar remains visible and its right-side indicators render correctly.
3. Press `Super+D`; verify the dark Fuzzel theme and the Cursor and Volume Control icons.
4. Run `hyprlock` only when ready to unlock with the current user's password; verify the background, clock, prompt, and unlock flow.
5. Press `Super+K`; verify the searchable keybindings list matches the active Hyprland configuration.
6. With at least two tiled windows open, use `Super+Arrow` to change focus and `Super+Shift+Arrow` to swap the active window in that direction.
7. Run `systemctl --user status hypridle-custom.service`; then use `loginctl lock-session` to verify Hypridle invokes Hyprlock without waiting for the idle timeout. Test DPMS and suspend only after saving work in the VM.
8. After installing `mako-notifier`, run `notify-send 'Notification test' 'Mako dark theme is active'`; verify normal and critical urgency styling and that `mako-custom.service` stays active.
9. Press `Super+Shift+S`, select a region, annotate it in Swappy, then press `Ctrl+C` or the Copy button and paste the PNG into an image-aware application. Press `Escape` to cancel without changing the clipboard. Copy text, press `Super+Shift+V`, and select it in Fuzzel. Press `Super+Shift+Delete` and confirm the picker is empty.
10. Press the volume up, volume down, and mute media keys; verify the actual resulting percentage or mute state replaces the previous OSD notification. Brightness keys show an explicit unsupported message in the current UTM VM because it exposes no `/sys/class/backlight` device.
11. In a Chromium/Electron application, open a file chooser and start a screen-share picker. Confirm the GTK chooser opens and the Hyprland picker offers the virtual monitor/window. Cancel before sharing if screen content is sensitive. Check `systemctl --user status xdg-desktop-portal{,-hyprland,-gtk}.service pipewire.service wireplumber.service` after the test.

## Known limitations

- Hyprlock's real lock-screen appearance and PAM unlock flow have not yet been visually verified.
- Automatic suspend is intentionally delayed to 30 minutes and respects DBus inhibitors. UTM host/guest suspend and resume still require manual verification; save work before the first test.
- Clipboard history intentionally stores text only in its isolated `${XDG_CACHE_HOME:-~/.cache}/hyprland-dotfiles/cliphist/db`; it never wipes or reads Cliphist's normal cache. The managed database is wiped whenever its watcher starts or stops and remains readable by the current user while the session is active. Use `Super+Shift+Delete` before sharing the VM session or when sensitive text was copied. An unclean process or VM shutdown can leave the managed cache until the next watcher start.
- Screenshots are streamed from Grim into Swappy without a temporary image file. Swappy changes the clipboard only when Copy is selected; cancelling the region picker or editor leaves it unchanged. Saving explicitly from Swappy creates a file in its configured/default save location and should be treated as sensitive user data.
- The current UTM virtual display exposes no Linux backlight device. Brightness shortcuts therefore fail clearly and non-destructively; they will work automatically on systems where `brightnessctl --class=backlight` finds a controllable device.
- OSD progress uses fixed Mako replacement IDs, so repeated key presses update one notification instead of creating a stack. Volume is capped at 100% to avoid accidental amplification above the normal sink range.
- Portal service/interface checks prove backend routing and PipeWire connectivity without exposing screen contents; real application sharing remains a manual privacy-sensitive test. Older Electron builds may still require their own `--ozone-platform=wayland` flag.
- ShellCheck is not installed, so the shell scripts have focused behavioral tests but no current ShellCheck result.
- This is not yet a complete machine bootstrap: the focused apply scripts reproduce the implemented configuration, but `install.sh` still needs to declare and install all packages, fonts, themes, and services from a clean Ubuntu ARM64 system.
- Omarchy-only scripts, Walker integrations, and Arch Linux packages are intentionally excluded until an Ubuntu-safe equivalent is verified.

## Next steps

Continue with a session menu and everyday application/media bindings. Encode every proven dependency and apply step, including the portal backends, PipeWire/WirePlumber, `hypridle`, `mako-notifier`, Grim, Slurp, Swappy, `wl-clipboard`, Cliphist, `brightnessctl`, and `libnotify-bin`, in an idempotent `install.sh`.
