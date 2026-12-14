# Measurements

MacBook Air 13-inch M5 (`Mac17,3`), macOS 27.2.1, 2026-12-14. Built-in speakers, built-in microphone, a normal room.

## 1. Digital levels through the real tap (`--selftest`, final app)

1 kHz tone at -30 dBFS peak, volume 15%.

| Boost | In (RMS) | Out (RMS) | Peak out | Limiter |
|---|---|---|---|---|
| +6 dB | -33.0 dB | -27.0 dB | -24.0 dBFS | 0 dB |
| +18 dB | -33.0 dB | -15.0 dB | -12.0 dBFS | 0 dB |
| +18 dB on a -12 dBFS tone | -15.1 dB | -4.0 dB | -1.0 dBFS | -7.0 dB |

Gain is exact below the ceiling. Above it the limiter holds -1.0 dBFS. After reset: tap and aggregate gone, volume back to 0.437, recovery file gone. All 15 checks passed.

## 2. Sound in the room (proof of concept, microphone)

Three tones at -30 dBFS each, speaker volume 25%. The microphone level per tone comes from a Goertzel filter, so room noise drops out. Mean of two cycles, dBFS at the microphone.

| Condition | 250 Hz | 1 kHz | 4 kHz |
|---|---|---|---|
| No tap | -46.0 | -54.0 | -53.0 |
| Tap, +0 dB | -45.7 | -53.9 | -51.2 |
| Tap, +6 dB | -42.6 | -48.1 | -43.7 |
| Tap, +12 dB | -40.5 | -45.1 | -39.6 |
| Tap, +18 dB | -38.0 | -42.4 | -35.9 |

Gain heard over +0 dB:

| Boost | 250 Hz | 1 kHz | 4 kHz |
|---|---|---|---|
| +6 dB | +3.1 | +5.8 | +7.5 |
| +12 dB | +5.2 | +8.8 | +11.6 |
| +18 dB | +7.7 | +11.5 | +15.3 |

The boost is real and audible. Bass gains least; Apple's speaker processing likely holds it back. At +0 the tap is transparent and mutes the original (no doubled sound).

An earlier run with broadband noise gave inconsistent microphone readings (room noise swung between -63 and -25 dBFS). That method was dropped.

## 3. Crash behaviour

- Proof of concept: a tap with gain 0 silenced a test tone (-79 dB at the microphone). After `kill -9` of that process the tone was back within 0.3 s (-47 dB). macOS removes the tap with the process.
- Installed app: boost on, volume set to 0.200, then `kill -9`. The volume stayed at 0.200 and the recovery file stayed. The next launch put the volume back to 0.437 and removed the file.

## Not measured

- Speaker behaviour at 100% volume with high boost. All acoustic tests ran at 25%.
- Battery and CPU use while boosting.
- Denied permission on the real Mac (covered by unit tests only).
- Headphones and AirPods.
