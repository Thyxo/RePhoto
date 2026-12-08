// Hemmelig indtastning med to tryk: 1. tryk = værdi, 2. tryk = kulør. Skærmen er delt i usynlige zoner.
//
//  Værdi (4 × 4):          Kulør (kvadranter, CHaSeD):
//  ┌───┬───┬───┬───┐       ┌───────┬───────┐
//  │ A │ 2 │ 3 │ 4 │       │   ♣   │   ♥   │
//  ├───┼───┼───┼───┤       │       │       │
//  │ 5 │ 6 │ 7 │ 8 │       ├───────┼───────┤
//  ├───┼───┼───┼───┤       │   ♠   │   ♦   │
//  │ 9 │10 │ J │ Q │       │       │       │
//  ├───┴───┴───┴───┤       └───────┴───────┘
//  │       K       │
//  └───────────────┘
import Foundation

enum Zones {
    /// Den del af skærmen (lodret, 0…1), zonerne fylder. Over/under ligger titel, knapper og fanebjælke.
    struct Band: Equatable {
        var top: Double
        var bottom: Double
        static let library = Band(top: 0.15, bottom: 0.88)
        static let viewer = Band(top: 0.15, bottom: 0.80)
        func y(_ screenY: Double) -> Double? {
            guard screenY >= top, screenY <= bottom, bottom > top else { return nil }
            return (screenY - top) / (bottom - top)
        }
    }

    static let rankGrid: [[Int]] = [[1, 2, 3, 4], [5, 6, 7, 8], [9, 10, 11, 12], [13, 13, 13, 13]]
    static let suitGrid: [[Suit]] = [[.clubs, .hearts], [.spades, .diamonds]]

    /// x, y: 0…1 inden for båndet
    static func rank(x: Double, y: Double) -> Int {
        let c = min(3, max(0, Int(x * 4))), r = min(3, max(0, Int(y * 4)))
        return rankGrid[r][c]
    }

    static func suit(x: Double, y: Double) -> Suit {
        let c = x < 0.5 ? 0 : 1, r = y < 0.5 ? 0 : 1
        return suitGrid[r][c]
    }
}

/// Tilstanden for de to tryk. Første tryk huskes i `timeout` sekunder.
struct TapInput {
    var rank: Int?
    var at: Double = 0
    var timeout: Double = 12

    /// x, y: skærmpunkt 0…1. Returnerer kortet, når andet tryk er lavet; nil ellers (også hvis trykket er uden for båndet).
    mutating func tap(x: Double, y screenY: Double, band: Zones.Band, now: Double) -> Card? {
        guard let y = band.y(screenY), x >= 0, x <= 1 else { return nil }
        if let r = rank, now - at <= timeout {
            rank = nil
            return Card(r, Zones.suit(x: x, y: y))
        }
        rank = Zones.rank(x: x, y: y)
        at = now
        return nil
    }

    var waitingForSuit: Bool { rank != nil }
    mutating func reset() { rank = nil }
}
