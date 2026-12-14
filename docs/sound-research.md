# Research

What was checked before building, on the MacBook Air 13-inch M5 (`Mac17,3`), macOS 27.2.1, 2026-12-14.

## The hardware

| Device | Core Audio id | Transport | Channels | Rate | Volume range |
|---|---|---|---|---|---|
| MacBook Air Speakers | 70 | built-in | 2 | 48 kHz | -63.5 to 0.0 dB |
| AirPods Pro (when connected) | 84 | Bluetooth | 2 | 48 kHz | -100 to 0 dB |
| MacBook Air Microphone | 77 | built-in | input | 48 kHz | |

Speaker latency 60 frames plus a 512-frame buffer.

## Is there a hidden limit?

No. This is the key difference with the display, where macOS kept 210 nits back.

- The volume slider maps 1:1 to the device's dB range. 100% reads 0.0 dB, the top of the range the driver reports.
- `com.apple.PersonalAudio` holds only transparency and accommodation settings. No headphone level cap was set.
- No "reduce loud audio" limit was active.
- `ParrotAudioPlugin.driver` in `/Library/Audio/Plug-Ins/HAL` is an Apple driver. Left alone.

So the amplifier already gets its full range at 100%. Anything louder has to come from the signal.

## Options

| Option | Verdict |
|---|---|
| Raise volume past 0 dB through a Core Audio property | Not possible. The driver range ends at 0 dB. |
| Touch Apple's speaker protection DSP | Rejected. Private, undocumented, and it protects the speakers. |
| Virtual audio driver (the BlackHole or eqMac route) | Rejected. Installs a HAL plug-in in `/Library`, needs admin rights and counts as extra system software. |
| Audio Unit inside each app | Rejected. Works per app, not for the whole Mac. |
| **Core Audio process tap + private aggregate device** | **Chosen.** Public API since macOS 14.2. No driver, no admin rights. Dies with the process. Same technique as recent volume apps (FineTune, AppVolume, FavTray). |

## How the tap works

1. `CATapDescription(excludingProcesses: [own process], deviceUID: output, stream: 0)` with `muteBehavior = .mutedWhenTapped` and `isPrivate = true`. The tap gets the mix bound for the output, and macOS mutes the original while the tap is read.
2. `AudioHardwareCreateProcessTap`.
3. A private aggregate device with the real output as main sub-device and the tap in its tap list, drift compensation on, `TapAutoStart` on.
4. An IO block on the aggregate copies the tap's input to the output, through gain and limiter.

Tap format measured: 48 kHz, 2 channels, float32, interleaved.

## Permission

A tap needs "Screen & System Audio Recording" access (TCC service `kTCCServiceAudioCapture`) and `NSAudioCaptureUsageDescription` in Info.plist.

Without access the tap delivers silence while the original stays muted: the Mac goes quiet. To prevent that the app asks first and only builds the tap after a yes. macOS has no public call for that request.

**Private API in use:** `TCCAccessRequest` from `/System/Library/PrivateFrameworks/TCC.framework`, loaded with `dlopen`/`dlsym`. Reason: the only way to ask before tapping. If the symbol is gone in a future macOS, the app treats it as "no access" and keeps the sound untouched. `TCCAccessPreflight` was tried too; it kept returning 2 after the grant, so it is not used.

## The limiter

Gain, then a stereo-linked look-ahead peak limiter:

- Ceiling -1 dBFS (0.891). Headroom for conversion and Apple's own speaker processing.
- Look-ahead 1.5 ms (72 samples at 48 kHz). Attack spread over that window, release 120 ms.
- A hard clamp at the ceiling as a last safety net.
- Gain changes ramp over about 20 ms, so slider moves do not click.
- No allocation or locks on the audio thread.

Below the ceiling the gain is exact. Unit tests and the self-test both check that.
