// Et spillekort (værdi 1–13 + kulør) og en parser, der forstår "KH", "10♦", "hjerter dame", "queen of hearts" osv.
import Foundation

enum Suit: Int, CaseIterable, Codable {
    case spades, hearts, clubs, diamonds

    /// Bogstav i filnavnet (AS.png, 10H.png …)
    var letter: String { ["S", "H", "C", "D"][rawValue] }
    var symbol: String { ["♠", "♥", "♣", "♦"][rawValue] }
    var danish: String { ["spar", "hjerter", "klør", "ruder"][rawValue] }
    var isRed: Bool { self == .hearts || self == .diamonds }
}

struct Card: Hashable, Codable, CustomStringConvertible {
    var rank: Int      // 1 = es … 11 = knægt, 12 = dame, 13 = konge
    var suit: Suit

    init(_ rank: Int, _ suit: Suit) {
        self.rank = min(13, max(1, rank))
        self.suit = suit
    }

    static let all: [Card] = Suit.allCases.flatMap { s in (1...13).map { Card($0, s) } }

    var rankText: String {
        switch rank {
        case 1: return "A"
        case 11: return "J"
        case 12: return "Q"
        case 13: return "K"
        default: return "\(rank)"
        }
    }

    /// "KH", "10S", "AD": også navnet på billedfilen i Resources/Cards
    var code: String { rankText + suit.letter }
    /// "K♥"
    var label: String { rankText + suit.symbol }
    var danishName: String {
        let r = ["es", "to", "tre", "fire", "fem", "seks", "syv", "otte", "ni", "ti", "knægt", "dame", "konge"][rank - 1]
        return "\(suit.danish) \(r)"
    }
    var description: String { label }

    init?(code: String) {
        guard let c = Card.parse(code) else { return nil }
        self = c
    }

    // MARK: Parser

    private static let suitWords: [String: Suit] = [
        "spar": .spades, "spades": .spades, "spade": .spades, "♠": .spades, "♤": .spades,
        "hjerter": .hearts, "hjerte": .hearts, "hearts": .hearts, "heart": .hearts, "♥": .hearts, "♡": .hearts,
        "klør": .clubs, "kløver": .clubs, "klor": .clubs, "klover": .clubs, "clubs": .clubs, "club": .clubs, "♣": .clubs, "♧": .clubs,
        "ruder": .diamonds, "rude": .diamonds, "diamonds": .diamonds, "diamond": .diamonds, "♦": .diamonds, "♢": .diamonds,
    ]

    private static let rankWords: [String: Int] = [
        "es": 1, "ess": 1, "ace": 1, "a": 1, "1": 1,
        "to": 2, "two": 2, "tre": 3, "three": 3, "fire": 4, "four": 4, "fem": 5, "five": 5,
        "seks": 6, "six": 6, "syv": 7, "seven": 7, "otte": 8, "eight": 8, "ni": 9, "nine": 9,
        "ti": 10, "ten": 10,
        "knægt": 11, "knaegt": 11, "bonde": 11, "jack": 11, "j": 11, "kn": 11, "11": 11,
        "dame": 12, "queen": 12, "q": 12, "12": 12,
        "konge": 13, "king": 13, "k": 13, "13": 13,
    ]

    private static let suitLetters: [Character: Suit] = ["s": .spades, "h": .hearts, "c": .clubs, "d": .diamonds]

    /// Forstår koder ("KH", "10d", "qs", "7♦", "♦7") og ord ("hjerter dame", "dame hjerter", "queen of hearts").
    static func parse(_ input: String) -> Card? {
        // emoji-varianter (♠️ = ♠ + U+FE0F) fjernes først, så symbolerne kan findes
        let plain = String(String.UnicodeScalarView(input.unicodeScalars.filter { $0.value != 0xFE0F }))
        var s = plain.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        // kulør-symboler bliver til ord med mellemrum omkring
        for (sym, name) in [("♠", "spar"), ("♤", "spar"), ("♥", "hjerter"), ("♡", "hjerter"), ("❤", "hjerter"), ("♣", "klør"),
                            ("♧", "klør"), ("♦", "ruder"), ("♢", "ruder")] {
            s = s.replacingOccurrences(of: sym, with: " \(name) ")
        }
        let tokens = s.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
        guard !tokens.isEmpty else { return nil }

        // 1) én kompakt kode: "kh", "10s", "as", "1d"
        if tokens.count == 1, let c = compact(tokens[0]) { return c }

        // 2) ord: første værdi og første kulør
        var rank: Int?, suit: Suit?
        for t in tokens {
            if suit == nil, let su = suitWords[t] { suit = su; continue }
            if rank == nil, let r = rankWords[t] { rank = r; continue }
            if rank == nil, let n = Int(t), (1...13).contains(n) { rank = n; continue }
            // "kh" som del af en sætning
            if rank == nil, suit == nil, let c = compact(t) { return c }
            // enkelt kulør-bogstav efter værdien ("k h")
            if rank != nil, suit == nil, t.count == 1, let su = suitLetters[t.first!] { suit = su }
        }
        if let rank, let suit { return Card(rank, suit) }
        return nil
    }

    private static func compact(_ t: String) -> Card? {
        guard t.count >= 2, let last = t.last, let suit = suitLetters[last] else { return nil }
        let r = String(t.dropLast())
        if let n = Int(r), (1...13).contains(n) { return Card(n, suit) }
        switch r {
        case "a", "e": return Card(1, suit)
        case "j", "kn", "b": return Card(11, suit)
        case "q": return Card(12, suit)
        case "k": return Card(13, suit)
        default: return nil
        }
    }
}
