# CLAUDE.md

**RePhoto**: falsk Fotos-app (visningsnavn "Fotos"). Tilskueren holder et kort, der tages et foto med den rigtige Kamera-app, tilskueren nævner et kort, kortet vælges uset i en skjult liste, og i "Fotos" viser billedet nu præcis det kort. Billedet opfører sig som et almindeligt foto (ingen hemmelige tryk eller gnid). Dansk UI. Se README.md.

Basis og fælles regler: https://github.com/Thyxo/Thyxo (guides/magi.md og guides/iphone-apps.md). Fotos-klonen (gitter, fremviser, glas, datoer, pulje) er taget fra [Mosaik](https://github.com/Thyxo/Mosaik).

## Byg og udgiv

- iOS: `cd ios && xcodegen generate`. Test: `swiftc ios/RePhoto/Model/*.swift ios/Tests/main.swift -o /tmp/t && /tmp/t` (kører også på Linux).
- CI (`.github/workflows/ios.yml`, kun `main`) bygger IPA → Release → `sidestore/apps.json`. **Hent `main` før du pusher** (CI committer selv). Hæv `MARKETING_VERSION` i `ios/project.yml` ved større ændringer.

## Arkitektur

- `ios/RePhoto/Model/`: ren Swift. `Card` (parser: "KH", "10♦", "hjerter dame", "queen of hearts"), `Quad` (kortets hjørner), `Homography`, `CardFinder` (finder kortet: lyst område med kortform, prøvet med og uden kant-snit + point til alle bud, også Visions), `CardMatch` (ny metode, beta, `Settings.method = "match"`: Hough-linjer → firkanter → genkendelse blandt de 52 kort (korrelation af lys + rødt) → hjørner finjusteret på skabelon + kanter; afviser < 0,72, så bruges den klassiske), `CardSwap` (selve kortskiftet: kanter, skygge-kort af det hvide papir, farver, skarphed, fingre), `HomeGeo` (falsk hjemmeskærm: port af `fakehome.js` fra Notes-app + kort-input fra Stopwatch+ `fhinput.js`: `cellAt`/`valueAt`/`suitAt`, `HomeAnalyzer` måler tre screenshots, `HomeSetupFile` = webapps' "fakehome-setup"-JSON), `Settings`, `Shuffle`.
- `ios/RePhoto/Compositor/`: `CardDetector` (Vision: rektangler), `Compositor` (CGImage ↔ `RGBA8`, vælger kortet med `CardFinder.rank`, kalder `CardSwap`). Laver et lille gennemsigtigt lag over kortets område, så et skift er øjeblikkeligt.
- `CardFinder`/`CardSwap` testes på rigtige fotos uden iPhone: `scripts/cardswap-demo.py foto.jpg auto KS ud.jpg` (eller fire hjørner) (laver også `ud-maske.png`: rødt = bevares, blåt = gammelt tryk).
- Kameraet (v2.0): `App/Camera.swift` (`CameraSession`: AVCapturePhotoOutput, portræt, front spejlet; `CameraModel`: tryk = gul firkant + `hint` (normaliseret i det opretstående foto = søgerens punkt, preview er 4:3 aspectFill), gem i kamerarullen, `Trick.saveHint`), `Views/CameraView.swift` (UI fra digital-change `CameraUI.swift`, målene i `CamL`; `SketchCanvas` = tegnepad), `Model/Sketch.swift` (`SketchInput`: kulør-swipe → strøg → `finish`; `Glyphs`: $P-genkender, indbyggede former + egne eksempler `glyphSamples` i UserDefaults `rephoto.glyphs`), `Views/HandwritingView.swift` (Lær/Øv). `hint` går til `Compositor(hint:)`: `CardMatch.locate(near:)` og den klassiske prøver kun firkanter om punktet (`CardFinder.covers`). Fotos fra kameraet følger `reveal` som alle andre (brugerens ønske: det tegnede kort vises med det samme, fake først). Miniaturen venter, til kortet er tegnet (`trick.shown`), før fremviseren åbner. Kameraets miniature viser `trick.thumb` (med kortet), når den hører til `camera.lastID` (brugerens bekræftelse på, at kortet er skiftet).
- `ios/RePhoto/App/`: `FakeHome` (opsætningen i Application Support/FakeHome, perform, `LaunchEffect`: appen vokser ud af ikonet), `AppState` (bibliotek, kortvalg, relæ, `startPerform`/`homeLaunch`), `Trick` (billedet med kortet: det valgte kort huskes i UserDefaults `rephoto.card` og lægges på hvert nyt foto, miniaturer).
- `ios/RePhoto/Views/`: `GridView` (UIKit-gitter fra Mosaik), `LibraryScreen`, `Viewer` + `PhotoPager` (UIKit-sider, træk ned) + `ZoomPhoto` (zoom, swipe-afsløring), `CardList` (skjult kortliste, huset = perform), `FakeHomeView` (UIKit-sider med fjeder som fakehome.js), `HomeSetupView`, `SecretPanel`, `CornerEditor`.
- `ios/RePhoto/Resources/Cards/`: Bicycle Standard (52 forsider + 2 bagsider), indlæst med `scripts/import-cards.py`. `Pool/` + `pool.json` fra `scripts/fetch-pool.py`.
- Relæ: `https://relay-production-03f5.up.railway.app` (samme som Mosaik/Noter+). Felter: `kort` `{card|q, at}`, `google`, `force`.

## Hemmelig styring

- Kortliste: hold 0,5 sek. på titlen "Bibliotek" (52 kort, ét tryk = valgt). Panel: tandhjulet i kortlisten. Nulstil: "Originalen" i kortlisten. (Tryk-koder blev opgivet: panelet var umuligt at ramme.)
- Kortet vælges, før telefonen vises (liste, panel eller relæ). I fremviseren er der kun ét: swipe med én finger over kortet. Brugeren vil have **fake først, ægte efter swipe**: `reveal` = `swipe` (standard, `SwipeKind.erase`: det valgte kort vises og forsvinder ved swipe), `swipeIn` (ægte → fake, `.reveal`), `ready` (altid fake). Et kortvalg gør klar igen (`revealed = false`). Swipet går **kun oppefra og ned** (brugerens ønske) og må starte over eller på kortet (kortets "kolonne"); andre retninger giver slip, så billedet opfører sig normalt. Mens fingeren er sat, står billedet stille (`RubRecognizer.holding` blokerer rulning, bladring og træk-ned). Kanten er blød og følger fingeren (`wipe`). **Lyd ned** gør det samme med det samme (`VolumeButton`: KVO på `outputVolume`, skjult `MPVolumeView` skjuler boblen og sætter lydstyrken tilbage; `ZoomPhoto.volumeReveal`). `Settings.volumeDown`.

## Nemme at ødelægge

- Koordinater: `Quad` er normaliseret med origo **øverst** til venstre; Vision har origo **nederst** (konvertér kun i `CardDetector`). `CardSwap` arbejder i fotoets pixels (origo øverst).
- Hjørnernes rækkefølge er **kortets** (øverst v, øverst h, nederst h, nederst v), ikke billedets. `portrait()` drejer liggende kort.
- `CardSwap` finder fingeren to gange: anden gang må rødt tryk kun være så mættet som kortets eget rød (målt væk fra fingeren); kort uden rødt har intet rødt tryk. Ellers bliver rød hud ved neglene til hvidt papir.
- `CardSwap` regner lineært (sRGB-kurven fjernet). Kortbillederne er sRGB; `artRed`/`artBlack` er deres rød og sort. Skiftes kortbillederne, så mål dem igen.
- `CardMatch.ncc` centrerer lys og rødt hver for sig (ellers giver forskellen mellem kanalerne ~0,97 for alt). Finjusteringen har kant-kontrast med (`edgeFit`), ellers trækker et es med lidt tryk hjørnerne skævt. `CardArt.library` er nedskaleret til 180 × 251 (hukommelse). Med genkendt kort får `CardSwap` `oldArt`/`oldRot`: kun pixels hvor det gamle kort har tryk kan være tryk (`known`).
- `CardSwap.init` laver al analysen; `render()` kun læser, så den kan køre på flere tråde.
- "Prøv igen" (kortlisten under status + panelet): `AppState.retryTrick` glemmer justerede hjørner, `trick.nextAttempt()` og analyserer forfra; `Compositor(attempt:)` bruger bud nr. `attempt % alternatives` (metodens bedste, den anden metodes bedste, så de næstbedste fra `CardFinder.rank` > 0,02). `attempt` nulstilles ved nyt foto.
- `SketchCanvas` fanger strøg med sin egen `DrawRecognizer` (starter ved berøring, `shouldBeRequiredToFail` = true), ellers stjæler arkets træk-ned og tilbage-swipe fingeren, og strøgene bliver til korte stumper (sket i "Lær"). Brug ikke `touchesBegan` direkte.
- Kopier gemt fra panelet huskes (`RealPhotos.copies`) og vælges aldrig som billedet med kortet.
- Miniaturen af billedet med kortet kommer fra `TrickThumbs` (ImageStore spørger den først). Gitteret genindlæser via `trick.rev` + `trick.staleSrcs`.
- Gitter og fremviser viser kun `Trick.view` (foto + kort + `masked`), som skiftes samlet i `publish()`. `prepare` analyserer fotoet og tegner kortet i ét stræk. Står fremviseren på billedet (`setViewing`), og ville det se anderledes ud, venter ændringen. Brugeren kræver: intet må skifte, mens billedet ses.
- `CardFinder.score`: kontrast er lys **eller** farvemætning (lys hud over kortet er lige så lys som papiret) og kortets mål (0,58–0,84). Smelter kortet sammen med noget lyst, prøves kortets mål fra hver ende (`trimmed`). Billedkort med en finger over kanten godtages på det konvekse hylster.
- `CardSwap`: sort tryk tæller kun, hvis kortet har sort (ellers er det fingerens skygge); guld og lyseblåt er også tryk; tynde striber af "finger" ved trykket fjernes; neutral skygge på papiret bliver papir med lavere S, så det nye tryk går ind under skyggen.
- `CardSwap`: papir tæt på det gamle tryk (skarpheds-glorie, ≈ 1,5 % af kortet) bruges hverken til skygge-kortet eller som støj; dér lånes korn fra hvidt papir længere væk (`donor`).
- Falsk hjemmeskærm: kort-layoutet skal være som Stopwatch+ (brugerens webapps): de 4 nederste rækker, side 1 → 2 værdi (kol. 2-4, K = tomt felt under ikonerne), side 2 → 3 kulør CHSD. Feltet hvor swipet **starter** tæller, når det ender på næste side. Kortet vælges uden vibration (`trick.setCurrent`). Hold filformatet kompatibelt med `fakehome.js` (`type: "fakehome-setup"`).
- Ikonet (`AppIcon.appiconset/icon-1024.png`, `icons/icon-512.png`) er Mosaiks. Generér det aldrig på ny uden at blive bedt om det.
