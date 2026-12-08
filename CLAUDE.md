# CLAUDE.md

**RePhoto**: falsk Fotos-app (visningsnavn "Fotos"). Tilskueren holder et kort, der tages et foto med den rigtige Kamera-app, tilskueren nævner et kort, og i "Fotos" viser billedet nu præcis det kort. Det kan skifte igen, mens tilskueren gnider på kortet. Dansk UI. Se README.md.

Basis og fælles regler: https://github.com/Thyxo/Thyxo (guides/magi.md og guides/iphone-apps.md). Fotos-klonen (gitter, fremviser, glas, datoer, pulje) er taget fra [Mosaik](https://github.com/Thyxo/Mosaik).

## Byg og udgiv

- iOS: `cd ios && xcodegen generate`. Test: `swiftc ios/RePhoto/Model/*.swift ios/Tests/main.swift -o /tmp/t && /tmp/t` (kører også på Linux).
- CI (`.github/workflows/ios.yml`, kun `main`) bygger IPA → Release → `sidestore/apps.json`. **Hent `main` før du pusher** (CI committer selv). Hæv `MARKETING_VERSION` i `ios/project.yml` ved større ændringer.

## Arkitektur

- `ios/RePhoto/Model/`: ren Swift. `Card` (parser: "KH", "10♦", "hjerter dame", "queen of hearts"), `Zones`/`TapInput` (2-tryks-indtastning), `Quad` (kortets hjørner), `Lighting` (lyset på det gamle kort), `Settings`, `Shuffle`.
- `ios/RePhoto/Compositor/`: `CardDetector` (Vision: rektangler + håndled), `Compositor` (Core Image: perspektiv, lys 2×2, sort-niveau, sløring, korn, fingermaske). Laver et lille gennemsigtigt lag over kortets område, så et skift er øjeblikkeligt.
- `ios/RePhoto/App/`: `AppState` (bibliotek, indtastning, relæ), `Trick` (billedet med kortet: nu/næste kort, miniaturer), `VolumeButtons`.
- `ios/RePhoto/Views/`: `GridView` (UIKit-gitter fra Mosaik), `LibraryScreen`, `Viewer` + `ZoomPhoto` (zoom, gnid), `SecretPanel`, `CornerEditor`, `ZoneOverlay`.
- `ios/RePhoto/Resources/Cards/`: Bicycle Standard (52 forsider + 2 bagsider), indlæst med `scripts/import-cards.py`. `Pool/` + `pool.json` fra `scripts/fetch-pool.py`.
- Relæ: `https://relay-production-03f5.up.railway.app` (samme som Mosaik/Noter+). Felter: `kort` `{card|q, at}`, `google`, `force`.

## Hemmelig styring

- Panel: 5 hurtige tryk på titlen "Bibliotek". Panik: hold 1 sek. på "Bibliotek" (originalen igen).
- Indtastning: 2 tryk i biblioteket = kortet (kun mens intet kort er valgt). 2 tryk i billedet = næste kort. Zonerne står i `Model/Zones.swift`.
- Skift: gnid/hold på kortet (`RubRecognizer`) eller lydstyrkeknap.

## Nemme at ødelægge

- Koordinater: `Quad` er normaliseret med origo **øverst** til venstre; Vision og Core Image har origo **nederst**. Konvertér kun i `CardDetector`/`Compositor.ci()`.
- Hjørnernes rækkefølge er **kortets** (øverst v, øverst h, nederst h, nederst v), ikke billedets. `portrait()` drejer liggende kort.
- Lyset: hvidfarven måles i sRGB og gives til Core Image som sRGB-farve; sort-niveauet er lineært (bias i arbejdsrummet).
- `fingerMask()` bygges i `Compositor.init`, så `overlay()` kan køre på flere tråde.
- Miniaturen af billedet med kortet kommer fra `TrickThumbs` (ImageStore spørger den først). Gitteret genindlæser via `trick.rev`.
- Ikonet (`AppIcon.appiconset/icon-1024.png`, `icons/icon-512.png`) er Mosaiks. Generér det aldrig på ny uden at blive bedt om det.
