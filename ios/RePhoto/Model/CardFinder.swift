// Finder kortet i fotoet uden Vision: det største lyse, rektangulære område med et korts form.
// Bruges sammen med Visions firkanter; `score` vurderer enhver firkant ens (lys kant inden for, kontrast udenfor,
// størrelse), så en hjerte-pip eller en hylde aldrig vinder over selve kortet.
// Ren Swift, så det kan testes på Linux med rigtige fotos.
import Foundation

enum CardFinder {
    nonisolated(unsafe) static var debug = false
    /// Lille gråtone-udgave af fotoet (hurtigt at arbejde på)
    struct Small {
        let w: Int, h: Int
        let scale: Double          // foto-pixels pr. lille pixel
        let L: [Float]             // lysstyrke 0…1 (sRGB-værdier)
        let S: [Float]             // farvemætning 0…1
    }

    static func small(_ img: RGBA8, maxSide: Int = 480) -> Small {
        let f = max(1, Int((Double(max(img.w, img.h)) / Double(maxSide)).rounded(.up)))
        let w = img.w / f, h = img.h / f
        var L = [Float](repeating: 0, count: w * h), S = L
        img.px.withUnsafeBufferPointer { p in
            for y in 0..<h {
                for x in 0..<w {
                    var r = 0, g = 0, b = 0
                    for j in 0..<f {
                        var k = ((y * f + j) * img.w + x * f) * 4
                        for _ in 0..<f { r += Int(p[k]); g += Int(p[k + 1]); b += Int(p[k + 2]); k += 4 }
                    }
                    let n = Float(f * f * 255)
                    let fr = Float(r) / n, fg = Float(g) / n, fb = Float(b) / n
                    let hi = max(fr, max(fg, fb)), lo = min(fr, min(fg, fb))
                    L[y * w + x] = 0.299 * fr + 0.587 * fg + 0.114 * fb
                    S[y * w + x] = hi > 0.02 ? (hi - lo) / hi : 0
                }
            }
        }
        return Small(w: w, h: h, scale: Double(f), L: L, S: S)
    }

    /// Kort-firkanter i fotoets pixels (kortets rækkefølge, på højkant), bedste først
    static func find(_ img: RGBA8) -> [(quad: [P2], score: Double)] {
        let s = small(img)
        let n = s.w * s.h
        var found: [(quad: [P2], score: Double)] = []
        let sortedL = s.L.sorted()
        // prøv flere tærskler: kortet er det lyseste store område, men baggrunden kan være næsten lige så lys
        // (andele af billedets lyseste og faste fraktiler; et kort med skævt lys skal med hele vejen)
        let top = sortedL[Int(Double(n - 1) * 0.995)]
        var levels = [0.99, 0.97, 0.94, 0.9, 0.85, 0.78, 0.7, 0.6].map { sortedL[Int(Double(n - 1) * $0)] * 0.97 }
        levels += [0.85, 0.75, 0.65, 0.55].map { top * $0 }
        // kanter (stejl lysforskel) skiller kortet fra en lys baggrund (hvid reol, væg), også når den er lige så lys
        var edge = [Bool](repeating: false, count: n)
        for y in 1..<(s.h - 1) {
            for x in 1..<(s.w - 1) {
                let i = y * s.w + x
                let gx = s.L[i + 1] - s.L[i - 1], gy = s.L[i + s.w] - s.L[i - s.w]
                if gx * gx + gy * gy > 0.05 * 0.05 { edge[i] = true }
            }
        }
        // begge dele prøves: med kant-skel (kort mod lys baggrund) og uden (billedkort, hvis tynde hvide kant
        // ellers brydes)
        for (t, cut) in levels.flatMap({ t in [(t, true), (t, false)] }) {
            guard t > 0.2 else { continue }
            var mask = [Bool](repeating: false, count: n)
            for i in 0..<n where s.L[i] > t && s.S[i] < 0.3 && !(cut && edge[i]) { mask[i] = true }
            var label = [Int32](repeating: -1, count: n)
            var next: Int32 = 0
            for s0 in 0..<n where mask[s0] && label[s0] < 0 {
                var pix = [s0]
                label[s0] = next
                var h = 0, touches = false
                while h < pix.count {
                    let i = pix[h]; h += 1
                    let x = i % s.w, y = i / s.w
                    if x == 0 || y == 0 || x == s.w - 1 || y == s.h - 1 { touches = true }
                    for j in [x > 0 ? i - 1 : -1, x < s.w - 1 ? i + 1 : -1, y > 0 ? i - s.w : -1, y < s.h - 1 ? i + s.w : -1]
                    where j >= 0 && mask[j] && label[j] < 0 {
                        label[j] = next
                        pix.append(j)
                    }
                }
                next += 1
                // for lille (under 0,4 % af billedet) eller rører kanten (væg, loft)
                if debug && pix.count > n / 250 { print("komp", t, cut, pix.count, touches) }
                guard pix.count > n / 250, !touches else { continue }
                let pts = pix.map { P2(Double($0 % s.w) + 0.5, Double($0 / s.w) + 0.5) }
                guard let r = minAreaRect(pts) else { continue }
                let a = (r[1] - r[0]).length, b = (r[3] - r[0]).length
                let rectArea = a * b
                guard rectArea > 0 else { continue }
                let aspect = min(a, b) / max(a, b)
                // fyld: hullerne (pips, billedet) tæller med; et kort med en finger i hjørnet ≈ 0,85–0,95. Et billedkort
                // med en finger over den hvide kant har et åbent hul, men dets omrids (konvekse hylster) er stadig fyldt.
                let fill = Double(filledArea(pix, s.w, s.h)) / rectArea
                let hull = area(convexHull(pts)) / rectArea
                if debug { print("  aspect", aspect, "fill", fill, "hull", hull, r.map { "\(Int($0.x)),\(Int($0.y))" }) }
                guard fill > 0.5 || hull > 0.88 else { continue }
                let f = max(fill, min(0.9, hull * 0.9))
                // kortet kan være smeltet sammen med noget lyst ved siden af (et lyst ansigt over kanten): så prøves
                // også kortets egne mål, fra hver ende af den for lange side
                var rects: [[P2]] = []
                if aspect > 0.55 && aspect < 0.88 { rects.append(r) }
                if aspect < 0.66 || aspect > 0.8 { rects += trimmed(r) }
                for rr in rects {
                    let q = rr.map { P2(($0.x) * s.scale, ($0.y) * s.scale) }
                    guard let card = cardOrder(q) else { continue }
                    let sc = score(s, quad: card) * min(1, 0.4 + f * 0.7)
                    found.append((card, sc))
                }
            }
        }
        return rank(found)
    }

