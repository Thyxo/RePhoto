// Indstillinger (hemmeligt panel). Gemmes i UserDefaults; manglende nøgler får standardværdien.
import Foundation

struct Settings: Codable, Equatable {
    // Bibliotek
    var itemCount = 1847          // antal emner i biblioteket
    var itemsWord = "emner"       // "1.847 emner"
    var realCount = 60            // antal ægte (nyeste) fotos nederst
    var seed: UInt64 = 0          // 0 = vælg et nyt ved første start

    // Billedet med kortet
    var source = "latest"         // latest (nyeste foto) | pinned (valgt i panelet)
    var pinnedID = ""             // PHAsset.localIdentifier for det valgte foto
    var reveal = "swipe"          // swipe (fake → ægte: kortet forsvinder ved swipe) | swipeIn (ægte → fake) | ready (fake hele tiden)
    var method = "classic"       // classic (lyse områder) | match (beta: kortets kanter + genkendelse af det gamle kort)
    var deck = "red"              // bagside, når et kort skal vises med bagsiden op: red | blue

    // Falsk hjemmeskærm
    var homeOnStart = false       // appen starter i den falske hjemmeskærm
    var volumeDown = true         // lyd ned = kortet skifter (som et færdigt swipe), mens billedet vises

    // Kameraet (appens eget, med tegnepad)
    var cameraOnStart = false     // appen starter i kameraet
    var camBack = true            // bagkameraet (false = frontkameraet)
    var camReveal = "swipeIn"     // swipe for fotos taget i appens kamera (som `reveal`): ægte først, swipe = kortet
    var drawTrace = "none"        // strøg i søgeren: none (usynlige) | faint | clear
    var drawPause = 0.9           // sekunder uden strøg = værdien er tegnet færdig
    var drawHaptic = false        // lille vibration når kortet er tegnet

    // Kortlisten
    var haptics = true            // lille vibration når et kort er valgt

    // Realisme
    var brightness = 1.0          // lys på det nye kort (gange det målte)
    var blackLevel = 1.0          // hvor meget sort tryk løftes (gange det målte)
    var softness = 1.0            // sløring (gange det beregnede)
    var noise = 1.0               // korn (gange fotoets egen støj)
    var sharpen = 0.5             // som kameraets skarphedsfilter
    var keepFingers = true        // fingre og andet over kortet bevares
    var turns = 0                 // ekstra kvarte omgange

    // Relæ
    var room = ""                 // relæ-rum (samme kode som i de andre apps)
    var listenCard = true         // feltet "kort" { "card": "KH" } / { "q": "hjerter konge" }
    var listenGoogle = false      // feltet "google" (søgning fra Fake Google)
    var listenForce = false       // feltet "force" (navn fra Noter+)

    init() {}

    static let key = "rephoto.settings.v1"

    static func load() -> Settings {
        let def = Settings()
        guard let data = UserDefaults.standard.data(forKey: key),
              let stored = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defData = try? JSONEncoder().encode(def),
              var dict = try? JSONSerialization.jsonObject(with: defData) as? [String: Any] else { return def }
        dict.merge(stored) { _, new in new }
        guard let merged = try? JSONSerialization.data(withJSONObject: dict),
              let s = try? JSONDecoder().decode(Settings.self, from: merged) else { return def }
        return s
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Settings.key) }
    }
}

/// Blanding af puljen til biblioteket: tilfældig rækkefølge, gentaget, så ens billeder står langt fra hinanden.
enum Shuffle {
    static func pool(count poolCount: Int, length: Int, seed: UInt64) -> [Int] {
        guard poolCount > 0 else { return [] }
        var rng = SplitMix64(seed: seed)
        var out: [Int] = []
        out.reserveCapacity(length)
        while out.count < length {
            var round = Array(0..<poolCount)
            round.shuffle(using: &rng)
            if poolCount > 60 {
                let tail = Set(out.suffix(20))
                for i in 0..<20 where tail.contains(round[i]) { round.swapAt(i, Int.random(in: 20..<poolCount, using: &rng)) }
            }
            out.append(contentsOf: round)
        }
        return Array(out.prefix(length))
    }
}
