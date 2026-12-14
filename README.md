# Boost

Menubalk-app voor de MacBook Air M5. Eén app voor een feller scherm en harder geluid. Hij laat steeds zien wat echt hardware is en wat software.

Gebouwd en getest op één Mac: MacBook Air 13 inch, M5 (`Mac17,3`), macOS 27.2.1. Op andere Macs kan het scherm-deel anders of niet werken.

*English: a native macOS menu bar app that unlocks the backlight macOS holds back and boosts system audio with a limiter. Every number in the UI says whether it is reported, measured or estimated. Docs in `docs/` are in English.*

<img src="docs/images/display-dark.png" width="320" alt="Tabblad Display"> <img src="docs/images/sound-louder-light.png" width="320" alt="Tabblad Sound op Louder">

## Gebruik

Klik op het icoon in de menubalk:

- een bliksem als niets aan staat
- een zon als het scherm geboost wordt
- een luidspreker als het geluid geboost wordt
- zon en luidspreker naast elkaar als beide aan staan

In het venster staan twee tabbladen. Een stip achter de naam betekent dat daar iets aan staat.

| Onderdeel | Wat het doet |
|---|---|
| **Display** | Helderheid, Boost tot 525 nits (echt licht) en Visibility Boost (toonkromme, software). Presets Normal, Enhanced, Outdoor, Maximum. |
| **Sound** | Volume (de versterker) en Boost tot +18 dB (signaal, met limiter). Presets Normal, Louder, Maximum. |
| **Reset All** | Scherm en geluid terug naar hoe ze waren. |
| **System info / What is happening** | Ingeklapt. Open voor alle meetwaarden, elk met een label: reported, measured of estimated. |
| **Launch at login** | Start Boost bij het inloggen. Staat standaard uit. |

## Wat het echt doet

**Scherm.** Met automatische helderheid aan houdt macOS in schemer een deel van de backlight achter: 315 van de 525 nits. Boost haalt dat terug. Boven 525 nits kan dit paneel niet. Meer in `docs/display-research.md`.

**Geluid.** macOS houdt hier niets achter. 100% volume is al het maximum van de versterker. Boost tilt het signaal zelf op, en een limiter voorkomt vervorming. Gemeten bij 1 kHz: +6/+12/+18 dB boost gaf +6/+9/+12 dB harder geluid. De bas wint minder. Meer in `docs/sound-research.md`.

## Installeren

Er is geen kant-en-klare download: de app is niet ondertekend door Apple. Bouw hem zelf. Je hebt de Xcode Command Line Tools nodig, macOS 14.2 of nieuwer, en een Mac met Apple silicon.

```bash
git clone https://github.com/LuchoToshi/Boost.git
cd Boost
scripts/install.sh
```

Het script bouwt de app, zet hem in `/Applications` en start hem. `scripts/test.sh` draait de unit-tests zonder hardware aan te raken.

De eerste keer dat je geluidsboost aanzet vraagt macOS of Boost systeemgeluid mag opnemen. Klik op Sta toe. Er wordt niets opgenomen of bewaard.

## Veiligheid en herstel

- Afsluiten zet scherm en geluid terug.
- Na een crash zet de volgende start alles terug. De geluidsboost haalt macOS zelf binnen 0,3 seconde weg.
- Bij hitte zet de app de schermboost uit.
- Geen beheerdersrechten, geen drivers of kernel-extensies, geen internet, geen account.

## Grenzen

Het scherm-deel gebruikt privé-functies van macOS (zie `docs/display-research.md`). Een macOS-update kan dat breken. Daarom staat de app niet in de App Store.

Niet getest:

- geluid op 100% volume met veel boost
- AirPods
- wat er gebeurt als je de toestemming weigert
- accuverbruik van de geluidsboost

## Licentie

MIT. Zie `LICENSE`.
