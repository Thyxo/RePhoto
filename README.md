# RePhoto – kortet på billedet skifter

En iPhone-app, der ligner **Fotos** (iOS 26, Liquid Glass). I tager et foto af tilskueren med et kort i hånden. Tilskueren nævner frit et kort, og når tilskueren åbner "Fotos", **er kortet på billedet præcis det kort**. Billedet opfører sig som et helt almindeligt foto: zoom og bladr frit.

Native Swift/SwiftUI-app, der installeres med **SideStore**. Den bygges i GitHub Actions uden Mac.

---

## Effekten

1. En tilskuer tager et kort og holder det op (forsiden mod kameraet er bedst).
2. Du tager et foto med **den rigtige Kamera-app**.
3. Tilskueren nævner et kort, fx *hjerter konge*.
4. Du vælger kortet uset i "Fotos" (denne app) og giver tilskueren telefonen. Tilskueren holder hjerter konge på billedet og kan zoome ind på kortet.

## Rutine trin for trin

1. **Tag fotoet** med Kamera. Bed tilskueren holde kortet stille med **forsiden** mod kameraet (et talkort er bedst) og tommelfingeren midt på en langside (ikke på hjørnet med tal og kulør).
2. **Vælg kortet uset:** åbn "Fotos" (denne app), **hold fingeren ½ sek. på "Bibliotek"**. Kortlisten med alle 52 kort kommer frem. Tryk på kortet, og listen lukker. Øverst i listen ses fotoet med den fundne ramme (grøn) og "Klar – swipe over kortet", når kortet er tegnet.
3. **Åbn billedet** (nederst til højre). Det viser det valgte kort (fake), også i miniaturen.
4. **Swipe oppefra og ned hen over kortet** (start gerne over kortet). Kun den retning virker. Billedet står helt stille imens (ingen bladring, intet træk ned). Kortet forsvinder bag fingeren, og det ægte foto kommer frem; resten toner væk, når fingeren løftes. Vælg kortet igen i kortlisten for at gentage.
   **Eller tryk på lyd ned** (med billedet fremme): kortet skifter med det samme, uden at røre skærmen. Lydstyrken ændrer sig ikke, og der vises ingen lydstyrke-boble. Slås fra i panelet (*Lyd ned = kortet skifter*).
5. **Nulstil:** kortlisten → *Originalen (intet kort)*.

**Vælg kortet før fotoet:** kortet huskes, også når appen lukkes, og lægges på det nyeste foto, så snart appen åbnes. Ved en fast forudsigelse (eller via relæet) kan kortet altså vælges, før fotoet tages. Når appen åbnes, er det allerede klar.

**Andre måder** (panelet, *Swipe*): *Fake → ægte* (standard), *Ægte → fake* (billedet viser det ægte foto, og swipet bringer kortet frem) eller *Altid fake* (intet swipe).

**Intet skifter, mens billedet ses.** Et nyt foto, et nyt kort (fx via relæet) eller et bedre fund vises først, når man går væk fra billedet. Foto og kort skiftes altid samlet.

Kortet kan også komme via **relæet** (fx fra Fake Google, Noter+ eller en Genvej).

### Appens eget kamera med tegnepad (v2.0)

Hele tricket kan laves i appen. Kamera-UI'en er taget fra [digital-change](https://github.com/Thyxo/digital-change) (KameraPlus), målt på iPhones Kamera.

1. **Åbn kameraet:** kamera-knappen i kortlisten, panelet (*Åbn kameraet*) eller *Start i kameraet*.
2. **Tryk på kortet** i søgeren. Den gule firkant sætter fokus og lys dér, og appen husker punktet: kortet findes kun dér (et lyst vindue i baggrunden kan ikke vinde).
3. **Tag billedet** (udløseren eller lyd ned). Det gemmes også i den rigtige kamerarulle.
4. **Tegn kortet i søgeren** (usynligt): swipe mod kuløren, op ♥, venstre ♣, højre ♠, ned ♦. Tegn så værdien: A, 2-10 (eller X), J, Q, K. Efter en kort pause er kortet valgt (uden vibration), og miniaturen nederst til venstre viser det skiftede kort.
5. **Tryk på miniaturen** nederst til venstre: "Fotos" åbner på billedet. Det tegnede kort står allerede på billedet (fake), og swipet virker som normalt (*Swipe* i panelet).

