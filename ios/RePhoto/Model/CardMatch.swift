// Ny metode (beta): find kortet på dets fire lige kanter, og genkend det gamle kort blandt de 52 Bicycle-kort.
// Skabelonen (det rigtige kort) lægges ned over fotoet, og hjørnerne justeres, til tryk og kanter passer. Så er
// kortets placering nøjagtig, alt der ikke er et kort (loft-plader, en lampe, en hånd) falder fra, og det vides
// præcis, hvor det gamle tryk er (`CardSwap` bruger det til at skille tryk fra fingre og skygger).
// Virker også når kortet er mørkere end baggrunden (modlys), hvor den lyse-område-søgning (`CardFinder`) fejler.
// Ren Swift, så det kan testes på Linux med rigtige fotos.
import Foundation

enum CardMatch {
    nonisolated(unsafe) static var debug = false

    /// Lysstyrke og rødt i en nedskaleret udgave af fotoet
    struct Plane {
        let w: Int, h: Int
        let scale: Double      // foto-pixels pr. plan-pixel
        let L: [Float]         // lysstyrke 0…1 (sRGB-værdier)
        let R: [Float]         // rødt: r − max(g, b), 0…1
    }

    static func plane(_ img: RGBA8, maxSide: Int) -> Plane {
        let f = max(1, Int((Double(max(img.w, img.h)) / Double(maxSide)).rounded(.up)))
        let w = img.w / f, h = img.h / f
        var L = [Float](repeating: 0, count: w * h), R = L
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
                    L[y * w + x] = 0.299 * fr + 0.587 * fg + 0.114 * fb
                    R[y * w + x] = max(0, fr - max(fg, fb))
                }
            }
        }
        return Plane(w: w, h: h, scale: Double(f), L: L, R: R)
    }

    // MARK: Skabeloner

    /// Et kort i gitteret gw × gh (kortets mål 63 × 88)
    struct Template {
        let name: String
        let gw: Int, gh: Int
        let L: [Float], R: [Float]
        let valid: [Bool]
    }

    static func template(_ name: String, _ art: RGBA8, gw: Int, gh: Int) -> Template {
        var L = [Float](repeating: 1, count: gw * gh), R = [Float](repeating: 0, count: gw * gh)
        var valid = [Bool](repeating: true, count: gw * gh)
        let sx = Double(art.w) / Double(gw), sy = Double(art.h) / Double(gh)
        let sub = 4
        for j in 0..<gh {
            for i in 0..<gw {
                // kanten og de runde hjørner er ikke med (dér ses baggrund, hvis hjørnet er en anelse forkert)
                let u = (Double(i) + 0.5) / Double(gw), v = (Double(j) + 0.5) / Double(gh)
                let du = min(u, 1 - u), dv = min(v, 1 - v)
                if du < 0.025 || dv < 0.018 || (du < 0.07 && dv < 0.05) { valid[j * gw + i] = false }
                var r: Float = 0, g: Float = 0, b: Float = 0
                for a in 0..<sub {
                    for c in 0..<sub {
                        let x = min(art.w - 1, Int((Double(i) + (Double(c) + 0.5) / Double(sub)) * sx))
                        let y = min(art.h - 1, Int((Double(j) + (Double(a) + 0.5) / Double(sub)) * sy))
                        let k = (y * art.w + x) * 4
                        let al = Float(art.px[k + 3]) / 255
                        r += (Float(art.px[k]) / 255) * al + (1 - al)
                        g += (Float(art.px[k + 1]) / 255) * al + (1 - al)
                        b += (Float(art.px[k + 2]) / 255) * al + (1 - al)
                    }
                }
                let n = Float(sub * sub)
                r /= n; g /= n; b /= n
                L[j * gw + i] = 0.299 * r + 0.587 * g + 0.114 * b
                R[j * gw + i] = max(0, r - max(g, b))
            }
        }
        return Template(name: name, gw: gw, gh: gh, L: L, R: R, valid: valid)
    }

    /// Alle kortene (navn → billede) med skabeloner i de gitre, der bruges
    final class Library: @unchecked Sendable {
        let arts: [(name: String, art: RGBA8)]
        private var cache: [Int: [Template]] = [:]
        private let lock = NSLock()

        init(arts: [(name: String, art: RGBA8)]) { self.arts = arts }

        func templates(gw: Int, gh: Int) -> [Template] {
            lock.lock(); defer { lock.unlock() }
            let key = gw * 10_000 + gh
            if let t = cache[key] { return t }
            let t = arts.map { CardMatch.template($0.name, $0.art, gw: gw, gh: gh) }
            cache[key] = t
            return t
        }

        func template(_ index: Int, gw: Int, gh: Int) -> Template {
            CardMatch.template(arts[index].name, arts[index].art, gw: gw, gh: gh)
        }
    }

    // MARK: Prøv en firkant

    /// Fotoet hentet gennem firkanten (fotoets pixels, kortets rækkefølge) i gitteret gw × gh
    static func sample(_ p: Plane, quad q: [P2], gw: Int, gh: Int) -> (L: [Float], R: [Float], ok: [Bool])? {
        let rc = [P2(0, 0), P2(Double(gw), 0), P2(Double(gw), Double(gh)), P2(0, Double(gh))]
        let pq = q.map { P2($0.x / p.scale, $0.y / p.scale) }
        guard let h = Homography.map(rc, pq) else { return nil }
        // celle-størrelse i planet: flere prøver pr. celle, når cellen er stor (ellers flimrer resultatet)
        let cell = max((pq[1] - pq[0]).length / Double(gw), (pq[3] - pq[0]).length / Double(gh))
        let ss = max(1, min(4, Int((cell / 1.5).rounded(.up))))
        var L = [Float](repeating: 0, count: gw * gh), R = L
        var ok = [Bool](repeating: true, count: gw * gh)
        let W = p.w, H = p.h
        p.L.withUnsafeBufferPointer { pl in
            p.R.withUnsafeBufferPointer { pr in
                for j in 0..<gh {
                    for i in 0..<gw {
                        var l: Float = 0, r: Float = 0
                        var good = true
                        for a in 0..<ss {
                            for c in 0..<ss {
                                let pt = h.apply(P2(Double(i) + (Double(c) + 0.5) / Double(ss), Double(j) + (Double(a) + 0.5) / Double(ss)))
                                let fx = Float(pt.x) - 0.5, fy = Float(pt.y) - 0.5
                                let ix = Int(fx.rounded(.down)), iy = Int(fy.rounded(.down))
                                guard ix >= 0, iy >= 0, ix < W - 1, iy < H - 1 else { good = false; continue }
                                let ax = fx - Float(ix), ay = fy - Float(iy)
                                let k = iy * W + ix
                                l += (pl[k] * (1 - ax) + pl[k + 1] * ax) * (1 - ay) + (pl[k + W] * (1 - ax) + pl[k + W + 1] * ax) * ay
                                r += (pr[k] * (1 - ax) + pr[k + 1] * ax) * (1 - ay) + (pr[k + W] * (1 - ax) + pr[k + W + 1] * ax) * ay
                            }
                        }
                        let n = Float(ss * ss)
                        L[j * gw + i] = l / n
                        R[j * gw + i] = r / n
                        ok[j * gw + i] = good
                    }
                }
            }
        }
        return (L, R, ok)
    }

    /// Hvor godt passer fotoet til skabelonen? Korrelation (−1…1) af lys og rødt (hver for sig centreret,
    /// rødt vægtet ×2), evt. med vægte (0 = fingre)
    static func ncc(_ t: Template, _ s: (L: [Float], R: [Float], ok: [Bool]), weights: [Float]? = nil) -> Double {
        var n = 0.0
        var la = 0.0, lb = 0.0, laa = 0.0, lbb = 0.0, lab = 0.0
        var ra = 0.0, rb = 0.0, raa = 0.0, rbb = 0.0, rab = 0.0
        for i in 0..<(t.gw * t.gh) where t.valid[i] && s.ok[i] {
            let w = Double(weights?[i] ?? 1)
            guard w > 0 else { continue }
            let a = Double(t.L[i]), b = Double(s.L[i]), c = Double(t.R[i]), d = Double(s.R[i])
            n += w
            la += w * a; lb += w * b; laa += w * a * a; lbb += w * b * b; lab += w * a * b
            ra += w * c; rb += w * d; raa += w * c * c; rbb += w * d * d; rab += w * c * d
        }
        guard n > 50 else { return -1 }
        let k = 4.0  // rødt ×2 (kvadreret)
        let va = (laa / n - la * la / (n * n)) + k * (raa / n - ra * ra / (n * n))
        let vb = (lbb / n - lb * lb / (n * n)) + k * (rbb / n - rb * rb / (n * n))
        let cv = (lab / n - la * lb / (n * n)) + k * (rab / n - ra * rb / (n * n))
        guard va > 1e-6, vb > 1e-6 else { return -1 }
        return cv / (va * vb).squareRoot()
    }

    /// Vægte: celler hvor fotoet afviger meget fra skabelonen (fingre, genskin) tæller ikke
    static func robustWeights(_ t: Template, _ s: (L: [Float], R: [Float], ok: [Bool])) -> [Float] {
        // lineær tilpasning foto ≈ a·skabelon + b på lyset
        var n = 0.0, sa = 0.0, sb = 0.0, saa = 0.0, sab = 0.0
        for i in 0..<(t.gw * t.gh) where t.valid[i] && s.ok[i] {
            let a = Double(t.L[i]), b = Double(s.L[i])
            n += 1; sa += a; sb += b; saa += a * a; sab += a * b
        }
        guard n > 10 else { return [Float](repeating: 1, count: t.gw * t.gh) }
        let den = n * saa - sa * sa
        let ga = den > 1e-9 ? (n * sab - sa * sb) / den : 1
        let gb = (sb - ga * sa) / n
        var res = [Float](repeating: 0, count: t.gw * t.gh)
        var all: [Float] = []
        for i in 0..<(t.gw * t.gh) where t.valid[i] && s.ok[i] {
            res[i] = abs(s.L[i] - Float(ga * Double(t.L[i]) + gb))
            all.append(res[i])
        }
        all.sort()
        let med = all.isEmpty ? 0 : all[all.count / 2]
        let cut = max(0.02, med * 3)
        return res.map { $0 > cut ? 0 : 1 }
    }

    static func rotated(_ q: [P2]) -> [P2] { [q[2], q[3], q[0], q[1]] }

    /// Hvilket kort er det (og vender det på hovedet)? Bedste skabelon og korrelation
    static func identify(_ p: Plane, quad q: [P2], templates: [Template]) -> (index: Int, rot: Bool, score: Double) {
        var best = (index: 0, rot: false, score: -1.0)
        guard let t0 = templates.first else { return best }
        for rot in [false, true] {
            guard let s = sample(p, quad: rot ? rotated(q) : q, gw: t0.gw, gh: t0.gh) else { continue }
            for (k, t) in templates.enumerated() {
                let c = ncc(t, s)
                if c > best.score { best = (k, rot, c) }
            }
        }
        return best
    }

    /// Lysstyrke i planet (bilineært), punkt i plan-pixels
    static func lum(_ p: Plane, _ x: Double, _ y: Double) -> Float? {
        let fx = x - 0.5, fy = y - 0.5
        let ix = Int(fx.rounded(.down)), iy = Int(fy.rounded(.down))
        guard ix >= 0, iy >= 0, ix < p.w - 1, iy < p.h - 1 else { return nil }
        let ax = Float(fx - Double(ix)), ay = Float(fy - Double(iy))
        let k = iy * p.w + ix
        return (p.L[k] * (1 - ax) + p.L[k + 1] * ax) * (1 - ay) + (p.L[k + p.w] * (1 - ax) + p.L[k + p.w + 1] * ax) * ay
    }

    /// Hvor tydeligt ligger firkantens sider på en kant? 0…1 pr. side (median af lysforskellen ud/ind langs siden,
    /// så en finger over en del af siden ikke tæller), gennemsnit af de fire
    static func edgeFit(_ p: Plane, quad q: [P2]) -> Double {
        let pq = q.map { P2($0.x / p.scale, $0.y / p.scale) }
        var total = 0.0
        for k in 0..<4 {
            let a = pq[k], b = pq[(k + 1) % 4]
            let d = b - a
            let len = d.length
            guard len > 4 else { return 0 }
            let nx = d.y / len, ny = -d.x / len   // udad (kortets rækkefølge går med uret)
            var diffs: [Float] = []
            for s in 0..<30 {
                let t = 0.1 + 0.8 * (Double(s) + 0.5) / 30
                let c = a + d * t
                guard let o = lum(p, c.x + nx * 1.2, c.y + ny * 1.2), let i = lum(p, c.x - nx * 1.2, c.y - ny * 1.2) else { continue }
                diffs.append(o - i)
            }
            guard diffs.count > 10 else { continue }
            diffs.sort()
            let e = Double(abs(diffs[diffs.count / 2]))
            total += e / (e + 0.04)
        }
        return total / 4
    }

    /// Flyt hjørnerne, til skabelonen og kortets kanter passer bedst (fingre tæller ikke med). Firkanten i
    /// kortets rækkefølge. Giver skabelonens korrelation (uden kanterne).
    static func refine(_ p: Plane, quad q0: [P2], template t: Template) -> (quad: [P2], score: Double) {
        var q = q0
        guard let s0 = sample(p, quad: q, gw: t.gw, gh: t.gh) else { return (q0, -1) }
        var w = robustWeights(t, s0)
        func score(_ qq: [P2]) -> Double {
            guard let s = sample(p, quad: qq, gw: t.gw, gh: t.gh) else { return -1 }
            // kanterne holder firkanten på kortet, hvor kortet har lidt tryk (et es)
            return ncc(t, s, weights: w) + 0.5 * edgeFit(p, quad: qq)
        }
        var best = score(q)
        let side = ((q[1] - q[0]).length + (q[3] - q[0]).length) / 2
        var step = side * 0.03
        let minStep = p.scale * 0.2
        var rounds = 0
        while step >= minStep && rounds < 60 {
            rounds += 1
            var improved = false
            for k in 0..<8 {
                for d in [step, -step] {
                    var qq = q
                    if k % 2 == 0 { qq[k / 2].x += d } else { qq[k / 2].y += d }
                    let sc = score(qq)
                    if sc > best + 1e-5 { best = sc; q = qq; improved = true }
                }
            }
            // også hele firkanten flyttet og skaleret (hurtigere når den er langt fra)
            let c = (q[0] + q[1] + q[2] + q[3]) * 0.25
            for (dx, dy, f) in [(step, 0.0, 1.0), (-step, 0.0, 1.0), (0.0, step, 1.0), (0.0, -step, 1.0),
                                (0.0, 0.0, 1 + step / side), (0.0, 0.0, 1 - step / side)] {
                let qq = q.map { c + ($0 - c) * f + P2(dx, dy) }
                let sc = score(qq)
                if sc > best + 1e-5 { best = sc; q = qq; improved = true }
            }
            if !improved {
                step *= 0.5
                // fingrene findes igen med den bedre placering
                if let s = sample(p, quad: q, gw: t.gw, gh: t.gh) { w = robustWeights(t, s); best = score(q) }
            }
        }
        guard let s = sample(p, quad: q, gw: t.gw, gh: t.gh) else { return (q, -1) }
        return (q, ncc(t, s, weights: w))
    }

    // MARK: Kortets kanter (lige linjer)

    /// Firkanter dannet af fire lige kanter med et korts mål (fotoets pixels, kortets rækkefølge), bedste først
    static func lineQuads(_ p: Plane, limit: Int = 30) -> [(quad: [P2], score: Double)] {
        let w = p.w, h = p.h
        var gx = [Float](repeating: 0, count: w * h), gy = gx, mag = gx
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = y * w + x
                let L = p.L
                let a = L[i - w - 1], b = L[i - w], c = L[i - w + 1], d = L[i - 1], f = L[i + 1], g = L[i + w - 1], hh = L[i + w], k = L[i + w + 1]
                let sx = (c + 2 * f + k) - (a + 2 * d + g)
                let sy = (g + 2 * hh + k) - (a + 2 * b + c)
                gx[i] = sx; gy[i] = sy
                mag[i] = (sx * sx + sy * sy).squareRoot()
            }
        }
        let sortedMag = mag.sorted()
        let thr = max(0.08, sortedMag[Int(Double(sortedMag.count - 1) * 0.88)])
        // Hough: vinkel (normalens retning, 0…179°) × afstand
        let diag = Int((Double(w * w + h * h)).squareRoot()) + 1
        let nr = 2 * diag + 1
        var acc = [Float](repeating: 0, count: 180 * nr)
        let cosT = (0..<180).map { cos(Double($0) * Double.pi / 180) }, sinT = (0..<180).map { sin(Double($0) * Double.pi / 180) }
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = y * w + x
                guard mag[i] > thr else { continue }
                var th = atan2(Double(gy[i]), Double(gx[i])) * 180 / Double.pi
                if th < 0 { th += 180 }
                if th >= 180 { th -= 180 }
                let t0 = Int(th.rounded())
                for dt in -2...2 {
                    let t = ((t0 + dt) % 180 + 180) % 180
                    let r = Int((Double(x) * cosT[t] + Double(y) * sinT[t]).rounded()) + diag
                    acc[t * nr + r] += mag[i]
                }
            }
        }
        // toppe
        var peaks: [(t: Int, r: Int, v: Float)] = []
        let minV = Float(min(w, h)) * 0.05 * thr
        for t in 0..<180 {
            for r in 0..<nr {
                let v = acc[t * nr + r]
                guard v > minV else { continue }
                var isMax = true
                outer: for dt in -3...3 {
                    for dr in -4...4 where !(dt == 0 && dr == 0) {
                        var tt = t + dt, rr = r + dr
                        if tt < 0 { tt += 180; rr = 2 * diag - rr } else if tt >= 180 { tt -= 180; rr = 2 * diag - rr }
                        guard rr >= 0, rr < nr else { continue }
                        if acc[tt * nr + rr] > v { isMax = false; break outer }
                    }
                }
                if isMax { peaks.append((t, r, v)) }
            }
        }
        peaks.sort { $0.v > $1.v }
        let lines = peaks.prefix(70).map { (theta: Double($0.t) * Double.pi / 180, rho: Double($0.r - diag)) }
        // par af næsten parallelle linjer
        struct Pair { let a: Int, b: Int, theta: Double, dist: Double }
        var pairs: [Pair] = []
        let minD = Double(min(w, h)) * 0.06, maxD = Double(max(w, h)) * 0.85
        for i in 0..<lines.count {
            for j in (i + 1)..<lines.count {
                var dth = abs(lines[i].theta - lines[j].theta)
                var rj = lines[j].rho
                if dth > Double.pi / 2 { dth = Double.pi - dth; rj = -rj }
                guard dth < 8 * Double.pi / 180 else { continue }
                let d = abs(lines[i].rho - rj)
                guard d > minD, d < maxD else { continue }
                pairs.append(Pair(a: i, b: j, theta: lines[i].theta, dist: d))
            }
        }
        func cross(_ a: Int, _ b: Int) -> P2? {
            let (t1, r1) = lines[a], (t2, r2) = lines[b]
            let det = cos(t1) * sin(t2) - sin(t1) * cos(t2)
            guard abs(det) > 1e-6 else { return nil }
            return P2((r1 * sin(t2) - r2 * sin(t1)) / det, (cos(t1) * r2 - cos(t2) * r1) / det)
        }
        // støtte: hvor stor en del af siden har en kant (stejl lysforskel vinkelret på siden)
        func support(_ a: P2, _ b: P2) -> Double {
            let d = b - a
            let len = d.length
            guard len > 2 else { return 0 }
            let nx = -d.y / len, ny = d.x / len
            var hit = 0
            let k = 40
            for s in 0..<k {
                let t = 0.06 + 0.88 * (Double(s) + 0.5) / Double(k)
                let c = a + d * t
                var found = false
                for o in [-1.5, -0.5, 0.5, 1.5] {
                    let x = Int((c.x + nx * o).rounded()), y = Int((c.y + ny * o).rounded())
                    guard x > 0, y > 0, x < w - 1, y < h - 1 else { continue }
                    let i = y * w + x
                    guard mag[i] > thr * 0.6 else { continue }
                    let cosA = abs(Double(gx[i]) * nx + Double(gy[i]) * ny) / Double(max(1e-6, mag[i]))
                    if cosA > 0.85 { found = true; break }
                }
                if found { hit += 1 }
            }
            return Double(hit) / Double(k)
        }
        var out: [(quad: [P2], score: Double)] = []
        let area0 = Double(w * h)
        for i in 0..<pairs.count {
            for j in (i + 1)..<pairs.count {
                let A = pairs[i], B = pairs[j]
                var dth = abs(A.theta - B.theta)
                if dth > Double.pi / 2 { dth = Double.pi - dth }
                guard abs(dth - Double.pi / 2) < 25 * Double.pi / 180 else { continue }
                let asp = min(A.dist, B.dist) / max(A.dist, B.dist)
                guard asp > 0.55, asp < 0.9 else { continue }
                guard let p0 = cross(A.a, B.a), let p1 = cross(A.a, B.b), let p2 = cross(A.b, B.b), let p3 = cross(A.b, B.a) else { continue }
                let q = [p0, p1, p2, p3]
                guard q.allSatisfy({ $0.x > -2 && $0.y > -2 && $0.x < Double(w) + 2 && $0.y < Double(h) + 2 }) else { continue }
                let ar = CardFinder.area(q) / area0
                guard ar > 0.008, ar < 0.6 else { continue }
                let sup = [support(p0, p1), support(p1, p2), support(p2, p3), support(p3, p0)]
                let mn = sup.min()!, mean = sup.reduce(0, +) / 4
                guard mn > 0.2 else { continue }
                guard let card = CardFinder.cardOrder(q.map { P2($0.x * p.scale, $0.y * p.scale) }) else { continue }
                out.append((card, mean * mn.squareRoot()))
            }
        }
        out.sort { $0.score > $1.score }
        // samme firkant flere gange: den bedste
        var kept: [(quad: [P2], score: Double)] = []
        for c in out {
            let cc = CardFinder.center(c.quad), cs = CardFinder.side(c.quad)
            if kept.contains(where: { (CardFinder.center($0.quad) - cc).length < 0.06 * cs && abs(CardFinder.side($0.quad) - cs) < 0.08 * cs }) { continue }
            kept.append(c)
            if kept.count >= limit { break }
        }
        return kept
    }

    // MARK: Det hele

    struct Result {
        /// kortets hjørner i fotoets pixels (kortets rækkefølge, som i fotoet: øverst v først)
        let quad: [P2]
        /// det gamle kort (skabelonens navn) og om det vender på hovedet i forhold til `quad`
        let name: String
        let index: Int
        let rot: Bool
        let score: Double
    }

    /// Find kortet: kanter, lyse områder og evt. Visions firkanter (`extra`) prøves alle mod de 52 kort
    /// `near`: et punkt på kortet (i fotoets pixels, fra tryk i kameraet): kun firkanter om punktet prøves
    static func locate(_ img: RGBA8, extra: [[P2]] = [], near: P2? = nil, library: Library) -> Result? {
        let t0 = Date()
        let coarse = plane(img, maxSide: 480)
        var cands: [[P2]] = lineQuads(coarse).map(\.quad)
        cands += CardFinder.find(img).prefix(10).map(\.quad)
        cands += extra
        if let near {
            let around = cands.filter { CardFinder.covers($0, near) }
            if !around.isEmpty { cands = around }
        }
        let small = library.templates(gw: 24, gh: 34)
        var scored: [(q: [P2], index: Int, rot: Bool, score: Double)] = []
        for q in cands {
            let r = identify(coarse, quad: q, templates: small)
            scored.append((q, r.index, r.rot, r.score))
        }
        scored.sort { $0.score > $1.score }
        if debug {
            print(String(format: "match: %d bud, %.0f ms", cands.count, Date().timeIntervalSince(t0) * 1000))
            for s in scored.prefix(6) {
                print(String(format: "  %.3f %@%@", s.score, library.arts[s.index].name, s.rot ? " (vendt)" : ""),
                      s.q.map { String(format: "%.0f,%.0f", $0.x, $0.y) }.joined(separator: " "))
            }
        }
        // de bedste finjusteres (først groft, så fint), og det bedste resultat vælges
        let fine = plane(img, maxSide: 1300)
        var best: Result?
        var seen: [[P2]] = []
        for s in scored.prefix(8) where s.score > 0.25 {
            let c = CardFinder.center(s.q), sd = CardFinder.side(s.q)
            if seen.contains(where: { (CardFinder.center($0) - c).length < 0.1 * sd }) { continue }
            seen.append(s.q)
            if seen.count > 4 { break }
            var q = s.rot ? rotated(s.q) : s.q
            // kortet kan være et andet end først gættet, når firkanten var skæv: genkend igen efter første justering
            var index = s.index
            let t1 = library.template(index, gw: 30, gh: 42)
            q = refine(coarse, quad: q, template: t1).quad
            let again = identify(coarse, quad: q, templates: small)
            if again.index != index && again.score > 0.3 {
                index = again.index
                if again.rot { q = rotated(q) }
            }
            let t2 = library.template(index, gw: 60, gh: 84)
            let r = refine(fine, quad: q, template: t2)
            if debug { print(String(format: "  finjusteret %.3f kant %.2f %@", r.score, edgeFit(fine, quad: r.quad), library.arts[index].name), r.quad.map { String(format: "%.1f,%.1f", $0.x, $0.y) }.joined(separator: " ")) }
            if r.score > (best?.score ?? -1) {
                // tilbage til fotoets egen rækkefølge (det nye kort tegnes med indekset øverst til venstre)
                let rot = s.rot != (index != s.index && again.rot)
                let qq = rot ? rotated(r.quad) : r.quad
                best = Result(quad: qq, name: library.arts[index].name, index: index, rot: rot, score: r.score)
            }
        }
        if debug { print(String(format: "match i alt %.0f ms", Date().timeIntervalSince(t0) * 1000)) }
        guard let b = best, b.score > 0.72 else { return nil }  // ægte kort ≥ 0,84 på testfotos; andet ≤ 0,61
        return b
    }
}
