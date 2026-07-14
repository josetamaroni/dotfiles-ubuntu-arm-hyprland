# Contributor Guide

This repository builds a reproducible Hyprland development environment for Ubuntu 26.04 Resolute ARM64/aarch64 running on Apple Silicon through UTM.

## Working Principles

- Prefer stability and reproducibility over visual polish.
- Make small, focused changes that can be tested independently.
- Explain why each dependency or configuration is necessary.
- Keep configuration, documentation, identifiers, and comments in English.
- Avoid manual setup steps; the final environment must be reproducible through `install.sh`.

## Project Structure

| Path | Responsibility |
| --- | --- |
| `install.sh` | Idempotent installation and configuration entry point |
| `bootstrap.sh` | Thin first-entry wrapper that hands off to `install.sh` |
| `hypr/` | Hyprland configuration |
| `waybar/` | Waybar configuration and styles |
| `foot/` | Foot terminal configuration |
| `fuzzel/` | Application launcher configuration |
| `hyprpaper/` | Wallpaper configuration |
| `hyprlock/` | Lock-screen configuration |
| `scripts/` | Supporting automation scripts |
| `themes/`, `fonts/`, `wallpapers/`, `assets/` | Visual resources |
| `docs/` | Architecture, setup, and troubleshooting documentation |

Create directories only when their first meaningful file is added. Do not commit empty placeholders without a concrete need.

## Development Workflow

1. Inspect the current system and repository state.
2. Implement one coherent change.
3. Run the narrowest relevant verification.
4. Document behavior or decisions that are not obvious from the code.
5. Commit using Conventional Commits.

Use concise commit messages such as `feat(hypr): add base keybindings` or `fix(install): make package setup idempotent`. Never add AI attribution or `Co-Authored-By` trailers.

## Quality Requirements

- Shell scripts must use Bash and fail safely with clear errors.
- Installation steps must be idempotent whenever practical.
- Quote shell variables and avoid destructive defaults.
- Validate changes on Ubuntu 26.04 Resolute ARM64/aarch64; do not assume x86-only packages or binaries exist.
- Preserve the working UTM OpenGL and Wayland setup.
- Use Foot as the terminal; do not introduce Kitty without revisiting the known EGL incompatibility.
- Do not enable optional components, including Waybar media integrations, without verifying their dependencies and runtime behavior.

## Before Finishing

- Confirm the affected configuration parses or the script passes its relevant checks.
- Review the diff for unrelated changes and machine-specific secrets or paths.
- Update documentation when setup, architecture, or supported behavior changes.