    /// Bedste først. Samme kort to gange: det bedste beholdes. En firkant inde i en anden, der også ligner et kort
    /// (en pip, det halve kort over en finger), taber til den store.
    static func rank(_ c: [(quad: [P2], score: Double)]) -> [(quad: [P2], score: Double)] {
        let all = c.sorted { $0.score > $1.score }
        var out: [(quad: [P2], score: Double)] = []
        for (k, a) in all.enumerated() {
            let ac = center(a.quad)
            if out.contains(where: { (center($0.quad) - ac).length < 0.1 * side($0.quad) && abs(side($0.quad) - side(a.quad)) < 0.15 * side(a.quad) }) { continue }
            let inside = all.enumerated().contains { j, b in
                j != k && b.score > 0.9 * a.score && area(b.quad) > 1.3 * area(a.quad) && contains(b.quad, a.quad, slack: 0.06)
            }
            if !inside { out.append(a) }
        }
        return out
    }

    static func area(_ q: [P2]) -> Double {
        var a = 0.0
        for i in 0..<q.count { let j = (i + 1) % q.count; a += q[i].x * q[j].y - q[j].x * q[i].y }
        return abs(a) / 2
    }

    /// Et rektangel med forkerte mål skåret til kortets (63 × 88): den for lange side afkortes fra hver ende
    static func trimmed(_ r: [P2]) -> [[P2]] {
        let u = r[1] - r[0], v = r[3] - r[0]
        let lu = u.length, lv = v.length
        guard lu > 0, lv > 0 else { return [] }
        // (lang side, kort side) og hvilken der skal afkortes
        let (longIsU, long, short) = lu >= lv ? (true, lu, lv) : (false, lv, lu)
        let aspect = short / long
        var out: [[P2]] = []
        if aspect < 0.66 {
            // for aflang: afkort den lange side til short / 0,7
            let nl = short / 0.7
            let d = (longIsU ? u : v) * (1 / long)
            for off in [0.0, long - nl] {
                let o = r[0] + d * off
                let other = longIsU ? v : u
                out.append([o, o + d * nl, o + d * nl + other, o + other])
            }
        } else if aspect > 0.8 {
            // for bred: afkort den korte side til long × 0,7
            let ns = long * 0.7
            let d = (longIsU ? v : u) * (1 / short)
            let along = longIsU ? u : v
            for off in [0.0, short - ns] {
                let o = r[0] + d * off
                out.append([o, o + along, o + along + d * ns, o + d * ns])
            }
        }
        return out
    }

    /// Ligger alle `inner`s hjørner inden for `outer` (gjort `slack` større)?
    /// Punktet ligger på firkanten (med 15 % margen: trykket kan ramme lige ved kanten)
    static func covers(_ q: [P2], _ p: P2) -> Bool { contains(q, [p], slack: 0.15) }

