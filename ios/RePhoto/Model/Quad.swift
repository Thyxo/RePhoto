// Kortets fire hjørner i billedet. Normaliserede koordinater 0…1 med origo øverst til venstre.
// Rækkefølgen er kortets egne hjørner: øverst v, øverst h, nederst h, nederst v (kortet står på højkant).
import Foundation

struct P2: Codable, Equatable {
    var x: Double
    var y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    static func + (a: P2, b: P2) -> P2 { P2(a.x + b.x, a.y + b.y) }
    static func - (a: P2, b: P2) -> P2 { P2(a.x - b.x, a.y - b.y) }
    static func * (a: P2, k: Double) -> P2 { P2(a.x * k, a.y * k) }
    var length: Double { (x * x + y * y).squareRoot() }
}

struct Quad: Codable, Equatable {
    var tl: P2, tr: P2, br: P2, bl: P2

    init(tl: P2, tr: P2, br: P2, bl: P2) { self.tl = tl; self.tr = tr; self.br = br; self.bl = bl }

    var points: [P2] { [tl, tr, br, bl] }
    var center: P2 { (tl + tr + br + bl) * 0.25 }

    /// Et kort-formet udgangspunkt midt i billedet (bruges når intet kort findes)
    static func centered(imageW w: Double, imageH h: Double) -> Quad {
        let ch = 0.4 * min(w, h)           // kortets højde i pixels: 40 % af korteste side
        let hh = ch / 2, hw = ch * 0.716 / 2
        let cx = w / 2, cy = h / 2
        return Quad(tl: P2((cx - hw) / w, (cy - hh) / h), tr: P2((cx + hw) / w, (cy - hh) / h),
                    br: P2((cx + hw) / w, (cy + hh) / h), bl: P2((cx - hw) / w, (cy + hh) / h))
    }

    /// Sortér fire vilkårlige punkter rundt om midten: øverst v, øverst h, nederst h, nederst v.
    static func sorted(_ p: [P2]) -> Quad? {
        guard p.count == 4 else { return nil }
        let c = (p[0] + p[1] + p[2] + p[3]) * 0.25
        // vinkel med y nedad: atan2 giver med uret rækkefølge, startende fra venstre
        let byAngle = p.sorted { atan2($0.y - c.y, $0.x - c.x) < atan2($1.y - c.y, $1.x - c.x) }
        // start ved punktet med mindst x+y (øverst til venstre)
        let start = byAngle.indices.min { byAngle[$0].x + byAngle[$0].y < byAngle[$1].x + byAngle[$1].y } ?? 0
        let r = (0..<4).map { byAngle[(start + $0) % 4] }
        return Quad(tl: r[0], tr: r[1], br: r[2], bl: r[3])
    }

    // MARK: Pixelmål (billedets bredde w og højde h i pixels)

    func px(_ p: P2, _ w: Double, _ h: Double) -> P2 { P2(p.x * w, p.y * h) }

    /// Gennemsnitlig bredde (øverste/nederste kant) og højde (venstre/højre kant) i pixels
    func sides(w: Double, h: Double) -> (width: Double, height: Double) {
        let a = (px(tr, w, h) - px(tl, w, h)).length, b = (px(br, w, h) - px(bl, w, h)).length
        let c = (px(bl, w, h) - px(tl, w, h)).length, d = (px(br, w, h) - px(tr, w, h)).length
        return ((a + b) / 2, (c + d) / 2)
    }

    /// Kort side / lang side (et kort er 63 × 88 mm = 0,716)
    func aspect(w: Double, h: Double) -> Double {
        let s = sides(w: w, h: h)
        let lo = min(s.width, s.height), hi = max(s.width, s.height)
        return hi > 0 ? lo / hi : 0
    }

    /// Areal i pixels (skolisse-formlen)
    func area(w: Double, h: Double) -> Double {
        let q = points.map { px($0, w, h) }
        var a = 0.0
        for i in 0..<4 { let j = (i + 1) % 4; a += q[i].x * q[j].y - q[j].x * q[i].y }
        return abs(a) / 2
    }

    /// Drej hvilket hjørne der er kortets øverste venstre (én kvart omgang pr. trin)
    func rotated(_ quarterTurns: Int) -> Quad {
        var q = self
        let n = ((quarterTurns % 4) + 4) % 4
        for _ in 0..<n { q = Quad(tl: q.bl, tr: q.tl, br: q.tr, bl: q.br) }
        return q
    }

    /// Sørg for at kortet står på højkant: er den øverste kant længst, drejes én kvart omgang.
    func portrait(w: Double, h: Double) -> Quad {
        let s = sides(w: w, h: h)
        return s.width > s.height ? rotated(1) : self
    }

    /// Gør kortet `f` større (fx 0,02 = 2 %) omkring midten, målt i pixels
    func expanded(_ f: Double, w: Double, h: Double) -> Quad {
        let c = px(center, w, h)
        func e(_ p: P2) -> P2 {
            let q = px(p, w, h)
            let r = c + (q - c) * (1 + f)
            return P2(r.x / w, r.y / h)
        }
        return Quad(tl: e(tl), tr: e(tr), br: e(br), bl: e(bl))
    }

    /// Ligger punktet (normaliseret) inde i firkanten? (konveks firkant)
    func contains(_ p: P2) -> Bool {
        let q = points
        var sign = 0.0
        for i in 0..<4 {
            let a = q[i], b = q[(i + 1) % 4]
            let cross = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
            if cross != 0 {
                if sign == 0 { sign = cross } else if (cross > 0) != (sign > 0) { return false }
            }
        }
        return true
    }

    /// Omsluttende rektangel (normaliseret)
    var bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        let xs = points.map(\.x), ys = points.map(\.y)
        return (xs.min()!, ys.min()!, xs.max()!, ys.max()!)
    }

    /// Ligger et hjørne helt ude ved billedkanten? (typisk en skærm eller ramme, ikke et kort)
    func touchesEdge(margin: Double = 0.01) -> Bool {
        points.contains { $0.x < margin || $0.y < margin || $0.x > 1 - margin || $0.y > 1 - margin }
    }

    /// Point for hvor meget firkanten ligner et kort (0…1): format, størrelse og afstand til kanten
    func cardScore(w: Double, h: Double, confidence: Double) -> Double {
        let r = aspect(w: w, h: h)
        let aspectScore = exp(-pow((r - 0.716) / 0.13, 2))
        let frac = area(w: w, h: h) / max(1, w * h)
        let sizeScore: Double = frac < 0.002 ? 0.15 : frac < 0.006 ? 0.6 : frac > 0.45 ? 0.2 : frac > 0.3 ? 0.6 : 1
        return confidence * aspectScore * sizeScore * (touchesEdge() ? 0.4 : 1)
    }
}
