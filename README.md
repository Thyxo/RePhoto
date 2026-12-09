# RePhoto – kortet på billedet skifter

En iPhone-app, der ligner **Fotos** (iOS 26, Liquid Glass). I tager et foto af tilskueren med et kort i hånden. Tilskueren nævner frit et kort, og når I åbner "Fotos", **er kortet på billedet præcis det kort**. Gnider tilskueren på kortet, skifter det igen til et nyt kort.

Native Swift/SwiftUI-app, der installeres med **SideStore**. Den bygges i GitHub Actions uden Mac.

---

## Effekten

1. En tilskuer tager et kort og holder det op (forsiden eller bagsiden mod kameraet, begge virker).
2. Du tager et foto med **den rigtige Kamera-app**.
3. Tilskueren nævner et kort, fx *hjerter konge*.
4. Du åbner "Fotos" (denne app), taster kortet hemmeligt og viser billedet: tilskueren holder hjerter konge. Der kan zoomes ind på kortet.
5. **Fase 2:** tilskueren nævner et nyt kort. Du taster det, og tilskueren gnider på kortet på skærmen. Det nye kort glider frem under fingeren, og resten toner frem, når fingeren løftes.

## Rutine trin for trin

1. **Tag fotoet** med Kamera. Bed tilskueren holde kortet stille med **forsiden** mod kameraet (et talkort er bedst) og tommelfingeren midt på en langside (ikke på hjørnet med tal og kulør).
2. **Åbn Fotos** (denne app). Den finder selv det nyeste foto og kortet i det på under et sekund. En kort **vibration** betyder, at kortet er fundet (to korte = intet kort fundet, brug panelet).
3. **Tast kortet** med to tryk i biblioteket (se nedenfor). Der åbnes intet billede, mens du taster. En lille vibration = registreret.
4. **Tryk på det nyeste billede** (nederst til højre). Kortet er skiftet, også i miniaturen.
5. **Fase 2 (valgfri):** tast næste kort med to tryk *i billedet* (det ligner, at du skjuler/viser knapperne). Lad tilskueren gnide på kortet: det nye kort kommer frem under fingeren. Holder tilskueren fingeren stille på kortet, toner hele kortet frem. Eller tryk på en lydstyrkeknap (skifter på et øjeblik).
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

- **Kortet findes** med Vision (rektangel-genkendelse): kortets format (63 × 88 mm), en fornuftig størrelse og hvidt papir vinder. Derefter findes **kanterne præcist** (den skarpeste overgang langs hver kant). Finder den forkert, justeres hjørnerne i panelet (gemmes pr. foto).
- **Kun trykket skiftes.** Det gamle korts hvide papir viser præcis, hvordan lyset falder (farvetone, skygger, blank flade). Det måles og glattes ud under trykket ("skygge-kortet"). Det nye kort tegnes som skygge-kortet × det nye tryk. Hvor det gamle kort var hvidt, bliver **fotoets egen støj** liggende, så papiret er pixel for pixel det samme.
- **Farverne** måles på det gamle tryk: det røde og det sorte, som kameraet så dem. Det nye korts rød og sort får samme farve.
- **Skarphed** måles på kanterne af det gamle tryk, og det nye kort sløres lige så meget + kameraets skarphedsfilter og korn.
- **Fingre og andet over kortet:** alt der ikke er papir eller tryk, og som hænger sammen med kortets kant, bliver liggende (fingre, skygger, baggrund ved hjørnerne). Er det gamle kort en bagside, findes fingre på hudfarven.
- Kortet er et lille lag oven på fotoet. Næste kort laves på forhånd, så **skiftet sker på et øjeblik**.
- Prøv selv uden iPhone: `scripts/cardswap-demo.py foto.jpg "x,y x,y x,y x,y" KS ud.jpg` (kræver swiftc).

## Tips til et godt resultat

- Godt, jævnt lys. Kortet skal fylde mindst ca. 5 % af billedet.
- **Forsiden mod kameraet, helst et talkort** (meget hvidt papir = bedste resultat). En bagside virker også, men bedst med hvid kant.
- Kortet holdes fladt og stille. **Bedste greb:** tommelfingeren midt på en langside, hvor papiret er hvidt, ikke på hjørnet med tal og kulør. Så rører fingeren intet gammelt tryk.
- *Gem billedet med kortet* laver en kopi i kamerarullen. Kopien bliver aldrig selv "billedet med kortet".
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
| `ios/RePhoto/Model/` | Kort-parser, zoner, hjørner, **kortskiftet** (`CardSwap`), indstillinger. Ren Swift |
| `ios/RePhoto/Compositor/` | Vision (finder kortet) og billeder ↔ pixels |
| `ios/RePhoto/App/` | App-tilstand, billedet med kortet, lydstyrkeknap |
| `ios/RePhoto/Views/` | Bibliotek, fremviser (UIKit-sider med zoom og gnid), panel, hjørne-editor |
| `ios/RePhoto/Resources/Cards/` | Kortbillederne (`scripts/import-cards.py`) |
| `ios/Tests/main.swift` | Test af parser, zoner, hjørner og kortskiftet (kører i CI) |
| `ios/Tests/Demo/` + `scripts/cardswap-demo.py` | Kortskiftet på et rigtigt foto |

Lokalt på en Mac: `brew install xcodegen && cd ios && xcodegen && open RePhoto.xcodeproj`.
Test uden Xcode: `swiftc ios/RePhoto/Model/*.swift ios/Tests/main.swift -o /tmp/t && /tmp/t`.