    static func contains(_ outer: [P2], _ inner: [P2], slack: Double) -> Bool {
        let c = center(outer)
        let o = outer.map { c + ($0 - c) * (1 + slack) }
        return inner.allSatisfy { p in
            var sign = 0.0
            for i in 0..<4 {
                let a = o[i], b = o[(i + 1) % 4]
                let cr = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
                if sign == 0 { sign = cr } else if (cr > 0) != (sign > 0) { return false }
            }
            return true
        }
    }

    /// Hvor meget ligner firkanten (fotoets pixels, kortets rækkefølge) et kort? 0…1
    static func score(_ img: RGBA8, quad: [P2]) -> Double { score(small(img), quad: quad) }

    static func score(_ s: Small, quad q: [P2]) -> Double {
        let sq = q.map { P2($0.x / s.scale, $0.y / s.scale) }
        let gw = 60, gh = 84
        let rc = [P2(0, 0), P2(Double(gw), 0), P2(Double(gw), Double(gh)), P2(0, Double(gh))]
        guard let h = Homography.map(rc, sq) else { return 0 }
        func at(_ u: Double, _ v: Double) -> Int? {
            let p = h.apply(P2(u, v))
            let x = Int(p.x), y = Int(p.y)
            guard x >= 0, y >= 0, x < s.w, y < s.h else { return nil }
            return y * s.w + x
        }
        // indre rand (3–6 % inde) og ydre rand (4–8 % ude), hver kant for sig (lys og farvemætning)
        var inner = [[Float]](repeating: [], count: 4), outer = [[Float]](repeating: [], count: 4)
        var innerS = [[Float]](repeating: [], count: 4), outerS = [[Float]](repeating: [], count: 4)
        for k in 0..<120 {
            let t = (Double(k) + 0.5) / 120
            for (d, isIn) in [(0.035, true), (0.06, true), (-0.04, false), (-0.08, false)] {
                let dx = d * Double(gw), dy = d * Double(gw)
                let pts = [P2(t * Double(gw), dy), P2(t * Double(gw), Double(gh) - dy),
                           P2(dx, t * Double(gh)), P2(Double(gw) - dx, t * Double(gh))]
                for (e, p) in pts.enumerated() {
                    if let i = at(p.x, p.y) {
                        if isIn { inner[e].append(s.L[i]); innerS[e].append(s.S[i]) }
                        else { outer[e].append(s.L[i]); outerS[e].append(s.S[i]) }
                    }
                }
            }
        }
        guard inner.allSatisfy({ $0.count > 60 }) else { return 0 }
        let all = inner.flatMap { $0 }
        let ref = CardSwap.percentile(all, 0.85)
        guard ref > 0.15 else { return 0 }
        // et kort har en lys, ensartet kant hele vejen rundt (en finger dækker kun lidt af den); lyset må gerne
        // falde hen over kortet, så hver kant måles mod sig selv
        var bright = 0.0
        var contrasts: [Double] = []
        for e in 0..<4 {
            let r = CardSwap.percentile(inner[e], 0.85)
            bright += Double(inner[e].filter { $0 > 0.8 * r }.count) / Double(inner[e].count) / 4
            let im = CardSwap.percentile(inner[e], 0.5)
            let om = outer[e].count > 20 ? CardSwap.percentile(outer[e], 0.5) : im
            // hud kan være lige så lys som kortet, men den har farve: mætningen skiller dem
            let isat = CardSwap.percentile(innerS[e], 0.5)
            let osat = outerS[e].count > 20 ? CardSwap.percentile(outerS[e], 0.5) : isat
            contrasts.append(max(Double(abs(im - om) / max(0.05, im)), 1.5 * Double(max(0, osat - isat))))
        }
        // en kant uden kontrast = firkanten ligger inde i noget lyst (det halve kort, en pip-ramme). En finger
        // dækker sjældent over halvdelen af en kant, så medianen ser stadig kortets kant.
        let contrast = contrasts.min()!
        // størrelse: et kort på en selfie fylder typisk 5–25 % af billedet
        var area = 0.0
        for i in 0..<4 { let j = (i + 1) % 4; area += sq[i].x * sq[j].y - sq[j].x * sq[i].y }
        let frac = abs(area) / 2 / Double(s.w * s.h)
        let size = min(1, (frac / 0.03).squareRoot())
        // lyst nok: kortets hvide er blandt det lyseste i billedet
        let lum = Double(min(1, ref / max(0.2, CardSwap.percentile(s.L, 0.95))))
        // kortets mål: 63 × 88 (0,72) eller bridge 57 × 89 (0,64); skævt set lidt mere eller mindre
        let qw = ((sq[1] - sq[0]).length + (sq[2] - sq[3]).length) / 2
        let qh = ((sq[3] - sq[0]).length + (sq[2] - sq[1]).length) / 2
        let asp = min(qw, qh) / max(1e-6, max(qw, qh))
        let shape = max(0, 1 - max(0, 0.58 - asp, asp - 0.84) / 0.05)
        if debug { print("    score", q.map { "\(Int($0.x)),\(Int($0.y))" }, "bright", bright, "kontrast", contrasts, "size", size, "lum", lum, "shape", shape) }
        return pow(bright, 2) * (0.25 + min(1, contrast * 4)) / 1.25 * size * lum * shape
    }

