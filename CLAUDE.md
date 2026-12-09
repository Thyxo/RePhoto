# CLAUDE.md

**RePhoto**: falsk Fotos-app (visningsnavn "Fotos"). Tilskueren holder et kort, der tages et foto med den rigtige Kamera-app, tilskueren nævner et kort, og i "Fotos" viser billedet nu præcis det kort. Det kan skifte igen, mens tilskueren gnider på kortet. Dansk UI. Se README.md.

Basis og fælles regler: https://github.com/Thyxo/Thyxo (guides/magi.md og guides/iphone-apps.md). Fotos-klonen (gitter, fremviser, glas, datoer, pulje) er taget fra [Mosaik](https://github.com/Thyxo/Mosaik).

## Byg og udgiv

- iOS: `cd ios && xcodegen generate`. Test: `swiftc ios/RePhoto/Model/*.swift ios/Tests/main.swift -o /tmp/t && /tmp/t` (kører også på Linux).
- CI (`.github/workflows/ios.yml`, kun `main`) bygger IPA → Release → `sidestore/apps.json`. **Hent `main` før du pusher** (CI committer selv). Hæv `MARKETING_VERSION` i `ios/project.yml` ved større ændringer.

## Arkitektur

- `ios/RePhoto/Model/`: ren Swift. `Card` (parser: "KH", "10♦", "hjerter dame", "queen of hearts"), `Zones`/`TapInput` (2-tryks-indtastning), `Quad` (kortets hjørner), `Homography`, `CardSwap` (selve kortskiftet: kanter, skygge-kort af det hvide papir, farver, skarphed, fingre), `Settings`, `Shuffle`.
- `ios/RePhoto/Compositor/`: `CardDetector` (Vision: rektangler), `Compositor` (CGImage ↔ `RGBA8`, kalder `CardSwap`). Laver et lille gennemsigtigt lag over kortets område, så et skift er øjeblikkeligt.
- `CardSwap` testes på rigtige fotos uden iPhone: `scripts/cardswap-demo.py foto.jpg "x,y x,y x,y x,y" KS ud.jpg` (laver også `ud-maske.png`: rødt = bevares, blåt = gammelt tryk).
- `ios/RePhoto/App/`: `AppState` (bibliotek, indtastning, relæ), `Trick` (billedet med kortet: nu/næste kort, miniaturer), `VolumeButtons`.
- `ios/RePhoto/Views/`: `GridView` (UIKit-gitter fra Mosaik), `LibraryScreen`, `Viewer` + `PhotoPager` (UIKit-sider, træk ned) + `ZoomPhoto` (zoom, gnid-afsløring), `SecretPanel`, `CornerEditor`, `ZoneOverlay`.
- `ios/RePhoto/Resources/Cards/`: Bicycle Standard (52 forsider + 2 bagsider), indlæst med `scripts/import-cards.py`. `Pool/` + `pool.json` fra `scripts/fetch-pool.py`.
- Relæ: `https://relay-production-03f5.up.railway.app` (samme som Mosaik/Noter+). Felter: `kort` `{card|q, at}`, `google`, `force`.

## Hemmelig styring

- Panel: 5 hurtige tryk på titlen "Bibliotek". Panik: hold 1 sek. på "Bibliotek" (originalen igen).
- Indtastning: 2 tryk i biblioteket = kortet (kun mens intet kort er valgt). 2 tryk i billedet = næste kort. Zonerne står i `Model/Zones.swift`.
- Skift: gnid på kortet (næste kort kommer frem under fingeren, `RubRecognizer` + maske i `ZoomPhoto`), hold stille (toner frem) eller lydstyrkeknap (øjeblikkeligt). Gnid vinder over bladring, men kun når næste kort er klar og fingeren starter på kortet.

## Nemme at ødelægge

- Koordinater: `Quad` er normaliseret med origo **øverst** til venstre; Vision har origo **nederst** (konvertér kun i `CardDetector`). `CardSwap` arbejder i fotoets pixels (origo øverst).
- Hjørnernes rækkefølge er **kortets** (øverst v, øverst h, nederst h, nederst v), ikke billedets. `portrait()` drejer liggende kort.
- `CardSwap` regner lineært (sRGB-kurven fjernet). Kortbillederne er sRGB; `artRed`/`artBlack` er deres rød og sort. Skiftes kortbillederne, så mål dem igen.
- `CardSwap.init` laver al analysen; `render()` kun læser, så den kan køre på flere tråde.
- Kopier gemt fra panelet huskes (`RealPhotos.copies`) og vælges aldrig som billedet med kortet.
- Miniaturen af billedet med kortet kommer fra `TrickThumbs` (ImageStore spørger den først). Gitteret genindlæser via `trick.rev`.
- Ikonet (`AppIcon.appiconset/icon-1024.png`, `icons/icon-512.png`) er Mosaiks. Generér det aldrig på ny uden at blive bedt om det.
