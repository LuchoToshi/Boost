# Changelog

## 1.0.0, 2026-12-14

Brightness Boost 1.0.0 and Sound Boost 1.0.0 merged into one app.

### Added

- One menu bar icon: outline bolt when idle, filled sun and/or speaker for what is boosted.
- Popover with Display and Sound tabs, a dot on the tab that is active, Control Center style tiles.
- Sound overview tile: volume, boost and output device, with a gauge that shows the boost on top of the volume.
- Reset All for display and sound at once. One launch-at-login setting.
- `--display <command>`, `--sound <command>` and a new `--render` for both tabs.

### Removed

- The separate Brightness Boost and Sound Boost apps (moved to the Trash).
- Test hooks `-TestPreset`, `-TestVolume`, `-TestUI` and `--display --render`.