    // MARK: Hjælpere

    static func center(_ q: [P2]) -> P2 { (q[0] + q[1] + q[2] + q[3]) * 0.25 }
    static func side(_ q: [P2]) -> Double { ((q[3] - q[0]).length + (q[2] - q[1]).length) / 2 }

    /// Fire hjørner → kortets rækkefølge (øverst v, øverst h, nederst h, nederst v) på højkant
    static func cardOrder(_ p: [P2]) -> [P2]? {
        guard p.count == 4 else { return nil }
        let c = center(p)
        let byAngle = p.sorted { atan2($0.y - c.y, $0.x - c.x) < atan2($1.y - c.y, $1.x - c.x) }
        let start = byAngle.indices.min { byAngle[$0].x + byAngle[$0].y < byAngle[$1].x + byAngle[$1].y } ?? 0
        var r = (0..<4).map { byAngle[(start + $0) % 4] }
        let top = (r[1] - r[0]).length + (r[2] - r[3]).length, left = (r[3] - r[0]).length + (r[2] - r[1]).length
        if top > left { r = [r[3], r[0], r[1], r[2]] }
        return r
    }

    /// Antal pixels i området, når dets huller er fyldt (alt der ikke kan nås udefra)
    static func filledArea(_ pix: [Int], _ w: Int, _ h: Int) -> Int {
        var x0 = w, y0 = h, x1 = 0, y1 = 0
        for i in pix { x0 = min(x0, i % w); x1 = max(x1, i % w); y0 = min(y0, i / w); y1 = max(y1, i / w) }
        let bw = x1 - x0 + 3, bh = y1 - y0 + 3
        var inside = [Bool](repeating: false, count: bw * bh)
        for i in pix { inside[(i / w - y0 + 1) * bw + i % w - x0 + 1] = true }
        var outside = [Bool](repeating: false, count: bw * bh)
        var q = [0]
        outside[0] = true
        var head = 0
        while head < q.count {
            let i = q[head]; head += 1
            let x = i % bw, y = i / bw
            for j in [x > 0 ? i - 1 : -1, x < bw - 1 ? i + 1 : -1, y > 0 ? i - bw : -1, y < bh - 1 ? i + bw : -1]
            where j >= 0 && !outside[j] && !inside[j] {
                outside[j] = true
                q.append(j)
            }
        }
        return outside.filter { !$0 }.count
    }

    /// Mindste omsluttende rektangel (drejet) om punkterne
    static func minAreaRect(_ pts: [P2]) -> [P2]? {
        let hull = convexHull(pts)
        guard hull.count >= 3 else { return nil }
        var best: (area: Double, r: [P2])?
        for i in 0..<hull.count {
            let a = hull[i], b = hull[(i + 1) % hull.count]
            let e = b - a
            let len = e.length
            guard len > 1e-9 else { continue }
            let ux = P2(e.x / len, e.y / len), uy = P2(-ux.y, ux.x)
            var minU = Double.infinity, maxU = -Double.infinity, minV = Double.infinity, maxV = -Double.infinity
            for p in hull {
                let u = p.x * ux.x + p.y * ux.y, v = p.x * uy.x + p.y * uy.y
                minU = min(minU, u); maxU = max(maxU, u); minV = min(minV, v); maxV = max(maxV, v)
            }
            let area = (maxU - minU) * (maxV - minV)
            if best == nil || area < best!.area {
                func pt(_ u: Double, _ v: Double) -> P2 { P2(ux.x * u + uy.x * v, ux.y * u + uy.y * v) }
                best = (area, [pt(minU, minV), pt(maxU, minV), pt(maxU, maxV), pt(minU, maxV)])
            }
        }
        return best?.r
    }

    static func convexHull(_ p: [P2]) -> [P2] {
        let s = p.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        guard s.count > 2 else { return s }
        func cross(_ o: P2, _ a: P2, _ b: P2) -> Double { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [P2] = [], upper: [P2] = []
        for q in s {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], q) <= 0 { lower.removeLast() }
            lower.append(q)
        }
        for q in s.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], q) <= 0 { upper.removeLast() }
            upper.append(q)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }
}
