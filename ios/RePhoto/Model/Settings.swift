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
    var deck = "red"              // bagside, når et kort skal vises med bagsiden op: red | blue

    // Indtastning
    var gridInput = true          // to tryk i biblioteket = kortet
    var viewerInput = true        // to tryk i billedet = næste kort (skifter ved gnid/lydstyrke)
    var practice = false          // vis zonerne
    var haptics = true            // lille vibration når et kort er tastet / når kortet er fundet i billedet

    // Skift
    var changeRub = true          // næste kort kommer, når tilskueren gnider på kortet
    var changeVolume = false      // … eller når en lydstyrkeknap trykkes

    // Realisme
    var brightness = 1.0          // lys på det nye kort (gange det målte)
    var blackLevel = 1.0          // hvor meget sort tryk løftes (gange det målte)
    var softness = 1.0            // sløring (gange det beregnede)
    var grain = 0.02              // korn
    var expand = 0.025            // kortet gøres så meget større end det fundne (dækker det gamle kort helt)
    var keepFingers = true        // fingre over kortet bevares (håndgenkendelse)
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
