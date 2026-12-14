# Measurements

Taken on 2026-12-08 on one machine: MacBook Air (13-inch, M5), `Mac17,3`, macOS 27.2.1. On battery, Low Power Mode on, dim room (6 to 10 lux at the ambient sensor), True Tone on, Night Shift off.

Labels:

- **reported**: a value macOS or the display driver gives. Not checked against an instrument.
- **measured**: read back from the hardware or timed during a test.
- **estimated**: calculated from other values.

No light meter was used. Every nits value in this file is reported.

## Backlight

| What | Value | Label |
|---|---|---|
| Panel maximum | 525 nits (Apple's spec sheet says 500) | reported |
| Slider at 100%, auto-brightness on | 315 nits, 60% of the panel | reported |
| Slider at 100%, auto-brightness off | 525 nits | reported |
| Gain from boost | +210 nits, +67% | reported |
| Cap lifting after auto-brightness goes off | 5 s: 357, 400, 442, 484, 525 nits at 1 s steps | measured |
| Cap returning after auto-brightness goes on | about 5 s | measured |
| Boost slider at 50% | 420 nits, expected 420 | reported |
| Linear backlight set to 1.0 with auto-brightness left on | clamped to the cap | measured |

Cross-check with the ambient light sensor: over three A/B cycles of 42 samples each it read 8.66 lux at 315 nits and 9.12 lux at 525 nits. One of the three cycles went the other way. The sensor is built to read the room, not the screen. This is weak support and no proof.

## HDR and EDR

| What | Value | Label |
|---|---|---|
| EDR potential headroom | 2.0x | reported |
| EDR headroom with SDR white at 315 nits and an EDR layer on screen | 1.67x, which is 525 / 315 | reported |
| EDR headroom with SDR white at 525 nits | 1.0x | reported |
| HDR peak | 525 nits | reported |

HDR white and boosted SDR white are the same 525 nits. An EDR overlay gives nothing the backlight route does not already give.

## Tone curve (Visibility Boost)

| What | Value | Label |
|---|---|---|
| Gamma table at 50% input, no curve | 0.4995 | measured |
| Same, strength 0.6 (Outdoor) | 0.6255 | measured |
| Same, strength 1.0 (Maximum) | 0.6786 | measured |
| Table at 0% and at 100% input | unchanged within 0.002 | measured |
| Backlight change caused by the curve | 0 nits | reported |
| Mid-grey luminance at full strength | about +96%, assuming display gamma 2.2 | estimated |
| Table after the process dies (`kill -9`) | original again within 0.2 s, done by macOS | measured |
| Table after display sleep and wake | still applied | measured |

## True Tone and Night Shift

| What | Value | Label |
|---|---|---|
| White channel gains, True Tone on, this room | red 100%, green 83 to 86%, blue 67 to 69% | reported |
| White channel gains, True Tone off | 100% on all three after about 3 s | reported |
| White luminance True Tone holds back at the panel maximum | roughly 12 to 15% | estimated |

The estimate applies Rec. 709 luma weights to the reported gains. Below the panel maximum the driver raises the backlight limit to make up for the tint (it reported a factor of 1.30 at 315 nits). At 525 nits there is no backlight left for that. Whether the compensation is complete below the maximum was not measured. Night Shift was off during all tests; its effect on luminance is not measured.

## Sleep and wake

Probe, three runs: backlight at 525 or 420 nits with auto-brightness off, display put to sleep, then woken.

| What | Value | Label |
|---|---|---|
| Slider right after wake, no app running | 50%, 140 nits, in all three runs | measured |
| Auto-brightness setting after wake | unchanged, still off | measured |
| App at Maximum, first version | boost lost; the app read the 50% as a key press | measured |
| App at Maximum, after the fix | back at 525 nits after wake | measured |

Not tested: closing the lid, and full system sleep. Only display sleep.

## Crash recovery

`kill -9` while Maximum was active. Run on the build copy and on the copy in `/Applications`.

| Moment | State |
|---|---|
| Right after the kill | gamma table original; backlight still 525 nits; auto-brightness and True Tone still off; recovery file present |
| After relaunch | 315 nits; auto-brightness and True Tone on; recovery file gone |

## Power

On battery, alternating normal (315 nits) and boost (525 nits).

| Method | Normal | Boost | Difference | Label |
|---|---|---|---|---|
| Battery telemetry, 3 cycles of 42 samples | 10.58 W | 10.98 W | +0.4 W | measured |
| SMC system power, 4 cycles, median of cycle medians | 9.04 W | 9.56 W | +0.5 W | measured |
| SMC system power, 4 cycles, mean of cycle medians | 8.23 W | 9.60 W | +1.4 W | measured |

Background load moved between 6.5 and 14 W during the runs, more than the difference itself. Read the result as half a watt to one and a half watts. At about 9 W system load that is 5 to 15% shorter runtime while boost is on (estimated). The tone curve has no power cost.

## App resource use

| State | Memory (physical footprint) | CPU | Label |
|---|---|---|---|
| Idle, popover never opened | 13 MB | about 0% | measured |
| Popover open, no interaction | 35 MB | 0.17 s in 20 s | measured |
| Maximum active, settled | not re-measured | no measurable load; one refresh per 5 s | measured |

Timers: none while nothing is changed and the popover is closed. One refresh per 5 s while something is changed, per 1 s with the popover open, and four per second for a few seconds after a backlight change.

## Final test run

- Unit tests against a simulated display: 61 pass.
- `--selftest` on the real display: 33 checks pass. Night Shift was off, so its one check was skipped.
- The real popover controls, driven by the `-TestUI YES` launch hook: Max gave 525 nits with auto-brightness off, Reset gave 315 nits with auto-brightness on, Boost at 50% gave 420 nits, Visibility Boost changed the gamma table, every preset applied.
- Login item: register and unregister both succeeded from the installed app.
