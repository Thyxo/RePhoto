# CLAUDE.md

**RePhoto**: falsk Fotos-app (visningsnavn "Fotos"). Tilskueren holder et kort, der tages et foto med den rigtige Kamera-app, tilskueren nævner et kort, kortet vælges uset i en skjult liste, og i "Fotos" viser billedet nu præcis det kort. Billedet opfører sig som et almindeligt foto (ingen hemmelige tryk eller gnid). Dansk UI. Se README.md.

Basis og fælles regler: https://github.com/Thyxo/Thyxo (guides/magi.md og guides/iphone-apps.md). Fotos-klonen (gitter, fremviser, glas, datoer, pulje) er taget fra [Mosaik](https://github.com/Thyxo/Mosaik).

## Byg og udgiv

- iOS: `cd ios && xcodegen generate`. Test: `swiftc ios/RePhoto/Model/*.swift ios/Tests/main.swift -o /tmp/t && /tmp/t` (kører også på Linux).
- CI (`.github/workflows/ios.yml`, kun `main`) bygger IPA → Release → `sidestore/apps.json`. **Hent `main` før du pusher** (CI committer selv). Hæv `MARKETING_VERSION` i `ios/project.yml` ved større ændringer.

## Arkitektur

- `ios/RePhoto/Model/`: ren Swift. `Card` (parser: "KH", "10♦", "hjerter dame", "queen of hearts"), `Quad` (kortets hjørner), `Homography`, `CardFinder` (finder kortet: lyst område med kortform + point til alle bud, også Visions), `CardSwap` (selve kortskiftet: kanter, skygge-kort af det hvide papir, farver, skarphed, fingre), `Settings`, `Shuffle`.
- `ios/RePhoto/Compositor/`: `CardDetector` (Vision: rektangler), `Compositor` (CGImage ↔ `RGBA8`, vælger kortet med `CardFinder.rank`, kalder `CardSwap`). Laver et lille gennemsigtigt lag over kortets område, så et skift er øjeblikkeligt.
- `CardFinder`/`CardSwap` testes på rigtige fotos uden iPhone: `scripts/cardswap-demo.py foto.jpg auto KS ud.jpg` (eller fire hjørner) (laver også `ud-maske.png`: rødt = bevares, blåt = gammelt tryk).
- `ios/RePhoto/App/`: `AppState` (bibliotek, kortvalg, relæ), `Trick` (billedet med kortet: det valgte kort huskes i UserDefaults `rephoto.card` og lægges på hvert nyt foto, miniaturer).
- `ios/RePhoto/Views/`: `GridView` (UIKit-gitter fra Mosaik), `LibraryScreen`, `Viewer` + `PhotoPager` (UIKit-sider, træk ned) + `ZoomPhoto` (zoom), `CardList` (skjult kortliste), `SecretPanel`, `CornerEditor`.
- `ios/RePhoto/Resources/Cards/`: Bicycle Standard (52 forsider + 2 bagsider), indlæst med `scripts/import-cards.py`. `Pool/` + `pool.json` fra `scripts/fetch-pool.py`.
- Relæ: `https://relay-production-03f5.up.railway.app` (samme som Mosaik/Noter+). Felter: `kort` `{card|q, at}`, `google`, `force`.

## Hemmelig styring

- Kortliste: 3 hurtige tryk på titlen "Bibliotek" (52 kort, ét tryk = valgt). Panel: 5 hurtige tryk. Panik: hold 1 sek. på "Bibliotek" (originalen igen).
- Kortet vælges, før telefonen vises (liste, panel eller relæ). Fremviseren har ingen skjulte funktioner: brugeren ville ikke have tilfældige skift eller gnid.

## Nemme at ødelægge

- Koordinater: `Quad` er normaliseret med origo **øverst** til venstre; Vision har origo **nederst** (konvertér kun i `CardDetector`). `CardSwap` arbejder i fotoets pixels (origo øverst).
- Hjørnernes rækkefølge er **kortets** (øverst v, øverst h, nederst h, nederst v), ikke billedets. `portrait()` drejer liggende kort.
- `CardSwap` finder fingeren to gange: anden gang må rødt tryk kun være så mættet som kortets eget rød (målt væk fra fingeren); kort uden rødt har intet rødt tryk. Ellers bliver rød hud ved neglene til hvidt papir.
- `CardSwap` regner lineært (sRGB-kurven fjernet). Kortbillederne er sRGB; `artRed`/`artBlack` er deres rød og sort. Skiftes kortbillederne, så mål dem igen.
- `CardSwap.init` laver al analysen; `render()` kun læser, så den kan køre på flere tråde.
- Kopier gemt fra panelet huskes (`RealPhotos.copies`) og vælges aldrig som billedet med kortet.
- Miniaturen af billedet med kortet kommer fra `TrickThumbs` (ImageStore spørger den først). Gitteret genindlæser via `trick.rev`.
- Ikonet (`AppIcon.appiconset/icon-1024.png`, `icons/icon-512.png`) er Mosaiks. Generér det aldrig på ny uden at blive bedt om det.