Hold øverst til venstre i kameraet = kortlisten. **Lær appen din håndskrift** (panelet → *Lær min håndskrift*: hver værdi 3 gange, ca. 1 min.). Genkendelsen bliver langt sikrere. *Øv* viser, hvad der blev læst. Panelet: streg (Ingen, Svag, Tydelig), pause før kortet vælges, lille vibration, bag- eller frontkamera.

### Falsk hjemmeskærm (kortet indtastes med swipes)

Samme hjemmeskærm og samme kort-input som i dine webapps (Stopwatch+, `fakehome.js`), bygget nativt ind i appen.

1. **Opsæt én gang:** panelet → *Falsk hjemmeskærm* → *Opsæt egen hjemmeskærm*. Enten 3 screenshots (ensfarvet mørk baggrund, Fotos-ikonet på side 3), som måles automatisk, eller *Importér fra en webapp*: i Stopwatch+/Notes → Egen hjemmeskærm → Del til andre apps → Gem i Filer, og vælg filen her. Editoren åbner: tryk på Fotos-ikonet (siden flyttes selv til plads 3), byt rundt på siderne med pilene, *Udskift side N* med et nyt screenshot, og *Vis felter* viser værdi- og kulør-felterne. → *Gem og brug*. En gemt opsætning kan altid åbnes igen med *Redigér*.
2. **Perform:** kortlisten → **huset** (eller panelet). Hjemmeskærmen vises (din rigtige statuslinje ovenpå).
3. **Indtast kortet**, mens du "leder efter Fotos":
   - **Side 1 → 2 = værdien.** Start swipet på et ikon i de 4 nederste rækker, kolonne 2-4: 1·2·3 / 4·5·6 / 7·8·9 / 10·J·Q (oppefra). **K** = det tomme felt under ikonerne.
   - **Side 2 → 3 = kuløren.** Start swipet hvor som helst i rækken: 4. nederste = ♣, 3. = ♥, 2. = ♠, nederste = ♦.
   - Swiper du forkert, så swipe tilbage og om igen (det sidste swipe tæller). Mangler værdi eller kulør, beholdes den del fra kortet før.
4. **Tryk på Fotos:** appen vokser ud af ikonet som på iPhone, og det nyeste foto har allerede det nye kort.

3 tryk på et tomt sted på hjemmeskærmen = kortlisten. *Start i hjemmeskærmen* (panelet) viser den, så snart appen åbnes.

## Hemmeligt panel

**Tandhjulet øverst i kortlisten** (hold ½ sek. på "Bibliotek").

| Område | Indhold |
|---|---|
| Billedet | Forhåndsvisning med den fundne ramme (grøn), det valgte kort, *Justér kortets hjørner* (med lup), *Prøv igen – næste bud* (fotoet analyseres forfra, og næste fund bruges: den anden metode, så de næstbedste firkanter), *Vis fingre*, *Nulstil* |
| Kortet | Alle 52 kort (som kortlisten), *Swipe* (fake → ægte / ægte → fake / altid fake), vibration ved valg |
| Hvilket foto | *Nyeste* (standard) eller *Valgt* (et bestemt foto fra kamerarullen) |
| Realisme | Lys, sort-niveau, blødhed, korn, kortets størrelse, bevar fingre, drej kortet |
| Falsk hjemmeskærm | *Perform*, opsætning (screenshots eller import fra webapps, del til webapps), *Start i hjemmeskærmen* |
| Relæ | Rum-kode, felter, test-afsendelse |
| Kamerarulle | Antal ægte fotos, *Gem billedet med kortet i kamerarullen* (så tilskueren kan få det tilsendt) |

