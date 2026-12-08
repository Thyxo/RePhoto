// Hurtig test af den rene logik (kører i CI før buildet):
// swiftc ios/RePhoto/Model/*.swift ios/Tests/main.swift -o /tmp/t && /tmp/t
import Foundation

var failures = 0
func check(_ ok: Bool, _ msg: String) { if !ok { failures += 1; print("FEJL:", msg) } else { print("ok:", msg) } }

// 1. Kort-parseren
let cases: [(String, String?)] = [
    ("KH", "KH"), ("kh", "KH"), ("10d", "10D"), ("10♦", "10D"), ("♦10", "10D"), ("as", "AS"), ("1C", "AC"),
    ("Q♠️", "QS"), ("hjerter dame", "QH"), ("Dame hjerter", "QH"), ("klør konge", "KC"), ("kløver 7", "7C"),
    ("ruder es", "AD"), ("spar knægt", "JS"), ("queen of hearts", "QH"), ("Ace of Spades", "AS"), ("seven of clubs", "7C"),
    ("ruder ti", "10D"), ("K h", "KH"), ("hjerter", nil), ("konge", nil), ("", nil), ("hej", nil), ("14s", nil),
]
for (s, want) in cases {
    check(Card.parse(s)?.code == want, "parse \"\(s)\" → \(want ?? "nil") (fik \(Card.parse(s)?.code ?? "nil"))")
}
check(Card.all.count == 52 && Set(Card.all.map(\.code)).count == 52, "52 forskellige kort")
for c in Card.all { check(Card.parse(c.code) == c && Card.parse(c.label) == c && Card.parse(c.danishName) == c, "tur/retur \(c.code)") }

// 2. Zonerne
let band = Zones.Band(top: 0, bottom: 1)
check(Zones.rank(x: 0.1, y: 0.1) == 1 && Zones.rank(x: 0.9, y: 0.1) == 4, "A og 4 i øverste række")
check(Zones.rank(x: 0.6, y: 0.6) == 11 && Zones.rank(x: 0.9, y: 0.6) == 12, "J og Q")
check(Zones.rank(x: 0.1, y: 0.95) == 13 && Zones.rank(x: 0.9, y: 0.95) == 13, "K er hele nederste række")
check(Zones.suit(x: 0.2, y: 0.2) == .clubs && Zones.suit(x: 0.8, y: 0.2) == .hearts
      && Zones.suit(x: 0.2, y: 0.8) == .spades && Zones.suit(x: 0.8, y: 0.8) == .diamonds, "CHaSeD-kvadranter")
var input = TapInput()
check(input.tap(x: 0.9, y: 0.95, band: band, now: 0) == nil && input.waitingForSuit, "første tryk: K")
check(input.tap(x: 0.8, y: 0.2, band: band, now: 1)?.code == "KH", "andet tryk: K♥")
_ = input.tap(x: 0.1, y: 0.1, band: band, now: 10)
check(input.tap(x: 0.1, y: 0.1, band: band, now: 30) == nil && input.rank == 1, "timeout starter forfra")
var lib = TapInput()
check(lib.tap(x: 0.5, y: 0.05, band: .library, now: 0) == nil && !lib.waitingForSuit, "tryk over båndet ignoreres")

// 3. Firkanten
let W = 4000.0, H = 3000.0
let q = Quad(tl: P2(0.4, 0.3), tr: P2(0.5, 0.3), br: P2(0.5, 0.48), bl: P2(0.4, 0.48))
check(abs(q.aspect(w: W, h: H) - (400.0 / 540.0)) < 0.001, "format i pixels")
check(Quad.sorted([q.br, q.tl, q.bl, q.tr]) == q, "sortering af hjørner")
let side = Quad(tl: P2(0.3, 0.4), tr: P2(0.5, 0.4), br: P2(0.5, 0.5), bl: P2(0.3, 0.5))   // liggende kort
let up = side.portrait(w: W, h: H)
let s2 = up.sides(w: W, h: H)
check(s2.height > s2.width, "liggende kort drejes op på højkant")
check(q.rotated(4) == q && q.rotated(1).rotated(3) == q, "drejning går i ring")
let big = q.expanded(0.1, w: W, h: H)
check(abs(big.area(w: W, h: H) / q.area(w: W, h: H) - 1.21) < 0.001, "udvidelse 10 % = 21 % større areal")
check(q.contains(q.center) && !q.contains(P2(0.1, 0.1)), "punkt inde/ude")
check(q.cardScore(w: W, h: H, confidence: 1) > 0.8, "kort-lignende firkant får høj score")
let screen = Quad(tl: P2(0, 0), tr: P2(1, 0), br: P2(1, 1), bl: P2(0, 1))
check(screen.cardScore(w: W, h: H, confidence: 1) < 0.1, "hele billedet er ikke et kort")
let c = Quad.centered(imageW: W, imageH: H)
check(abs(c.aspect(w: W, h: H) - 0.716) < 0.01 && c.sides(w: W, h: H).height > c.sides(w: W, h: H).width, "standardkort i midten står på højkant")

// 4. Lyset
do {
    // kort med hvid kant (0,8 til venstre, 0,6 til højre) og mørkt mønster i midten
    let w = 40, h = 56
    var px = [Float](repeating: 0, count: w * h * 3)
    for y in 0..<h {
        for x in 0..<w {
            let border = x < 4 || y < 4 || x >= w - 4 || y >= h - 4
            let white: Float = x < w / 2 ? 0.8 : 0.6
            let v: Float = border ? white : 0.15
            let o = (y * w + x) * 3
            px[o] = v; px[o + 1] = v * 0.95; px[o + 2] = v * 0.9
        }
    }
    let e = Lighting.estimate(rgb: px, w: w, h: h)
    check(abs(e.white[0].x - 0.8) < 0.02 && abs(e.white[1].x - 0.6) < 0.02, "hvid måles pr. felt (\(e.white[0].x), \(e.white[1].x))")
    check(e.white[0].z < e.white[0].x, "farvetonen bevares (varmt lys)")
    check(e.black > 0.05 && e.black < 0.15, "sort-niveau (\(e.black))")
    check(abs(Lighting.linear(1) - 1) < 0.0001 && abs(Lighting.linear(0.5) - 0.214) < 0.001, "sRGB → lineær")
}

// 5. Blandingen
let mix = Shuffle.pool(count: 100, length: 250, seed: 7)
check(mix.count == 250 && Set(mix).count == 100, "blanding bruger hele puljen")
check(Shuffle.pool(count: 100, length: 250, seed: 7) == mix, "samme frø = samme bibliotek")

print(failures == 0 ? "ALLE TESTS OK" : "\(failures) FEJL")
exit(failures == 0 ? 0 : 1)
