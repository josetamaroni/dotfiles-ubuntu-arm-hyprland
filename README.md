# Ubuntu ARM64 Hyprland dotfiles

A reproducible Hyprland desktop for Ubuntu ARM64 running on Apple Silicon through UTM. Ubuntu compatibility and stability take priority over copying Arch-specific integrations.

## Implemented work units

This snapshot contains the first desktop services, keyboard navigation, screenshots, and clipboard history of nine independently reviewable desktop configuration work units. Each behavior is installed by its focused script and verified by the test shipped with that behavior.

## Verify

Run the tests present in this snapshot:

```bash
for test in tests/test-*.sh; do
  "$test"
done
```

The complete machine bootstrap remains future work; focused apply scripts intentionally fail closed when runtime dependencies are unavailable.
