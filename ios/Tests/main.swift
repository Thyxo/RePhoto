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

// 2. Firkanten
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

// 3. Kortskiftet (CardSwap) på et kunstigt foto
do {
    // perspektiv frem og tilbage
    let sq = [P2(0, 0), P2(1, 0), P2(1, 1), P2(0, 1)]
    let qd = [P2(10, 20), P2(110, 25), P2(105, 160), P2(12, 150)]
    let hm = Homography.map(sq, qd)!
    check((hm.apply(P2(1, 1)) - qd[2]).length < 1e-6, "perspektiv rammer hjørnet")
    check((hm.inverse!.apply(hm.apply(P2(0.3, 0.7))) - P2(0.3, 0.7)).length < 1e-6, "perspektiv frem og tilbage")

    // mørk baggrund, hvidt kort (lyst til venstre, mørkere til højre), rød rude i midten,
    // en "finger" (hudfarvet) der dækker kortets nederste højre hjørne
    let W = 400, H = 500
    var img = RGBA8(w: W, h: H)
    let (x0, y0, cw, ch) = (100, 80, 215, 300)   // kortet: 215 × 300 ≈ 0,716
    for y in 0..<H {
        for x in 0..<W {
            var c: (Int, Int, Int) = (40, 35, 30)
            let inCard = x >= x0 && x < x0 + cw && y >= y0 && y < y0 + ch
            if inCard {
                let shade = 235 - (x - x0) * 50 / cw
                c = (shade, shade, shade - 10)
                let dx = abs(x - (x0 + cw / 2)), dy = abs(y - (y0 + ch / 2))
                if dx * 3 / 2 + dy < 40 { c = (200, 30, 40) }
            }
            let fx = x - (x0 + cw), fy = y - (y0 + ch)
            if fx * fx + fy * fy < 60 * 60 { c = (215, 160, 135) }
            let o = (y * W + x) * 4
            img.px[o] = UInt8(c.0); img.px[o + 1] = UInt8(c.1); img.px[o + 2] = UInt8(c.2); img.px[o + 3] = 255
        }
    }
    // hjørnerne lidt skævt, som Vision kunne finde dem
    let guess = [P2(104, 86), P2(311, 78), P2(318, 377), P2(98, 384)]
    let sw = CardSwap(image: img, quad: guess)!
    let truth = [P2(100, 80), P2(315, 80), P2(315, 380), P2(100, 380)]
    let err = zip(sw.quad, truth).map { ($0 - $1).length }.max()!
    check(sw.refined && err < 2, "kanterne findes præcist (fejl \(err) px)")
    check(sw.whiteFraction > 0.6, "det gamle kort er en forside (\(sw.whiteFraction))")
    check(sw.fingerPixels > 500, "fingeren over hjørnet findes (\(sw.fingerPixels) px)")
    check(sw.redInk != nil, "det røde tryk måles")
    // nyt kort: hvidt med en sort firkant midt på
    var art = RGBA8(w: 179, h: 250)
    for y in 0..<250 { for x in 0..<179 {
        let o = (y * 179 + x) * 4
        let black = abs(x - 89) < 30 && abs(y - 125) < 30
        let v: UInt8 = black ? 26 : 255
        art.px[o] = v; art.px[o + 1] = v; art.px[o + 2] = v; art.px[o + 3] = 255
    }}
    let o = sw.render(art: art)
    func at(_ x: Int, _ y: Int) -> (r: Int, a: Int) {
        let i = ((y - sw.box.y) * o.w + x - sw.box.x) * 4
        return (Int(o.px[i]), Int(o.px[i + 3]))
    }
    let mid = at(x0 + cw / 2, y0 + ch / 2)
    check(mid.a > 240 && mid.r < 80, "midten bliver det nye korts sorte (\(mid))")
    let side = at(x0 + 30, y0 + ch / 2)
    check(side.a > 240 && abs(side.r - 230) < 12, "papiret beholder lyset (\(side.r))")
    let finger = at(x0 + cw - 15, y0 + ch - 15)
    check(finger.a < 20, "fingeren bliver liggende (alfa \(finger.a))")

    // kortet findes uden Vision, og en firkant om den røde rude taber til kortet
    let found = CardFinder.find(img)
    let ferr = found.first.map { f in zip(f.quad, truth).map { ($0 - $1).length }.max()! } ?? 999
    check(ferr < 8, "kortet findes i fotoet (fejl \(Int(ferr)) px)")
    let pip = [P2(170, 195), P2(245, 195), P2(245, 265), P2(170, 265)]
    let ranked = CardFinder.rank([(pip, CardFinder.score(img, quad: pip)), (truth, CardFinder.score(img, quad: truth))])
    check(ranked.count == 1 && ranked[0].quad == truth, "en pip inde i kortet vælges aldrig")
}

