# Technical plan

Written 2026-12-08, after the hardware inspection and the proof of concept, before the app was built.
Numbers and test logs are in [measurements.md](measurements.md). Sources are in [research.md](research.md).

## What the hardware allows

- MacBook Air (13-inch, M5), `Mac17,3`, macOS 27.2.1. Built-in Liquid Retina LCD, 2560x1664, 60 Hz. Not XDR, not mini-LED.
- The panel's calibrated maximum is **525 nits** (reported by the display driver; Apple markets 500).
- EDR exists but tops out at that same 525 nits (`HDRMax = PanelMax = 525`). Headroom is only there when the screen is below its maximum.
- No userland API, public or private, drives the backlight past 525 nits. Going further would mean writing raw backlight current as root. That is outside the safety rules and is not built.

## The finding that makes a real boost possible

With "Automatically adjust brightness" on, macOS scales down the top of the brightness slider in dim light and on battery (CoreBrightness calls it the Dynamic Slider). During the tests the slider at 100% gave **315 nits**, 60% of the panel.

With auto-brightness off, that cap ramps away in about five seconds and 100% gives the full **525 nits**. Two driver readings agree. The ambient light sensor read slightly more light on average, which is weak support and no proof.

So "boost" on this Mac means: unlock the range macOS holds back. In direct sunlight macOS already lifts the cap by itself, and then there is nothing extra to unlock.

## Chosen approach

| Gain | Technique | API | Why |
|---|---|---|---|
| Physical | Suspend auto-brightness, then set linear backlight between the capped and the full maximum | DisplayServices (private) | Reaches the panel maximum with zero rendering cost and exact colours |
| Physical, small | Pause True Tone and Night Shift at Maximum | CoreBrightness (private) | They hold back green and blue; at 525 nits the backlight cannot compensate |
| Software | Tone curve in the gamma table | CoreGraphics (public) | Lifts shadows and midtones under glare; white is not clipped |

### Rejected

- **EDR overlay plus gamma gain above 1.0** (the Vivid / BrightIntosh method). Tested and it works on this Air, but it ends at the same 525 nits. It needs a permanent HDR layer, keeps the compositor in EDR mode, costs battery, and relies on gamma values outside Apple's documented 0 to 1 range. No benefit over the chosen route.
- **`DisplayServicesSetLinearBrightness(1.0)` with auto-brightness left on.** Tested: macOS clamps it to the Dynamic Slider cap.
- **Turning off the Dynamic Slider through an undocumented CoreBrightness key.** Not tested. If the app died, the user would have no switch in System Settings to undo it. Auto-brightness has one.
- **Raw backlight current.** See above.

## Architecture

SwiftPM package, two targets:

- `BrightnessBoostCore` (library, no UI)
  - `Hardware/`: `HardwareInfo`, `DisplayStatus` (parsing of reported values)
  - `Brightness/`: `DisplayServices`, `CoreBrightnessClient`, `DisplayHardware` protocol, `SystemDisplayHardware`
  - `Optimization/`: `ToneCurve`, `GammaController`
  - `Settings/`: `RecoveryStore`, `OriginalState`
  - `Engine/`: `BoostEngine` (state machine), `Preset`
- `BrightnessBoost` (executable: AppKit status item, SwiftUI popover, command-line checks)

The engine talks only to the `DisplayHardware` protocol. Unit tests run it against a simulated display; the app's `--selftest` runs it against the real one.

## Reversibility and recovery

- The first change saves the original brightness, auto-brightness, True Tone and Night Shift to `~/Library/Application Support/BrightnessBoost/original-state.json`.
- Reset, the Normal preset, quit, logout and SIGTERM/SIGINT/SIGHUP restore it and delete the file.
- If the file exists at launch, the last run crashed: the app restores first, then shows a note.
- The gamma table needs no recovery: macOS resets it when the process dies (measured with SIGKILL).
- Worst case without a relaunch: auto-brightness stays off. The user can switch it back in System Settings > Displays.

## System events

- Wake and display reconfiguration: macOS resets gamma; the engine re-applies the curve and re-asserts the boost target.
- Brightness keys while boosted: the engine follows the new level; below the normal maximum it ends the boost and hands auto-brightness back.
- Auto-brightness switched on in System Settings while boosted: the engine accepts it and shows boost as off.
- Thermal state serious or critical: the engine drops the boost and refuses it until the state clears. macOS's own caps are never overridden.

## Cost

- No timers while the popover is closed and nothing is settling. 1 Hz refresh while it is open. 4 Hz for up to 8 s after a boost change.
- No Metal, no overlay window, no helper process, no network.
- Battery: the extra backlight is the cost. Measured figure in measurements.md.

## Test plan

1. Unit tests: tone-curve guarantees, status parsing, engine state machine including crash recovery, wake, thermal, external changes.
2. `--selftest` on the real display: every preset, reset, readback of backlight, gamma, auto-brightness, True Tone.
3. Crash test: `kill -9` while boosted, relaunch, verify restore.
4. Optical check with the ambient light sensor.
5. UI: offscreen render in light and dark mode, then the installed app in the menu bar.

## What changed during the build

The plan above is as written before the app existed. Testing on the real display changed four things.

- **Wake.** macOS does not reset the gamma table on display wake. It does set the brightness slider to 50%, whatever it was, when auto-brightness is off. The first version read that as a key press and ended the boost. The engine now tracks display sleep, re-asserts the boost on wake, and for ten seconds after wake puts the backlight back if macOS moves it.
- **Key presses.** A change in backlight counts as the brightness keys only after two readings in a row at the same level. One reading can be a fade in progress.
- **Boost at zero.** After boost ends, macOS needs about five seconds to lower its cap and reports a slider maximum that is too high in the meantime. The engine keeps the pre-boost maximum for that period, so the Boost slider neither disappears nor shrinks under the cursor.
- **Timers.** While something is changed the engine refreshes once per five seconds with the popover closed, to notice external changes. Unchanged and closed, there is still no timer.
