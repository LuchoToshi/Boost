# Research

Done 2026-12-08, before any code was written. Question: what do Vivid, BetterDisplay, Lunar and BrightIntosh do, and does any of it give real extra light on a MacBook Air M5?

Short answer: no. All four build on the HDR headroom of XDR panels. This Air has no such headroom at full brightness. The gain this app delivers comes from somewhere else: the cap macOS puts on the slider when auto-brightness is on. See [measurements.md](measurements.md).

Each claim below is marked. **Source** means it was read in the linked page or code. **Vendor** means a seller says so and nothing confirms it. **Local** means it was measured on the target Mac.

## What the other apps do

| App | Mechanism | Says about the Air |
|---|---|---|
| BrightIntosh (open source) | A 1x1 HDR window switches the display into EDR mode. Then either the gamma table is multiplied above 1.0, or a full-screen layer multiplies everything below it. Public APIs only. | Not supported. Its device list has no `Mac17,3`. (Source) |
| Vivid (closed) | "Enables the extra brightness range usually reserved for HDR content." No API details published. | "Not supported: ... MacBook Air ... their screens cannot go beyond their regular maximum brightness." (Source) |
| Lunar (open source) | Gamma table for dimming. XDR boost through the private MonitorPanel framework. | Full Range XDR "only works on MacBook Pro XDR screens". (Source) |
| BetterDisplay (closed) | Colour table, Metal overlay, or a native XDR preset. | "An app setting cannot add HDR brightness headroom to ordinary SDR hardware." (Source) |

No source gives a measured nits figure for any of these apps on an Air.

## Why HDR headroom does not help here

Apple's own description (WWDC 2021 session 10161, WWDC 2022 session 10113): EDR headroom is roughly the display maximum divided by the current SDR white. On a normal backlit LCD it tops out at 2x. It exists only while the screen sits below its maximum.

Local readings agree:

- Potential headroom is 2.0 in every sample.
- With SDR white at 315 nits and an HDR layer on screen, headroom is 1.67, which is 525 / 315.
- With SDR white at 525 nits, headroom is 1.0.

So an HDR trick can lift white from 315 back to 525 nits and no further. Turning auto-brightness off reaches the same 525 nits with no overlay, no HDR mode and exact colours.

## Gamma tables

- `CGSetDisplayTransferByTable` is public. Apple's header says table values belong in the range 0 to 1. Gain above 1.0 is outside that contract. (Source)
- On macOS 26.3 and 26.4 the call stopped working on M5 Pro, M5 Max and MacBook Neo. The M5 Air is not on that list. (Source: Apple Developer Forums thread 819331)
- On this Mac the table is applied, True Tone and Night Shift do not use it, and macOS restores it when the owning process dies. (Local)
- A table is active on HDR content too and can clip its highlights. BrightIntosh and BetterDisplay both warn about this. (Source) Not tested here.

A curve that keeps 0 at 0 and 1 at 1 cannot clip white. That is the shape Visibility Boost uses.

## Private APIs

All symbols below resolve on macOS 27.2.1. (Local) Signatures come from the open-source bridging headers of Lunar and MonitorControl.

| Framework | Used for |
|---|---|
| DisplayServices | Read and set the brightness slider, read and set linear backlight, read and switch auto-brightness |
| CoreBrightness, `BrightnessSystemClient` | Read nits, panel maximum, the slider cap, ambient lux |
| CoreBrightness, `CBTrueToneClient` | Read and switch True Tone |
| CoreBrightness, `CBBlueLightClient` | Read and switch Night Shift |

Not used, on purpose:

- `DisplayServicesSetDynamicSlider` and the CoreBrightness keys behind it. They might remove the cap directly. Not tried: there is no switch in System Settings to undo that if the app dies.
- CoreDisplay user-brightness calls. Lunar's author showed in 2022 that values above 1.0 do not raise the panel limit.
- Anything that needs root, such as `pmset` or raw backlight current.

## macOS 26 and 27

- 26.3: Apple blocked the preset-based native XDR upscaling that BetterDisplay and Lunar used. (Source)
- 26: auto-brightness fights third-party brightness control on built-in displays. Lunar added an option to keep it off. (Source) This app pauses it during boost for the same reason.
- 27: no report found of DisplayServices or CoreBrightness symbols being removed. No new public brightness or EDR API found. The macOS 27 release notes were not read.

## Open questions from the research, and what settled them

| Question | Outcome |
|---|---|
| Does gamma gain above 1.0 work on this Air? | Yes, with an HDR layer on screen, and it ends at 525 nits. Rejected: no gain over the backlight route. (Local) |
| What makes SDR white sit at 315 nits? | The slider cap that comes with auto-brightness. Switching auto-brightness off removes it in five seconds. (Local) |
| Does macOS restore the gamma table when the process dies? | Yes, within 0.2 s of `kill -9`. (Local) |
| Does the table survive display sleep? | Yes. (Local) |
| How much light do True Tone and Night Shift cost? | Not measured. No light meter. Estimated at 12 to 15% for True Tone at the panel maximum. |
| Headroom with Low Power Mode off | Not measured. |
| Does a multiply overlay render without clipping here? | Not tested. Not needed. |

## Sources

- BrightIntosh: https://github.com/niklasr22/BrightIntosh (read at commit 6f6497f1)
- Vivid: https://www.getvivid.app/
- Lunar: https://lunar.fyi/changelog , https://lunar.fyi/faq , https://github.com/alin23/Lunar , https://alinpanaitiu.com/blog/over-500nits-failed/
- BetterDisplay: https://betterdisplay.pro/guide/tutorials/xdr-and-hdr-brightness-upscaling/ , https://betterdisplay.pro/guide/faq/brightness/upscaling-stops-working/ , https://github.com/waydabber/BetterDisplay/discussions/4983 , https://github.com/waydabber/BetterDisplay/issues/4421
- Apple Developer Forums, gamma tables on M5: https://developer.apple.com/forums/thread/819331
- Apple documentation: `NSScreen.maximumExtendedDynamicRangeColorComponentValue` and its two siblings, `CAMetalLayer.wantsExtendedDynamicRangeContent`, `CGSetDisplayTransferByTable`, `CGDirectDisplay.h` in the macOS 27.2 SDK
- WWDC: https://developer.apple.com/videos/play/wwdc2021/10161/ , https://developer.apple.com/videos/play/wwdc2022/10113/
- Apple spec sheet: https://www.apple.com/macbook-air/specs/
- Private API headers: https://github.com/alin23/Lunar/blob/master/Lunar/DDC/Lunar-Bridging-Header.h , https://github.com/MonitorControl/MonitorControl