// 3b. Ny metode (CardMatch): kortet er mørkere end baggrunden (modlys) og skråt; det gamle kort genkendes
do {
    func makeArt(_ f: (Double, Double) -> (Int, Int, Int)) -> RGBA8 {
        var a = RGBA8(w: 180, h: 251)
        for y in 0..<251 { for x in 0..<180 {
            let c = f((Double(x) + 0.5) / 180, (Double(y) + 0.5) / 251)
            let o = (y * 180 + x) * 4
            a.px[o] = UInt8(c.0); a.px[o + 1] = UInt8(c.1); a.px[o + 2] = UInt8(c.2); a.px[o + 3] = 255
        }}
        return a
    }
    let white = (255, 255, 255)
    let diamond = makeArt { u, v in abs(u - 0.5) * 1.4 + abs(v - 0.5) < 0.2 ? (200, 20, 30) : white }
    let corners = makeArt { u, v in
        ((u > 0.08 && u < 0.2 && v > 0.06 && v < 0.2) || (u > 0.8 && u < 0.92 && v > 0.8 && v < 0.94)) ? (20, 20, 20) : white }
    let topPip = makeArt { u, v in (u - 0.5) * (u - 0.5) + (v - 0.3) * (v - 0.3) < 0.012 ? (200, 20, 30) : white }
    let lib = CardMatch.Library(arts: [("1D", diamond), ("2S", corners), ("3H", topPip)])
    let truth = [P2(120, 90), P2(330, 104), P2(318, 398), P2(108, 386)]
    let rc = [P2(0, 0), P2(1, 0), P2(1, 1), P2(0, 1)]
    let toCard = Homography.map(truth, rc)!
    let W = 450, H = 500
    var img = RGBA8(w: W, h: H)
    for y in 0..<H { for x in 0..<W {
        var c = (225, 228, 232)          // lyst loft bag kortet
        let uv = toCard.apply(P2(Double(x) + 0.5, Double(y) + 0.5))
        if uv.x >= 0, uv.x < 1, uv.y >= 0, uv.y < 1 {
            let k = (min(250, Int(uv.y * 251)) * 180 + min(179, Int(uv.x * 180))) * 4
            // kortet i skygge: papiret ≈ 150
            c = (Int(corners.px[k]) * 150 / 255, Int(corners.px[k + 1]) * 150 / 255, Int(corners.px[k + 2]) * 145 / 255)
        }
        let o = (y * W + x) * 4
        img.px[o] = UInt8(c.0); img.px[o + 1] = UInt8(c.1); img.px[o + 2] = UInt8(c.2); img.px[o + 3] = 255
    }}
    let r = CardMatch.locate(img, library: lib)
    check(r?.name == "2S", "det gamle kort genkendes (\(r?.name ?? "intet"), \(r?.score ?? 0))")
    let merr = r.map { m in zip(m.quad, truth).map { ($0 - $1).length }.max()! } ?? 999
    check(merr < 3, "hjørnerne passer (fejl \(String(format: "%.1f", merr)) px)")
    // et foto uden kort: intet findes
    var empty = RGBA8(w: 300, h: 300)
    for i in 0..<(300 * 300) { empty.px[i * 4] = 120; empty.px[i * 4 + 1] = 130; empty.px[i * 4 + 2] = 140; empty.px[i * 4 + 3] = 255 }
    check(CardMatch.locate(empty, library: lib) == nil, "intet kort = intet resultat")
    // kendt tryk: kun hvor kortet har tryk
    let ink = CardSwap.inkOf(corners, rot: false, cw: 179, ch: 250, m: 12)
    let rw = 179 + 24
    check(ink[(12 + 30) * rw + 12 + 25] && !ink[(12 + 125) * rw + 12 + 90], "det gamle tryk kendes fra skabelonen")
}

