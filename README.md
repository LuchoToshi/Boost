# Boost

A native macOS menu bar app that makes your MacBook's screen brighter and its sound louder. It always shows what is a real hardware change and what is software.

Built and tested on one Mac: MacBook Air 13-inch, M5 (`Mac17,3`), macOS 27.2.1. On other Macs the display part may behave differently or not work.

<img src="docs/images/display-dark.png" width="320" alt="Display tab"> <img src="docs/images/sound-louder-light.png" width="320" alt="Sound tab on Louder">

## Usage

Click the icon in the menu bar:

- a bolt when nothing is boosted
- a sun when the display is boosted
- a speaker when the sound is boosted
- sun and speaker side by side when both are on

The popover has two tabs. A dot after a tab name means something is active there.

| Part | What it does |
|---|---|
| **Display** | Brightness, Boost up to 525 nits (real light) and Visibility Boost (tone curve, software). Presets Normal, Enhanced, Outdoor, Maximum. |
| **Sound** | Volume (the amplifier) and Boost up to +18 dB (signal, with a limiter). Presets Normal, Louder, Maximum. |
| **Reset All** | Puts display and sound back the way they were. |
| **System info / What is happening** | Folded by default. Open it for every reading, each labelled reported, measured or estimated. |
| **Launch at login** | Starts Boost when you log in. Off by default. |

## What it really does

**Display.** With auto-brightness on, macOS holds back part of the backlight in dim light: 315 of the panel's 525 nits. Boost gets that back. This panel cannot go above 525 nits; HDR tricks add nothing here. More in `docs/display-research.md`.

**Sound.** macOS holds nothing back: 100% volume is already the amplifier's maximum. Boost raises the signal itself, and a look-ahead limiter keeps peaks at -1 dBFS so nothing clips. Measured with the microphone at 1 kHz: +6/+12/+18 dB of boost gave +6/+9/+12 dB of louder sound. Bass gains less. More in `docs/sound-research.md`.

## Install

There is no ready-made download: the app is not signed by Apple. Build it yourself. You need the Xcode Command Line Tools, macOS 14.2 or later, and an Apple silicon Mac.

```bash
git clone https://github.com/LuchoToshi/Boost.git
cd Boost
scripts/install.sh
```

The script builds the app, copies it to `/Applications` and starts it. `scripts/test.sh` runs the unit tests without touching any hardware.

The first time you turn on the sound boost, macOS asks whether Boost may record system audio. Click Allow. Nothing is recorded or stored; the permission is needed to process the sound.

## Safety and recovery

- Quitting restores display and sound.
- After a crash the next launch restores everything. macOS removes the sound boost by itself within 0.3 seconds.
- Under thermal pressure the app drops the display boost.
- No admin rights, no drivers or kernel extensions, no network, no account.

## Limits

The display part uses private macOS frameworks (see `docs/display-research.md`). A macOS update can break it. That is also why the app is not on the App Store.

Not tested:

- sound at 100% volume with a high boost
- AirPods
- what happens when you deny the permission
- battery use of the sound boost

## License

MIT. See `LICENSE`.
