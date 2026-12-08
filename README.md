# RePhoto – kortet på billedet skifter

En iPhone-app, der ligner **Fotos** (iOS 26, Liquid Glass). I tager et foto af tilskueren med et kort i hånden. Tilskueren nævner frit et kort, og når I åbner "Fotos", **er kortet på billedet præcis det kort**. Gnider tilskueren på kortet, skifter det igen til et nyt kort.

Native Swift/SwiftUI-app, der installeres med **SideStore**. Den bygges i GitHub Actions uden Mac.

---

## Effekten

1. En tilskuer tager et kort og holder det op (forsiden eller bagsiden mod kameraet, begge virker).
2. Du tager et foto med **den rigtige Kamera-app**.
3. Tilskueren nævner et kort, fx *hjerter konge*.
4. Du åbner "Fotos" (denne app), taster kortet hemmeligt og viser billedet: tilskueren holder hjerter konge. Der kan zoomes ind på kortet.
5. **Fase 2:** tilskueren nævner et nyt kort. Du taster det, og tilskueren gnider på kortet på skærmen. Under fingeren bliver det til det nye kort.

## Rutine trin for trin

1. **Tag fotoet** med Kamera. Bed tilskueren holde kortet stille og ikke dække for meget af det med fingrene (helst i kanten).
2. **Åbn Fotos** (denne app). Den finder selv det nyeste foto og kortet i det på under et sekund. En kort **vibration** betyder, at kortet er fundet (to korte = intet kort fundet, brug panelet).
3. **Tast kortet** med to tryk i biblioteket (se nedenfor). Der åbnes intet billede, mens du taster. En lille vibration = registreret.
4. **Tryk på det nyeste billede** (nederst til højre). Kortet er skiftet, også i miniaturen.
5. **Fase 2 (valgfri):** tast næste kort med to tryk *i billedet* (det ligner, at du skjuler/viser knapperne). Lad tilskueren gnide på kortet, eller tryk på en lydstyrkeknap. Kortet skifter, mens fingeren dækker det.
6. **Nulstil:** hold fingeren 1 sek. på "Bibliotek". Originalen er tilbage.

### Hemmelig indtastning (to tryk)

1. tryk = **værdi**, 2. tryk = **kulør**. Zonerne fylder skærmen mellem titlen og fanebjælken.

```
Værdi (4 × 4)           Kulør (CHaSeD)
┌───┬───┬───┬───┐       ┌───────┬───────┐
│ A │ 2 │ 3 │ 4 │       │   ♣   │   ♥   │
├───┼───┼───┼───┤       ├───────┼───────┤
│ 5 │ 6 │ 7 │ 8 │       │   ♠   │   ♦   │
├───┼───┼───┼───┤       └───────┴───────┘
│ 9 │10 │ J │ Q │
├───┴───┴───┴───┤
│       K       │
└───────────────┘
```

Eksempel: *hjerter konge* = tryk nederst (K), så øverst til højre (♥). Slå **Øve-tilstand** til i panelet for at se zonerne.

Kortet kan også komme via **relæet** (fx fra Fake Google, Noter+ eller en Genvej), eller vælges i panelet som fast forudsigelse.

## Hemmeligt panel

**5 hurtige tryk på titlen "Bibliotek".**

| Område | Indhold |
|---|---|
| Billedet | Forhåndsvisning med den fundne ramme (grøn), nu/næste kort, *Justér kortets hjørner* (med lup), *Find kortet igen*, *Vis fingre*, *Nulstil* |
| Kort | Alle 52 kort: *Vis nu* eller *Som næste* (test eller fast forudsigelse) |
| Hvilket foto | *Nyeste* (standard) eller *Valgt* (et bestemt foto fra kamerarullen) |
| Hemmelig indtastning | 2 tryk i biblioteket, 2 tryk i billedet, øve-tilstand, vibration |
| Skift | Gnid på kortet, lydstyrkeknap |
| Realisme | Lys, sort-niveau, blødhed, korn, kortets størrelse, bevar fingre, drej kortet |
| Relæ | Rum-kode, felter, test-afsendelse |
| Kamerarulle | Antal ægte fotos, *Gem billedet med kortet i kamerarullen* (så tilskueren kan få det tilsendt) |

## Sådan virker tricket

- **Kortet findes** med Vision (rektangel-genkendelse). Firkanter med kortets format (63 × 88 mm), en fornuftig størrelse og hvid forside eller hvid kant vinder. Finder den forkert, justeres hjørnerne i panelet (gemmes pr. foto).
- **Det nye kort** (Bicycle Standard, 537 × 750 px) lægges ind med **perspektiv** på de fire hjørner og gøres 2,5 % større, så det gamle kort er helt dækket.
- **Lyset** måles på det gamle kort i 2 × 2 felter: de lyseste pixels er kortets hvide (forsiden eller den hvide kant på bagsiden). Det nye kort får samme lys, farvetone og skygge. Sort tryk løftes til fotoets sort-niveau.
- **Skarphed:** let sløring efter kortets størrelse + lidt **korn**, så det ikke ser for skarpt ud.
- **Fingre** over kortet findes med Vision (håndled) og hudfarve, og de bliver liggende ovenpå.
- Kortet er et lille lag oven på fotoet. Det tager ca. 10–40 ms at lave et nyt, og næste kort laves på forhånd, så **skiftet sker på et øjeblik**.

## Tips til et godt resultat

- Godt, jævnt lys. Kortet skal fylde mindst ca. 5 % af billedet.
- Kortet holdes så fladt og stille som muligt; fingrene i kanten.
- Det gamle kort må gerne være et hvilket som helst kort eller bagsiden. Bicycle-bagsider med hvid kant giver den bedste lysmåling.
- Øv hele rutinen 3 gange i træk uden at genstarte appen.

## Installér (SideStore)

**SideStore-source:** `https://raw.githubusercontent.com/Thyxo/RePhoto/main/sidestore/apps.json`

1. Åbn SideStore → **Sources** → **+** → indsæt linket.
2. Installér **Fotos**. Giv adgang til **alle fotos**, første gang appen åbner.
3. Læg ikonet i Dock i stedet for den rigtige Fotos, og læg den rigtige i en mappe.
4. SideStore skal opdateres hver 7. dag. Gør det før et show.

## Udvikling

| Fil | Indhold |
|---|---|
| `ios/project.yml` | XcodeGen (iOS 18+, `dk.thyxo.rephoto`, navn "Fotos") |
| `ios/RePhoto/Model/` | Kort-parser, zoner, hjørner, lys, indstillinger. Ren Swift |
| `ios/RePhoto/Compositor/` | Vision (kort, hænder) og Core Image (det nye kort) |
| `ios/RePhoto/App/` | App-tilstand, billedet med kortet, lydstyrkeknap |
| `ios/RePhoto/Views/` | Bibliotek, fremviser med zoom og gnid, panel, hjørne-editor |
| `ios/RePhoto/Resources/Cards/` | Kortbillederne (`scripts/import-cards.py`) |
| `ios/Tests/main.swift` | Test af parser, zoner, hjørner og lys (kører i CI) |

Lokalt på en Mac: `brew install xcodegen && cd ios && xcodegen && open RePhoto.xcodeproj`.
Test uden Xcode: `swiftc ios/RePhoto/Model/*.swift ios/Tests/main.swift -o /tmp/t && /tmp/t`.