// 3c. Falsk hjemmeskærm: kort-input og analyse af screenshots
do {
    // syntetiske screenshots: sort baggrund, 4 × 6 ikoner (forskellige pr. side), prikker og dock
    let W = 590, H = 1278
    let cols = [29, 168, 309, 448], rows = [122, 262, 401, 541, 680, 820], icon = 112
    func shot(_ page: Int) -> RGBA8 {
        var img = RGBA8(w: W, h: H)
        for i in 0..<(W * H) { img.px[i * 4 + 3] = 255 }
        func fill(_ x0: Int, _ y0: Int, _ w: Int, _ h: Int, _ c: (UInt8, UInt8, UInt8)) {
            for y in y0..<(y0 + h) { for x in x0..<(x0 + w) {
                let o = (y * W + x) * 4; img.px[o] = c.0; img.px[o + 1] = c.1; img.px[o + 2] = c.2
            } }
        }
        for (r, y) in rows.enumerated() { for (c, x) in cols.enumerated() where !(page == 2 && r == 5 && c > 1) {
            fill(x, y, icon, icon, (UInt8(40 + 30 * r), UInt8(60 + 40 * c), UInt8(90 + 50 * page)))
            fill(x + 20, y + icon + 8, icon - 40, 10, (220, 220, 220))   // navnet
        } }
        for d in 0..<3 { fill(W / 2 - 30 + d * 24, 1020, 10, 10, d == page ? (255, 255, 255) : (110, 110, 110)) }   // prikker
        fill(20, 1080, W - 40, 150, (60, 60, 64))   // dock
        fill(20, 10, 80, 22, (255, 255, 255))         // statuslinje
        return img
    }
    if let r = try? HomeAnalyzer.analyze([shot(0), shot(1), shot(2)]) {
        let g = r.geo
        check(g.cols.count == 4 && zip(g.cols, cols).allSatisfy { abs($0 - Double($1)) <= 3 }, "hjemmeskærm: kolonner \(g.cols)")
        check(g.rows.count == 6 && zip(g.rows, rows).allSatisfy { abs($0 - Double($1)) <= 3 }, "hjemmeskærm: rækker \(g.rows)")
        check(abs(g.icon - Double(icon)) <= 3 && g.bg == "#000000", "hjemmeskærm: ikon \(g.icon), baggrund \(g.bg)")
        check(g.dotsTop > 960 && g.dotsTop < 1020, "hjemmeskærm: prikkerne \(g.dotsTop)")
        check(g.occupied[2][5] == "1100" && g.occupied[0][5] == "1111", "hjemmeskærm: felter med ikoner")
        check(g.occupancy(shot(2)) == g.occupied[2] && g.occupancy(shot(0)) == g.occupied[0], "hjemmeskærm: felter målt på en udskiftet side")
        var sw = g
        sw.notes = .init(page: 2, row: 5, col: 1)
        sw.swapPages(0, 2)
        check(sw.occupied[0] == g.occupied[2] && sw.notes == nil, "hjemmeskærm: sider byttes, Fotos-ikonet vælges igen")
        // kort-input: værdi på side 1 (de 4 nederste rækker, kolonne 2-4), K under ikonerne, kulør på side 2
        let mid = { (r: Int, c: Int) in (Double(cols[c] + icon / 2), Double(rows[r] + icon / 2)) }
        let (x1, y1) = mid(2, 1), (x2, y2) = mid(5, 3), (x3, y3) = mid(3, 0)
        check(g.valueAt(g.cellAt(x1, y1)) == 1 && g.valueAt(g.cellAt(x2, y2)) == 12, "hjemmeskærm: værdier 1 og Q")
        check(g.valueAt(g.cellAt(300, Double(rows[5] + icon + 40))) == 13, "hjemmeskærm: K under ikonerne")
        check(g.valueAt(g.cellAt(x3, y3)) == nil && g.suitAt(g.cellAt(x3, y3)) == "H", "hjemmeskærm: kulør ♥ i 3. nederste række")
        check(HomeGeo.card(value: 12, suit: "H", fallback: nil) == "QH" && HomeGeo.card(value: nil, suit: "S", fallback: "10D") == "10S"
              && HomeGeo.card(value: nil, suit: nil, fallback: "AS") == nil, "hjemmeskærm: kortkoder")
    } else { check(false, "hjemmeskærm: analysen fejlede") }
    // samme fil som webapps (Stopwatch+, Notes) bruger
    let geo = HomeGeo(W: 4, H: 8, bg: "#000000", pagesTop: 1, pagesH: 4, dotsTop: 5, dotsH: 3, dockTop: nil, dockH: nil,
                      icon: 1, cols: [0, 1, 2, 3], rows: [1, 2, 3, 4], occupied: [], notes: .init(page: 2, row: 1, col: 1))
    let f = try! HomeSetupFile.make(geo: geo, pages: [Data([1]), Data([2]), Data([3])], bottoms: [Data([4]), Data([5]), Data([6])], icon: Data([7]))
    let back = try? HomeSetupFile.parse(f)
    check(back?.geo == geo && back?.pages[2] == Data([3]) && back?.icon == Data([7]), "hjemmeskærm: fil frem og tilbage")
    check((try? HomeSetupFile.parse(Data("{\"type\":\"x\"}".utf8))) == nil, "hjemmeskærm: forkert fil afvises")
}