## Sådan virker tricket

- **Kortet findes** to veje: Vision (rektangler) og appens egen søgning efter det største lyse område med et korts form (`CardFinder`, virker også når en finger dækker et hjørne). Alle bud får point for en lys kant hele vejen rundt, kontrast til baggrunden og størrelse; et bud inde i et andet (en pip, et halvt kort) taber. Derefter findes **kanterne præcist** (den skarpeste overgang langs hver kant). Finder den forkert, justeres hjørnerne i panelet (gemmes pr. foto).
- **Ny metode (beta)**, panelet → "Find kortet: Ny (beta)" (`CardMatch`): kortets fire lige kanter findes (Hough-linjer, også når kortet er mørkere end baggrunden, fx i modlys), og hvert bud sammenlignes med alle 52 Bicycle-kort. Det bedste kort lægges ned over fotoet, og hjørnerne flyttes, til tryk og kanter passer (fingre tæller ikke med). Så er hjørnerne præcise, alt der ikke er et kort falder fra, og det vides, hvor det gamle tryk er: kun dér kan noget blive til "tryk" (skygger og hud kan ikke). Panelet viser det genkendte kort. Andre kortspil (fx Tally-Ho) genkendes ikke; så bruges den klassiske.
- **Kun trykket skiftes.** Det gamle korts hvide papir viser præcis, hvordan lyset falder (farvetone, skygger, blank flade). Det måles og glattes ud under trykket ("skygge-kortet"). Det nye kort tegnes som skygge-kortet × det nye tryk. Hvor det gamle kort var hvidt, bliver **fotoets egen støj** liggende, så papiret er pixel for pixel det samme. Hvor det gamle tryk var, lånes kornet fra hvidt papir længere væk, og den lyse kant, kameraets skarphedsfilter laver rundt om trykket, bruges ikke (ellers ses "spøgelseslinjer" af det gamle kort).
- **Farverne** måles på det gamle tryk væk fra fingeren: det røde og det sorte, som kameraet så dem. Det nye korts rød og sort får samme farve. Havde det gamle kort intet rødt (♣/♠), kan rød hud ved neglene aldrig blive til "tryk".
- **Skarphed** måles på kanterne af det gamle tryk, og det nye kort sløres lige så meget + kameraets skarphedsfilter og korn.
- **Fingre og andet over kortet:** alt der ikke er papir eller tryk, og som hænger sammen med kortets kant, bliver liggende (fingre, skygger, baggrund ved hjørnerne). Er det gamle kort en bagside, findes fingre på hudfarven.
- Kortet er et lille lag oven på fotoet, så det kan zoomes skarpt.
- Prøv selv uden iPhone: `scripts/cardswap-demo.py foto.jpg auto KS ud.jpg` (eller fire hjørner i stedet for `auto`, eller `match` for den nye metode; kræver swiftc).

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
| `ios/RePhoto/Model/` | Kort-parser, hjørner, **kortsøgning** (`CardFinder`, ny: `CardMatch`), **kortskiftet** (`CardSwap`), indstillinger. Ren Swift |
| `ios/RePhoto/Compositor/` | Vision (finder kortet) og billeder ↔ pixels |
| `ios/RePhoto/App/` | App-tilstand, billedet med kortet |
| `ios/RePhoto/Views/` | Bibliotek, fremviser (UIKit-sider med zoom), kortliste, panel, hjørne-editor |
| `ios/RePhoto/Resources/Cards/` | Kortbillederne (`scripts/import-cards.py`) |
| `ios/Tests/main.swift` | Test af parser, hjørner, kortsøgning og kortskiftet (kører i CI) |
| `ios/Tests/Demo/` + `scripts/cardswap-demo.py` | Kortskiftet på et rigtigt foto |

Lokalt på en Mac: `brew install xcodegen && cd ios && xcodegen && open RePhoto.xcodeproj`.
Test uden Xcode: `swiftc ios/RePhoto/Model/*.swift ios/Tests/main.swift -o /tmp/t && /tmp/t`.