// 3d. Tegnepad i kameraet: kulør-swipe og tegnet værdi
do {
    check(SketchInput.suit([P2(100, 300), P2(102, 200), P2(101, 120)]) == "H", "swipe op = hjerter")
    check(SketchInput.suit([P2(300, 200), P2(150, 205)]) == "C", "swipe venstre = klør")
    check(SketchInput.suit([P2(50, 200), P2(220, 190)]) == "S", "swipe højre = spar")
    check(SketchInput.suit([P2(100, 100), P2(110, 260)]) == "D", "swipe ned = ruder")
    check(SketchInput.suit([P2(100, 100), P2(120, 130)]) == nil, "kort strøg er ikke en kulør")
    check(SketchInput.suit([P2(0, 0), P2(100, 100), P2(0, 200)]) == nil, "krumt strøg er ikke en kulør")

    // skabelonerne tegnet lidt skævt, strakt, drejet og bølget (som en hånd) genkendes alle
    func hand(_ strokes: [[P2]], _ k: Int) -> [[P2]] {
        let sh = [0.12, -0.1, 0.05][k % 3], sx = [1.15, 0.85, 1.0][k % 3] * 140, sy = 150.0, rot = [0.08, -0.06, 0.0][k % 3]
        return strokes.map { st in
            var pts: [P2] = []
            for i in 0..<st.count {
                pts.append(st[i])
                if i + 1 < st.count { for j in 1..<4 { pts.append(st[i] + (st[i + 1] - st[i]) * (Double(j) / 4)) } }
            }
            return pts.map { p in
                let x = (p.x + sh * p.y) * sx, y = p.y * sy
                let q = P2(x * cos(rot) - y * sin(rot), x * sin(rot) + y * cos(rot))
                return P2(q.x + 3 * sin(q.y * 0.04 + Double(k)), q.y + 3 * sin(q.x * 0.035 + 1))
            }
        }
    }
    var wrong: [String] = []
    for k in 0..<3 {
        for (v, sh) in Glyphs.shapes {
            let r = Glyphs.recognize(hand(sh, k))
            if r?.value != v { wrong.append("\(Glyphs.name(v))→\(r.map { Glyphs.name($0.value) } ?? "-")") }
        }
    }
    check(wrong.isEmpty, "alle værdier genkendes (\(wrong.joined(separator: " ")))")

    // forløbet: kulør, så værdien, så kortet; derefter klar til et nyt
    var pad = SketchInput()
    check(pad.add([P2(200, 400), P2(200, 250)], at: 0) == "H", "pad: kulør valgt")
    check(pad.waitingForValue, "pad: venter på værdi")
    for st in hand(Glyphs.shapes.first { $0.0 == 12 }!.1, 0) { pad.add(st, at: 1) }
    check(pad.finish() == "QH", "pad: tegnet Q efter swipe op = QH")
    check(!pad.waitingForValue, "pad: klar til et nyt kort")
    check(pad.add([P2(0, 0), P2(5, 5)], at: 2) == nil && !pad.waitingForValue, "pad: et prik uden kulør gør intet")
    pad.add([P2(300, 100), P2(100, 100)], at: 3)
    pad.add([P2(0, 0), P2(1, 1)], at: 20)       // for længe efter swipet: forfra
    check(!pad.waitingForValue || pad.finish() != nil, "pad: timeout")

    // egne eksempler gemmes som JSON og bruges
    let mine = [Glyphs.Sample(v: 7, s: [[P2(0, 0), P2(1, 0), P2(0.2, 1)]])]
    let data = try! JSONEncoder().encode(mine)
    let back = try! JSONDecoder().decode([Glyphs.Sample].self, from: data)
    check(back == mine && Glyphs.templates(user: back).count == Glyphs.templates.count + 1, "egne eksempler gemmes")
}

// 4. Blandingen
let mix = Shuffle.pool(count: 100, length: 250, seed: 7)
check(mix.count == 250 && Set(mix).count == 100, "blanding bruger hele puljen")
check(Shuffle.pool(count: 100, length: 250, seed: 7) == mix, "samme frø = samme bibliotek")

print(failures == 0 ? "ALLE TESTS OK" : "\(failures) FEJL")
exit(failures == 0 ? 0 : 1)
