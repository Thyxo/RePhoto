// Skifter kortet på et foto ud, uden at det ligner et klistermærke.
//
// Idéen: det gamle kort er hvidt med lidt tryk. Hvidt papir viser præcis, hvordan lyset falder på kortet
// (farvestik, skygger, blank flade, støj). Vi måler det hvide ("skygge-kortet" S) og tegner det nye kort som
// S × det nye tryk. Hvor det gamle kort var hvidt, bliver fotoets egen støj liggende; kun trykket skiftes.
// Alt der ikke er hvidt og hænger sammen med kortets kant (fingre, baggrund, skygger) bliver stående fra originalen.
//
// Alt foregår i et opret billede af kortet (rect) med lidt kant omkring, og lægges tilbage med perspektiv.
// Ren Swift (ingen UIKit), så det kan testes på Linux med rigtige fotos.
import Foundation

/// 8-bit RGBA, origo øverst til venstre
struct RGBA8 {
    var w: Int
    var h: Int
    var px: [UInt8]
    init(w: Int, h: Int, px: [UInt8]) { self.w = w; self.h = h; self.px = px }
    init(w: Int, h: Int) { self.w = w; self.h = h; px = [UInt8](repeating: 0, count: w * h * 4) }
}

enum SRGB {
    static let toLinear: [Float] = (0..<256).map { i in
        let v = Float(i) / 255
        return v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
    }
    private static let encLUT: [UInt8] = (0..<4096).map { i in
        let v = Float(i) / 4095
        let s = v <= 0.0031308 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055
        return UInt8(max(0, min(255, (s * 255).rounded())))
    }
    @inline(__always) static func encode(_ v: Float) -> UInt8 {
        let i = Int(max(0, min(1, v)) * 4095 + 0.5)
        return encLUT[i]
    }
}

final class CardSwap: @unchecked Sendable {
    nonisolated(unsafe) static var debug = false
    struct Params: Equatable {
        var brightness: Float = 1     // gange det målte lys
        var black: Float = 1          // gange det målte sort-niveau
        var softness: Float = 1       // gange den målte uskarphed
        var noise: Float = 1          // gange fotoets egen støj
        var fingers = true            // fingre og andet over kortet bliver liggende
        var sharpen: Float = 0.5      // som kameraets skarphedsfilter
    }

    /// Kortets hjørner i fotoets pixels (kortets rækkefølge), efter finjustering
    let quad: [P2]
    let refined: Bool
    let imgW: Int, imgH: Int

    // Det oprettede billede: kortet fylder [m, m+cw] × [m, m+ch]
    let cw: Int, ch: Int, m: Int, rw: Int, rh: Int
    private let toImg: Homography      // rect → foto
    private let toRect: Homography     // foto → rect

    private var orig: [Float]          // lineær RGB
    private var shade: [Float]         // S: det hvide kort (lineær RGB)
    private var white: [Float]         // 1 = her var det gamle kort hvidt (støjen genbruges)
    private var donor: [Int32] = []    // hvor der ikke var hvidt: papir-pixel hvis korn lånes (-1 = ingen)
    private var keep: [Float]          // 1 = behold originalen (finger, baggrund)
    private var ramp: [Float]          // 0 ved kortets kant → 1 lidt inde
    private var inCard: [Bool]
    /// Hvor det gamle kort har tryk (kendt fra `CardMatch`), lidt udvidet. nil = ukendt (kun fotoet bruges)
    private var known: [Bool]?

    /// Målt: sort-niveau (andel af hvid), støj (lineær, pr. kanal), uskarphed (rect-pixels)
    private(set) var blackLevel: Float = 0.05
    private(set) var noiseSigma: SIMD3<Float> = .init(0.004, 0.004, 0.004)
    private(set) var blurSigma: Float = 1
    private(set) var whiteLevel: SIMD3<Float> = .init(0.8, 0.8, 0.8)
    /// Det gamle korts røde tryk (andel af hvid pr. kanal), hvis det havde rødt
    private(set) var redInk: SIMD3<Float>?
    /// Kortenes røde og sorte tryk i tegningerne (lineært): sRGB (221, 5, 43) og (26, 26, 26)
    static let artRed = SIMD3<Float>(0.723, 0.0015, 0.0242)
    static let artBlack: Float = 0.0103
    private(set) var fingerPixels = 0
    /// Andel af det gamle kort der er hvidt (forside ≈ 0,8, billedkort ≈ 0,5, bagside < 0,3)
    private(set) var whiteFraction: Float = 1

    /// Kortets område i fotoet (pixels), som overlayet dækker
    let box: (x: Int, y: Int, w: Int, h: Int)

    // MARK: Opsætning

    /// `quad`: kortets hjørner i fotoets pixels (øverst v, øverst h, nederst h, nederst v)
    /// `oldArt`: det gamle kort, når det er genkendt (`CardMatch`); `oldRot`: det vender på hovedet i forhold til `quad`.
    /// Så tæller kun det som tryk, der ligger hvor kortet har tryk: skygger og hud bliver aldrig til "tryk".
    init?(image: RGBA8, quad q0: [P2], refine: Bool = true, oldArt: RGBA8? = nil, oldRot: Bool = false) {
        guard q0.count == 4, image.w > 8, image.h > 8 else { return nil }
        imgW = image.w
        imgH = image.h
        let sideH = ((q0[3] - q0[0]).length + (q0[2] - q0[1]).length) / 2
        guard sideH > 20 else { return nil }
        let ch = Int(min(1100, max(240, (sideH * 1.25).rounded())))
        let cw = Int((Double(ch) * 0.716).rounded())
        let m = Int((Double(ch) * 0.05).rounded())
        self.ch = ch; self.cw = cw; self.m = m
        rw = cw + 2 * m
        rh = ch + 2 * m

        var q = q0
        var didRefine = false
        if refine, let better = Self.refine(image: image, quad: q0, cw: cw, ch: ch, m: m) {
            q = better
            didRefine = true
        }
        quad = q
        refined = didRefine
        let rc = [P2(Double(m), Double(m)), P2(Double(m + cw), Double(m)),
                  P2(Double(m + cw), Double(m + ch)), P2(Double(m), Double(m + ch))]
        guard let h = Homography.map(rc, q), let hi = h.inverse else { return nil }
        toImg = h
        toRect = hi
        orig = Self.rectify(image, h, rw, rh)

        // overlayets område i fotoet
        let xs = q.map(\.x), ys = q.map(\.y)
        let pad = sideH * 0.02
        let x0 = max(0, Int((xs.min()! - pad).rounded(.down))), y0 = max(0, Int((ys.min()! - pad).rounded(.down)))
        let x1 = min(image.w, Int((xs.max()! + pad).rounded(.up))), y1 = min(image.h, Int((ys.max()! + pad).rounded(.up)))
        box = (x0, y0, max(1, x1 - x0), max(1, y1 - y0))

        shade = []; white = []; keep = []; ramp = []; inCard = []
        if let art = oldArt { known = Self.inkOf(art, rot: oldRot, cw: cw, ch: ch, m: m) }
        analyze()
    }

    /// Det gamle korts tryk i rect-rummet (ikke-hvidt i tegningen), udvidet lidt (hjørnerne kan være en pixel ved siden af)
    static func inkOf(_ art: RGBA8, rot: Bool, cw: Int, ch: Int, m: Int) -> [Bool] {
        let rw = cw + 2 * m, rh = ch + 2 * m
        var ink = [Bool](repeating: false, count: rw * rh)
        for y in 0..<ch {
            for x in 0..<cw {
                var u = (Double(x) + 0.5) / Double(cw), v = (Double(y) + 0.5) / Double(ch)
                if rot { u = 1 - u; v = 1 - v }
                // ikke kortets kant (dér er tegningen gennemsigtig/grå)
                if min(u, 1 - u) < 0.02 || min(v, 1 - v) < 0.015 { continue }
                let ax = min(art.w - 1, Int(u * Double(art.w))), ay = min(art.h - 1, Int(v * Double(art.h)))
                let k = (ay * art.w + ax) * 4
                let al = Int(art.px[k + 3])
                let lo = min(art.px[k], art.px[k + 1], art.px[k + 2])
                let onWhite = (Int(lo) * al + 255 * (255 - al)) / 255
                if onWhite < 200 { ink[(y + m) * rw + x + m] = true }
            }
        }
        return dilate(ink, rw, rh, 2 + cw / 200)
    }

    // MARK: Ret op

    /// Lineært RGB-billede (rw × rh) hentet fra fotoet gennem `h` (rect → foto), bilineært
    static func rectify(_ img: RGBA8, _ h: Homography, _ rw: Int, _ rh: Int) -> [Float] {
        var out = [Float](repeating: 0, count: rw * rh * 3)
        let lut = SRGB.toLinear
        let W = img.w, H = img.h
        img.px.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                for y in 0..<rh {
                    for x in 0..<rw {
                        let p = h.apply(P2(Double(x) + 0.5, Double(y) + 0.5))
                        let fx = Float(p.x) - 0.5, fy = Float(p.y) - 0.5
                        var ix = Int(fx.rounded(.down)), iy = Int(fy.rounded(.down))
                        var ax = fx - Float(ix), ay = fy - Float(iy)
                        if ix < 0 { ix = 0; ax = 0 } else if ix >= W - 1 { ix = W - 2; ax = 1 }
                        if iy < 0 { iy = 0; ay = 0 } else if iy >= H - 1 { iy = H - 2; ay = 1 }
                        let i00 = (iy * W + ix) * 4, i10 = i00 + 4, i01 = i00 + W * 4, i11 = i01 + 4
                        let o = (y * rw + x) * 3
                        for c in 0..<3 {
                            let a = lut[Int(src[i00 + c])] * (1 - ax) + lut[Int(src[i10 + c])] * ax
                            let b = lut[Int(src[i01 + c])] * (1 - ax) + lut[Int(src[i11 + c])] * ax
                            dst[o + c] = a * (1 - ay) + b * ay
                        }
                    }
                }
            }
        }
        return out
    }

    // MARK: Finjustér kanterne

    /// Find kortets fire kanter præcist (den skarpeste overgang nær hver kant) og skær dem.
    static func refine(image: RGBA8, quad q: [P2], cw: Int, ch: Int, m: Int) -> [P2]? {
        // lav opløsning er nok til at finde kanterne; samme mål som den endelige rect
        let rc = [P2(Double(m), Double(m)), P2(Double(m + cw), Double(m)),
                  P2(Double(m + cw), Double(m + ch)), P2(Double(m), Double(m + ch))]
        guard let h = Homography.map(rc, q) else { return nil }
        let rw = cw + 2 * m, rh = ch + 2 * m
        let rgb = rectify(image, h, rw, rh)
        var L = [Float](repeating: 0, count: rw * rh)
        for i in 0..<(rw * rh) { L[i] = 0.2126 * rgb[i * 3] + 0.7152 * rgb[i * 3 + 1] + 0.0722 * rgb[i * 3 + 2] }
        let reach = max(3, Int(Double(cw) * 0.045))
        let white = percentile(L, 0.9)

        // Én kant: punkter langs kanten (t) og den bedste forskydning (o) vinkelret på den
        func side(vertical: Bool, at base: Int) -> (a: Double, b: Double)? {
            var pts: [(t: Double, o: Double)] = []
            let len = vertical ? ch : cw
            let t0 = Int(Double(len) * 0.18), t1 = Int(Double(len) * 0.82)
            var t = t0
            while t <= t1 {
                let tt = m + t
                var best = -1, bestG: Float = 0
                var g = [Float](repeating: 0, count: 2 * reach + 1)
                for k in -reach...reach {
                    let p = base + k
                    func at(_ s: Int, _ u: Int) -> Float {
                        // gennemsnit af 3 linjer langs kanten
                        var v: Float = 0
                        for d in -1...1 {
                            let x = vertical ? s : tt + d, y = vertical ? tt + d : s
                            let cx = min(rw - 1, max(0, x)), cy = min(rh - 1, max(0, y))
                            v += L[cy * rw + cx]
                        }
                        return v / 3
                    }
                    let gv = abs(at(p + 1, tt) - at(p - 1, tt))
                    g[k + reach] = gv
                    if gv > bestG { bestG = gv; best = k }
                }
                if best > -reach && best < reach && bestG > 0.06 * white {
                    // parabel gennem toppen
                    let a = g[best + reach - 1], b = g[best + reach], c = g[best + reach + 1]
                    let d = a - 2 * b + c
                    let off = d != 0 ? Double(0.5 * (a - c) / d) : 0
                    pts.append((Double(tt), Double(base + best) + max(-0.5, min(0.5, off))))
                }
                t += 2
            }
            guard pts.count >= 10 else { return nil }
            // robust linje: median af hver halvdel
            let half = pts.count / 2
            func med(_ s: ArraySlice<(t: Double, o: Double)>) -> (Double, Double) {
                let ts = s.map(\.t).sorted(), os = s.map(\.o).sorted()
                return (ts[ts.count / 2], os[os.count / 2])
            }
            let (ta, oa) = med(pts[..<half]), (tb, ob) = med(pts[half...])
            guard tb - ta > 1 else { return nil }
            let b = (ob - oa) / (tb - ta)
            // linjen o = a + b·t; for stor hældning = noget andet end kortets kant
            guard abs(b) < 0.06 else { return nil }
            return (oa - b * ta, b)
        }
        let md = Double(m), mcw = Double(m + cw), mch = Double(m + ch)
        let left = side(vertical: true, at: m) ?? (md, 0)
        let right = side(vertical: true, at: m + cw) ?? (mcw, 0)
        let top = side(vertical: false, at: m) ?? (md, 0)
        let bottom = side(vertical: false, at: m + ch) ?? (mch, 0)
        // skæring: lodret x = a + b·y, vandret y = c + d·x
        func cross(_ v: (a: Double, b: Double), _ hz: (a: Double, b: Double)) -> P2 {
            let y = (hz.a + hz.b * v.a) / (1 - hz.b * v.b)
            return P2(v.a + v.b * y, y)
        }
        let r = [cross(left, top), cross(right, top), cross(right, bottom), cross(left, bottom)]
        // for store spring = forkert kant: behold det gamle
        for (i, p) in r.enumerated() where (p - rc[i]).length > Double(ch) * 0.06 { return nil }
        return r.map { h.apply($0) }
    }

    // MARK: Mål det gamle kort

    private func analyze() {
        let n = rw * rh
        // afstand ind fra kortets kant (afrundede hjørner)
        let radius = Float(cw) * 0.055
        var dist = [Float](repeating: -1, count: n)
        inCard = [Bool](repeating: false, count: n)
        for y in 0..<rh {
            for x in 0..<rw {
                let px = Float(x) + 0.5 - Float(m), py = Float(y) + 0.5 - Float(m)
                var d = min(min(px, Float(cw) - px), min(py, Float(ch) - py))
                // hjørnerne
                let cx = px < radius ? radius : (px > Float(cw) - radius ? Float(cw) - radius : px)
                let cy = py < radius ? radius : (py > Float(ch) - radius ? Float(ch) - radius : py)
                if cx != px && cy != py {
                    d = radius - ((px - cx) * (px - cx) + (py - cy) * (py - cy)).squareRoot()
                }
                dist[y * rw + x] = d
                inCard[y * rw + x] = d > 0
            }
        }
        let b0 = Float(cw) * 0.006, b1 = Float(cw) * 0.022
        ramp = dist.map { max(0, min(1, ($0 - b0) / (b1 - b0))) }

        var L = [Float](repeating: 0, count: n)
        for i in 0..<n { L[i] = 0.2126 * orig[i * 3] + 0.7152 * orig[i * 3 + 1] + 0.0722 * orig[i * 3 + 2] }

        // 1) det hvide: kortets hvide rand (findes på forsider og de fleste bagsider), og groft over kortet
        //    (90 %-fraktilen i 4 × 6 felter, holdt tæt på randen)
        var ring: [Int] = []
        for i in 0..<n where inCard[i] && dist[i] > b1 && dist[i] < Float(cw) * 0.05 { ring.append(i) }
        let ringL = max(0.01, Self.percentile(ring.map { L[$0] }, 0.8))
        let bx = 4, by = 6
        var blocks = [Float](repeating: ringL, count: bx * by)
        for j in 0..<by {
            for i in 0..<bx {
                var v: [Float] = []
                let xa = m + cw * i / bx, xb = m + cw * (i + 1) / bx
                let ya = m + ch * j / by, yb = m + ch * (j + 1) / by
                for y in ya..<yb { for x in xa..<xb where inCard[y * rw + x] && dist[y * rw + x] > b1 { v.append(L[y * rw + x]) } }
                if v.count > 20 { blocks[j * bx + i] = min(ringL * 1.25, max(Self.percentile(v, 0.9), ringL * 0.6)) }
            }
        }
        func coarse(_ x: Int, _ y: Int) -> Float {
            let fx = (Float(x - m) / Float(cw)) * Float(bx) - 0.5, fy = (Float(y - m) / Float(ch)) * Float(by) - 0.5
            let ix = max(0, min(bx - 2, Int(fx.rounded(.down)))), iy = max(0, min(by - 2, Int(fy.rounded(.down))))
            let ax = max(0, min(1, fx - Float(ix))), ay = max(0, min(1, fy - Float(iy)))
            let a = blocks[iy * bx + ix] * (1 - ax) + blocks[iy * bx + ix + 1] * ax
            let b = blocks[(iy + 1) * bx + ix] * (1 - ax) + blocks[(iy + 1) * bx + ix + 1] * ax
            return a * (1 - ay) + b * ay
        }

        // 2) det hvides farve (fra randen)
        var sr: Float = 0, sb: Float = 0, sn: Float = 0
        for i in ring where L[i] > 0.85 * ringL {
            sr += orig[i * 3] / L[i]; sb += orig[i * 3 + 2] / L[i]; sn += 1
        }
        let cr = sn > 0 ? sr / sn : 1, cb = sn > 0 ? sb / sn : 1

        // 3) hvide pixels: lyse nok og med det hvides farve. Er under 35 % hvidt (en bagside), tæller kun det
        //    der er næsten lige så lyst som randen.
        var raw = [Bool](repeating: false, count: n)
        func findWhite(strict: Bool) -> Int {
            var count = 0, inside = 0
            for y in 0..<rh {
                for x in 0..<rw {
                    let i = y * rw + x
                    raw[i] = false
                    guard inCard[i], L[i] > 0.005 else { continue }
                    let w0 = strict ? ringL : coarse(x, y)
                    if L[i] > (strict ? 0.82 : 0.74) * w0 && abs(orig[i * 3] / L[i] - cr) < 0.16 * cr
                        && abs(orig[i * 3 + 2] / L[i] - cb) < 0.16 * cb {
                        raw[i] = true
                    }
                    if dist[i] > b1 { inside += 1; if raw[i] { count += 1 } }
                }
            }
            whiteFraction = Float(count) / Float(max(1, inside))
            return count
        }
        _ = findWhite(strict: false)
        let cover = whiteFraction < 0.35
        if cover { _ = findWhite(strict: true) }
        // Papir tæt på trykket regnes ikke med: kameraets skarphedsfilter laver en lys kant (op til ≈ 1,5 % af
        // kortet) rundt om trykket. Bliver den liggende, ses det gamle tryk som lyse "spøgelseslinjer".
        var printMask = [Bool](repeating: false, count: n)
        for i in 0..<n where inCard[i] && dist[i] > b1 && !raw[i] { printMask[i] = true }
        let halo = Self.dilate(printMask, rw, rh, max(4, Int(Float(cw) * 0.015)))
        var wm = raw
        for i in 0..<n where halo[i] { wm[i] = false }
        // skræl 2 pixels af (kortets kant og fingre er halvt hvide)
        for _ in 0..<2 {
            var e = wm
            for y in 1..<(rh - 1) {
                for x in 1..<(rw - 1) {
                    let i = y * rw + x
                    if wm[i] && !(wm[i - 1] && wm[i + 1] && wm[i - rw] && wm[i + rw]) { e[i] = false }
                }
            }
            wm = e
        }
        let wf = wm.map { $0 ? Float(1) : 0 }

        // 4) skygge-kortet S: udglattet hvidt, huller (tryk, fingre) fyldes fra naboerne
        let fine = max(2, Int(Float(ch) * 0.03)), wide = max(4, Int(Float(ch) * 0.12))
        var num = [Float](repeating: 0, count: n * 3)
        for i in 0..<n where wm[i] { num[i * 3] = orig[i * 3]; num[i * 3 + 1] = orig[i * 3 + 1]; num[i * 3 + 2] = orig[i * 3 + 2] }
        let q1 = Self.boxBlur3(wf, rw, rh, 1, fine)
        let s1 = Self.boxBlur3(num, rw, rh, 3, fine)
        let q2 = Self.boxBlur3(wf, rw, rh, 1, wide)
        let s2 = Self.boxBlur3(num, rw, rh, 3, wide)
        // hele kortets hvide (til nødstilfælde)
        var tot = SIMD3<Float>(0, 0, 0), cnt: Float = 0
        for i in 0..<n where wm[i] { tot += SIMD3(orig[i * 3], orig[i * 3 + 1], orig[i * 3 + 2]); cnt += 1 }
        let gw = cnt > 0 ? tot / cnt : SIMD3<Float>(repeating: ringL)
        whiteLevel = gw
        shade = [Float](repeating: 0, count: n * 3)
        for i in 0..<n {
            for c in 0..<3 {
                let a = q1[i] > 1e-4 ? s1[i * 3 + c] / q1[i] : 0
                let b = q2[i] > 1e-4 ? s2[i * 3 + c] / q2[i] : gw[c]
                let t = max(0, min(1, q1[i] / 0.3))
                var v = a * t + b * (1 - t)
                if q2[i] < 0.02 { v = v * (q2[i] / 0.02) + gw[c] * (1 - q2[i] / 0.02) }
                shade[i * 3 + c] = v
            }
        }
        white = wf

        // 4b) Hvor det gamle tryk sad, mangler papirets korn. Det lånes fra hvidt papir et stykke væk (samme
        //     forskydning for naboer, så kornets eget mønster fra kameraet og JPEG følger med). Ny, tilfældig
        //     støj ville være for glat og vise det gamle tryk som et "spøgelse".
        var offs: [(Int, Int)] = []
        for (k, r) in [0.11, 0.17, 0.25, 0.34, 0.46, 0.6].enumerated() {
            for j in 0..<12 {
                let ang = Double(j) * Double.pi / 6 + Double(k) * 0.4
                offs.append((Int((cos(ang) * r * Double(cw)).rounded()), Int((sin(ang) * r * Double(cw)).rounded())))
            }
        }
        donor = [Int32](repeating: -1, count: n)
        for y in 0..<rh {
            for x in 0..<rw {
                let i = y * rw + x
                guard inCard[i], !wm[i] else { continue }
                for (dx, dy) in offs {
                    let xx = x + dx, yy = y + dy
                    guard xx >= 0, yy >= 0, xx < rw, yy < rh else { continue }
                    let j = yy * rw + xx
                    if wm[j] && dist[j] > b1 { donor[i] = Int32(j); break }
                }
            }
        }

        // 5) støj: spredning af (original − S) på det hvide
        var s = SIMD3<Float>(0, 0, 0), ss = SIMD3<Float>(0, 0, 0), k: Float = 0
        for i in 0..<n where wm[i] && dist[i] > b1 {
            let d = SIMD3(orig[i * 3] - shade[i * 3], orig[i * 3 + 1] - shade[i * 3 + 1], orig[i * 3 + 2] - shade[i * 3 + 2])
            s += d; ss += d * d; k += 1
        }
        if k > 100 {
            let mean = s / k
            let v = ss / k - mean * mean
            noiseSigma = SIMD3(v.x.squareRoot(), v.y.squareRoot(), v.z.squareRoot())
        }

        // 6) trykket: sort-niveau og uskarphed
        var mins: [Float] = []
        var ink = [Float](repeating: 0, count: n)   // 0 = hvidt, 1 = sort
        for i in 0..<n where inCard[i] {
            let sl = 0.2126 * shade[i * 3] + 0.7152 * shade[i * 3 + 1] + 0.0722 * shade[i * 3 + 2]
            guard sl > 0.003 else { continue }
            ink[i] = max(0, min(1.2, 1 - L[i] / sl))
            if !raw[i] && dist[i] > b1 && L[i] < 0.6 * sl {
                let r = min(orig[i * 3] / max(1e-4, shade[i * 3]), orig[i * 3 + 1] / max(1e-4, shade[i * 3 + 1]),
                            orig[i * 3 + 2] / max(1e-4, shade[i * 3 + 2]))
                mins.append(r)
            }
        }
        if mins.count > 60 { blackLevel = max(0.015, min(0.3, Self.percentile(mins, 0.05))) }
        blurSigma = Self.edgeSigma(ink, inCard: inCard, dist: dist, b1: b1, rw: rw, rh: rh) ?? max(0.6, Float(ch) / 900)

        // 7) det der ligger over kortet: ikke-hvidt, forbundet med kanten, og ikke tryk
        // tryk: sort (mørkt i alle kanaler) eller rent rødt / blåt i forhold til det hvide. Hud er rødlig, men
        // har langt mere grønt (G/R ≈ 0,4–0,5 mod trykkets ≈ 0,15).
        func inkLike(_ i: Int, _ redG: Float, _ black: Bool) -> Bool {
            let r = orig[i * 3] / max(1e-4, shade[i * 3]), g = orig[i * 3 + 1] / max(1e-4, shade[i * 3 + 1])
            let b = orig[i * 3 + 2] / max(1e-4, shade[i * 3 + 2])
            let hi = max(r, max(g, b))
            // sort (kun hvis kortet har sort tryk: ellers er det fingerens skygge)
            if hi < 0.22 { return black }
            // rødt
            if r > 0.12 && g < redG * r && b < 0.4 * r { return true }
            // blåt (billedkortenes blå, også den lyse, bløde kant af en tynd blå streg)
            if b > 0.15 && r < 0.6 * b && g < 0.8 * b { return true }
            // guld/gult (billedkort); hud har langt mere blåt i forhold til grønt
            if r > 0.3 && g > 0.55 * r && b < 0.45 * g { return true }
            return false
        }
        // En bagside: fingre findes på hudfarven
        func skinLike(_ i: Int) -> Bool {
            let r = Float(SRGB.encode(orig[i * 3])), g = Float(SRGB.encode(orig[i * 3 + 1])), b = Float(SRGB.encode(orig[i * 3 + 2]))
            let y = 0.299 * r + 0.587 * g + 0.114 * b
            let cb = 128 - 0.1687 * r - 0.3313 * g + 0.5 * b, cr = 128 + 0.5 * r - 0.4187 * g - 0.0813 * b
            // hud: R > G > B, og mere rød end gul (guld og messing har stor G − B)
            return y > 35 && cr > 137 && cr < 180 && cb > 86 && cb < 130 && r > g && r - g > 0.6 * (g - b)
        }
        // Fingeren findes to gange: først med en løs grænse for rødt tryk, så med kortets eget røde (målt væk
        // fra fingeren). Rød hud ved neglene ligner ellers rødt tryk, og på et kort uden rødt findes intet rødt tryk.
        func occluder(redG: Float, black: Bool) -> (grown: [Bool], preInk: [Bool]) {
            var occl = [Bool](repeating: false, count: n)
            var queue: [Int] = []
            queue.reserveCapacity(n / 8)
            // tæt på trykket (≈ 1 % af kortet) og lyst = trykkets bløde kant og farvestøj fra JPEG, ikke en finger
            var preInk = [Bool](repeating: false, count: n)
            for i in 0..<n where inCard[i] && !raw[i] && inkLike(i, redG, black) && (known?[i] ?? true) { preInk[i] = true }
            let nearInk = Self.dilate(preInk, rw, rh, max(3, cw / 90))

            func floods(_ j: Int) -> Bool {
                if cover { return skinLike(j) }
                if raw[j] || preInk[j] { return false }
                return !(nearInk[j] && ink[j] < 0.55)
            }
            for i in 0..<n where inCard[i] && !raw[i] && dist[i] < b1 * 0.8 {
                occl[i] = true
                queue.append(i)
            }
            var head = 0
            while head < queue.count {
                let i = queue[head]; head += 1
                let x = i % rw, y = i / rw
                for j in [x > 0 ? i - 1 : -1, x < rw - 1 ? i + 1 : -1, y > 0 ? i - rw : -1, y < rh - 1 ? i + rw : -1] where j >= 0 {
                    if !occl[j] && inCard[j] && floods(j) {
                        occl[j] = true
                        queue.append(j)
                    }
                }
            }
            // Tynde striber ved trykket er ikke en finger: fingeren "løber" ellers ud langs trykkets bløde kant (et
            // hjertes omrids, en tynd ramme-streg) og efterlader en streg af det gamle tryk
            if !cover {
                let r = max(2, cw / 220)
                let opened = Self.dilate(Self.erode(occl, rw, rh, r), rw, rh, r + 1)
                let nearInk2 = Self.dilate(preInk, rw, rh, max(4, cw / 60))
                for i in 0..<n where occl[i] && nearInk2[i] && !opened[i] && dist[i] > b1 { occl[i] = false }
            }
            // huller i fingeren (pixels der ikke kan nås fra kortets hvide uden at krydse fingeren) hører til fingeren
            var reach = [Bool](repeating: false, count: n)
            queue.removeAll(keepingCapacity: true)
            for i in 0..<n where raw[i] && !occl[i] { reach[i] = true; queue.append(i) }
            head = 0
            while head < queue.count {
                let i = queue[head]; head += 1
                let x = i % rw, y = i / rw
                for j in [x > 0 ? i - 1 : -1, x < rw - 1 ? i + 1 : -1, y > 0 ? i - rw : -1, y < rh - 1 ? i + rw : -1] where j >= 0 {
                    if !reach[j] && inCard[j] && !occl[j] { reach[j] = true; queue.append(j) }
                }
            }
            var inkMask = [Bool](repeating: false, count: n)
            for i in 0..<n where inCard[i] && !raw[i] && (cover ? !skinLike(i) : preInk[i]) { inkMask[i] = true }
            for i in 0..<n where inCard[i] && !occl[i] && !reach[i] && !inkMask[i] { occl[i] = true }
            // Små hvide øer omgivet af fingeren (negle, lys på huden) hører til fingeren, ikke kortet
            if !cover {
                var label = [Int32](repeating: -1, count: n)
                var comps: [(size: Int, occ: Int, other: Int, pix: [Int])] = []
                for s0 in 0..<n where inCard[s0] && raw[s0] && !occl[s0] && label[s0] < 0 {
                    let id = Int32(comps.count)
                    var pix = [s0], occ = 0, other = 0, h = 0
                    label[s0] = id
                    while h < pix.count {
                        let i = pix[h]; h += 1
                        let x = i % rw, y = i / rw
                        for j in [x > 0 ? i - 1 : -1, x < rw - 1 ? i + 1 : -1, y > 0 ? i - rw : -1, y < rh - 1 ? i + rw : -1] {
                            guard j >= 0 else { other += 1; continue }
                            if label[j] == id { continue }
                            if inCard[j] && raw[j] && !occl[j] { label[j] = id; pix.append(j) }
                            else if occl[j] { occ += 1 } else { other += 1 }
                        }
                    }
                    comps.append((pix.count, occ, other, pix))
                }
                let biggest = comps.indices.max { comps[$0].size < comps[$1].size }
                let limit = Int(Float(cw * ch) * 0.015)
                for (k, c) in comps.enumerated() where k != biggest && c.size < limit && Float(c.occ) > 0.6 * Float(c.occ + c.other) {
                    for i in c.pix { occl[i] = true }
                }
            }
            // Tæt på gammelt tryk (2 px) og ikke dybt inde i fingeren: det nye kort tegnes. Ellers bliver en tynd
            // kant af det gamle tryk hængende ved fingeren.
            let deep = Self.erode(occl, rw, rh, 3)
            let inkZone = Self.dilate(inkMask, rw, rh, 2)
            for i in 0..<n where occl[i] && inkZone[i] && !deep[i] && dist[i] > b1 { occl[i] = false }
            // en pixel ekstra rundt om (kanten af fingeren), men ikke ind i trykket
            var grown = occl
            for y in 1..<(rh - 1) {
                for x in 1..<(rw - 1) {
                    let i = y * rw + x
                    if !occl[i] && !inkZone[i] && (occl[i - 1] || occl[i + 1] || occl[i - rw] || occl[i + rw]) { grown[i] = true }
                }
            }
            return (grown, preInk)
        }
        var (grown, preInk) = occluder(redG: 0.36, black: true)

        // (ikke tæt på fingeren: hud ligner rødt tryk og ville give sort et grønt skær)
        let nearFinger = Self.dilate(grown, rw, rh, 4)
        // Trykkets farver, som kameraet så dem: rødt og sort midt i trykket (ikke kanterne)
        let core = Self.erode(preInk, rw, rh, 2)
        var reds: [SIMD3<Float>] = [], blacks: [Float] = []
        for i in 0..<n where core[i] && dist[i] > b1 && !nearFinger[i] {
            let c = SIMD3(orig[i * 3] / max(1e-4, shade[i * 3]), orig[i * 3 + 1] / max(1e-4, shade[i * 3 + 1]),
                          orig[i * 3 + 2] / max(1e-4, shade[i * 3 + 2]))
            let hi = max(c.x, max(c.y, c.z))
            if hi < 0.22 { blacks.append((c.x + c.y + c.z) / 3) }
            else if c.x > 0.12 && c.y < 0.25 * c.x && c.z < 0.3 * c.x { reds.append(c) }
        }
        if Self.debug { print("kalibrering rød", reds.count, "sort", blacks.count) }
        if reds.count > 150 {
            let med = SIMD3(Self.percentile(reds.map(\.x), 0.5), Self.percentile(reds.map(\.y), 0.5), Self.percentile(reds.map(\.z), 0.5))
            redInk = med
        }
        // sort tryk findes kun, hvis der er en del af det (få "sorte" pixels på et rødt kort = fingerens skygge)
        let hasBlack = blacks.count > 150 && blacks.count > reds.count / 10
        if hasBlack {
            blackLevel = max(0.015, min(0.3, Self.percentile(blacks, 0.5)))
        } else if let r = redInk {
            // rødt tryk tager grønt og blåt næsten lige så godt som sort
            blackLevel = max(0.015, min(0.3, (r.y + r.z) / 2))
        }
        if !cover {
            let redG = redInk.map { max(0.12, min(0.36, 1.7 * $0.y / max(1e-4, $0.x))) } ?? 0
            (grown, preInk) = occluder(redG: redG, black: hasBlack || redInk == nil)
        }
        // Skygge på papiret (fra fingeren): papir med samme farve, bare mørkere. Den hører ikke til fingeren: det nye
        // kort tegnes med samme skygge (S = det mørkere papir) i stedet for at blive skåret af.
        if !cover {
            var shadowPx = [Bool](repeating: false, count: n)
            for i in 0..<n where grown[i] && dist[i] > b1 && !preInk[i] {
                let r = orig[i * 3] / max(1e-4, shade[i * 3]), g = orig[i * 3 + 1] / max(1e-4, shade[i * 3 + 1])
                let b = orig[i * 3 + 2] / max(1e-4, shade[i * 3 + 2])
                let hi = max(r, max(g, b)), lo = min(r, min(g, b))
                if hi < 0.95 && lo > 0.12 && hi < 1.15 * lo && !skinLike(i) { shadowPx[i] = true }
            }
            // kun sammenhængende skygge (ikke enkelte pixels i fingeren)
            shadowPx = Self.dilate(Self.erode(shadowPx, rw, rh, 2), rw, rh, 2).enumerated().map { $1 && shadowPx[$0] }
            var count = 0
            let rad = 3
            for i in 0..<n where shadowPx[i] {
                count += 1
                let x = i % rw, y = i / rw
                var acc = SIMD3<Float>(0, 0, 0), wsum: Float = 0
                for yy in max(0, y - rad)...min(rh - 1, y + rad) {
                    for xx in max(0, x - rad)...min(rw - 1, x + rad) {
                        let j = yy * rw + xx
                        guard shadowPx[j] else { continue }
                        acc += SIMD3(orig[j * 3], orig[j * 3 + 1], orig[j * 3 + 2])
                        wsum += 1
                    }
                }
                let m = acc / max(1, wsum)
                shade[i * 3] = m.x; shade[i * 3 + 1] = m.y; shade[i * 3 + 2] = m.z
                grown[i] = false
            }
            if Self.debug { print("skygge på papiret", count) }
        }
        // ikke kortets yderkant med (den tæller ikke som finger)
        fingerPixels = 0
        for i in 0..<n where grown[i] && dist[i] > b1 { fingerPixels += 1 }
        keep = Self.boxBlur3(grown.map { $0 ? Float(1) : 0 }, rw, rh, 1, 1)
        for i in 0..<n where grown[i] { keep[i] = max(keep[i], 0.85) }
    }

    /// Uskarphed fra trykkets kanter: kontrast / stejleste hældning ≈ σ·√(2π)
    private static func edgeSigma(_ e: [Float], inCard: [Bool], dist: [Float], b1: Float, rw: Int, rh: Int) -> Float? {
        var sig: [Float] = []
        let r = 5
        func probe(_ at: (Int) -> Float, _ i: Int) {
            let c = at(r) - at(-r)
            guard abs(c) > 0.4 else { return }
            if abs(at(r) - at(r - 2)) > 0.08 || abs(at(-r) - at(-r + 2)) > 0.08 { return }
            let g = abs(at(1) - at(-1)) / 2
            guard g > 0.02, abs(at(1) - at(-1)) >= abs(at(2) - at(0)), abs(at(1) - at(-1)) >= abs(at(0) - at(-2)) else { return }
            sig.append(abs(c) / (g * 2.5066))
        }
        for y in stride(from: r, to: rh - r, by: 1) {
            for x in stride(from: r, to: rw - r, by: 1) {
                let i = y * rw + x
                guard inCard[i], dist[i] > b1 * 1.5 else { continue }
                let dx = abs(e[i + 1] - e[i - 1]), dy = abs(e[i + rw] - e[i - rw])
                if dx > 0.15 && dx > 2 * dy { probe({ e[i + $0] }, i) }
                if dy > 0.15 && dy > 2 * dx { probe({ e[i + $0 * rw] }, i) }
            }
        }
        guard sig.count > 30 else { return nil }
        return max(0.5, min(6, percentile(sig, 0.35)))
    }

    // MARK: Tegn det nye kort

    /// Overlayet: premultipliceret sRGB-RGBA i fotoets pixels, dækker `box`
    func render(art: RGBA8, p: Params = Params()) -> RGBA8 {
        let n = rw * rh
        // 1) kortet i rect-størrelse, på hvidt, lineært
        var a = [Float](repeating: 1, count: n * 3)
        let lut = SRGB.toLinear
        let sx = Float(art.w) / Float(cw), sy = Float(art.h) / Float(ch)
        let rimX = Float(art.w) * 0.014, rimY = Float(art.h) * 0.010
        art.px.withUnsafeBufferPointer { src in
            for y in 0..<ch {
                for x in 0..<cw {
                    // gennemsnit af et lille område (nedskalering) eller bilineært (opskalering)
                    let ax0 = Float(x) * sx, ax1 = Float(x + 1) * sx, ay0 = Float(y) * sy, ay1 = Float(y + 1) * sy
                    let cxp = (ax0 + ax1) / 2, cyp = (ay0 + ay1) / 2
                    let o = ((y + m) * rw + x + m) * 3
                    if cxp < rimX || cxp > Float(art.w) - rimX || cyp < rimY || cyp > Float(art.h) - rimY { continue }
                    var acc = SIMD3<Float>(0, 0, 0), wsum: Float = 0
                    let steps = max(1, Int(sx.rounded(.up)))
                    for j in 0..<steps {
                        for i in 0..<steps {
                            let fx = ax0 + (Float(i) + 0.5) * (ax1 - ax0) / Float(steps) - 0.5
                            let fy = ay0 + (Float(j) + 0.5) * (ay1 - ay0) / Float(steps) - 0.5
                            let ix = max(0, min(art.w - 2, Int(fx.rounded(.down)))), iy = max(0, min(art.h - 2, Int(fy.rounded(.down))))
                            let tx = max(0, min(1, fx - Float(ix))), ty = max(0, min(1, fy - Float(iy)))
                            for (dx, dy, wgt) in [(0, 0, (1 - tx) * (1 - ty)), (1, 0, tx * (1 - ty)), (0, 1, (1 - tx) * ty), (1, 1, tx * ty)] {
                                let k = ((iy + dy) * art.w + ix + dx) * 4
                                let al = Float(src[k + 3]) / 255
                                // på hvidt papir (i sRGB, som tegningen er lavet)
                                let px = SIMD3(Float(src[k]), Float(src[k + 1]), Float(src[k + 2])) / 255
                                acc += (px * al + SIMD3(repeating: 1 - al)) * wgt
                                wsum += wgt
                            }
                        }
                    }
                    let c = acc / max(1e-6, wsum)
                    a[o] = lut[Int(max(0, min(255, c.x * 255 + 0.5)))]
                    a[o + 1] = lut[Int(max(0, min(255, c.y * 255 + 0.5)))]
                    a[o + 2] = lut[Int(max(0, min(255, c.z * 255 + 0.5)))]
                }
            }
        }
        // 2) samme uskarphed som fotoet (tegningen er selv ~0,5 px blød)
        let sigma = max(0, (blurSigma * blurSigma - 0.25)).squareRoot() * p.softness
        if sigma > 0.15 { a = Self.gaussian(a, rw, rh, 3, sigma) }
        // kameraets skarphedsfilter: mørk kant på trykket, lys kant på papiret (uskarp maske)
        if p.sharpen > 0 {
            let wide = Self.gaussian(a, rw, rh, 3, max(1, blurSigma * 1.6))
            for i in 0..<(n * 3) { a[i] = max(0, min(1, a[i] + p.sharpen * (a[i] - wide[i]))) }
        }

        // 3) S × tryk, fotoets egen støj, og hvor meget der skal dækkes
        // Farverne som kameraet ser dem: pr. kanal en kurve gennem tegningens sort → målt sort,
        // tegningens rød → målt rød (hvis det gamle kort havde rødt), og hvid → hvid.
        let k = min(0.5, blackLevel * p.black)
        // rødt tryks grønne og blå (rødt slipper lidt mere igennem end sort); bruges kun hvor tegningen er rød,
        // ellers får sort et grønt skær
        var redLo = SIMD3<Float>(repeating: k)
        var redPoint: Float?
        if let r = redInk {
            redLo.y = min(0.5, max(k, r.y * p.black))
            redLo.z = min(0.5, max(k, r.z * p.black))
            redPoint = max(k + 0.1, min(0.98, r.x))
        }
        let ab = Self.artBlack, ar = Self.artRed.x
        let redSpan = Self.artRed.x - Self.artRed.z
        @inline(__always) func tone(_ a: Float, _ c: Int, _ redT: Float) -> Float {
            let l = c == 0 ? k : k + (redLo[c] - k) * redT
            if a <= ab { return l }
            if c == 0, let rp = redPoint {
                return a < ar ? l + (rp - l) * (a - ab) / (ar - ab) : rp + (1 - rp) * (a - ar) / (1 - ar)
            }
            return l + (1 - l) * (a - ab) / (1 - ab)
        }
        var out = [Float](repeating: 0, count: n * 4)   // lineær RGB + alfa
        var seed: UInt32 = 0x9E37_79B9
        for i in 0..<n {
            let alpha = ramp[i] * (p.fingers ? (1 - keep[i]) : 1)
            guard alpha > 0.001 else { continue }
            let pr = a[i * 3], pg = a[i * 3 + 1], pb = a[i * 3 + 2]
            let al = max(k, 0.2126 * pr + 0.7152 * pg + 0.0722 * pb)
            // kornet følger lyset (fotonstøj): svagt i sort tryk, fuldt på hvidt papir
            let ns = max(0.1, al.squareRoot()) * p.noise
            let d = Int(donor[i])
            // hvor rød tegningen er (0 = sort/hvid/andre farver, 1 = kortets rød)
            let redT = max(0, min(1, (pr - max(pg, pb)) / redSpan))
            for c in 0..<3 {
                let sc = shade[i * 3 + c] * p.brightness
                let v = sc * tone(a[i * 3 + c], c, redT)
                // støj: fotoets egen, hvor det gamle kort var hvidt; ellers ny med samme styrke
                let res = orig[i * 3 + c] - shade[i * 3 + c]
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let u1 = Float(seed >> 8) / 16_777_216
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let u2 = Float(seed >> 8) / 16_777_216
                let w = white[i]
                let lent = d >= 0 ? orig[d * 3 + c] - shade[d * 3 + c] : (u1 + u2 - 1) * 2.449 * noiseSigma[c] * 1.6
                out[i * 4 + c] = v + (res * w + lent * (1 - w)) * ns
            }
            out[i * 4 + 3] = alpha
        }

        // 4) tilbage i fotoet med perspektiv (premultipliceret, bilineært)
        var o = RGBA8(w: box.w, h: box.h)
        out.withUnsafeBufferPointer { src in
            o.px.withUnsafeMutableBufferPointer { dst in
                for y in 0..<box.h {
                    for x in 0..<box.w {
                        let r = toRect.apply(P2(Double(box.x + x) + 0.5, Double(box.y + y) + 0.5))
                        let fx = Float(r.x) - 0.5, fy = Float(r.y) - 0.5
                        let ix = Int(fx.rounded(.down)), iy = Int(fy.rounded(.down))
                        guard ix >= 0, iy >= 0, ix < rw - 1, iy < rh - 1 else { continue }
                        let tx = fx - Float(ix), ty = fy - Float(iy)
                        var acc = SIMD4<Float>(0, 0, 0, 0)
                        for (dx, dy, wgt) in [(0, 0, (1 - tx) * (1 - ty)), (1, 0, tx * (1 - ty)), (0, 1, (1 - tx) * ty), (1, 1, tx * ty)] {
                            let k = ((iy + dy) * rw + ix + dx) * 4
                            let al = src[k + 3]
                            acc += SIMD4(src[k] * al, src[k + 1] * al, src[k + 2] * al, al) * wgt
                        }
                        guard acc.w > 0.002 else { continue }
                        let d = (y * box.w + x) * 4
                        let al = min(1, acc.w)
                        dst[d] = UInt8(Float(SRGB.encode(acc.x / acc.w)) * al + 0.5)
                        dst[d + 1] = UInt8(Float(SRGB.encode(acc.y / acc.w)) * al + 0.5)
                        dst[d + 2] = UInt8(Float(SRGB.encode(acc.z / acc.w)) * al + 0.5)
                        dst[d + 3] = UInt8(al * 255 + 0.5)
                    }
                }
            }
        }
        return o
    }

    /// Kontrolbillede (rect): rødt = bevares fra originalen (finger), blåt = det gamle tryk
    func debugMask() -> RGBA8 {
        var o = RGBA8(w: rw, h: rh)
        for i in 0..<(rw * rh) {
            let v = SRGB.encode(orig[i * 3 + 1]) / 2
            let kf = keep[i] * (inCard[i] ? 1 : 0)
            o.px[i * 4] = UInt8(min(255, Float(v) + 200 * kf))
            o.px[i * 4 + 1] = v
            o.px[i * 4 + 2] = UInt8(min(255, Float(v) + (inCard[i] && white[i] < 0.5 && kf < 0.5 ? 120 : 0)))
            o.px[i * 4 + 3] = 255
        }
        return o
    }

    // MARK: Hjælpere

    static func percentile(_ v: [Float], _ p: Float) -> Float {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s[max(0, min(s.count - 1, Int(Float(s.count - 1) * p)))]
    }

    static func dilate(_ a: [Bool], _ w: Int, _ h: Int, _ r: Int) -> [Bool] {
        var cur = a
        for _ in 0..<r {
            var nx = cur
            for y in 0..<h {
                for x in 0..<w where !cur[y * w + x] {
                    let i = y * w + x
                    if (x > 0 && cur[i - 1]) || (x < w - 1 && cur[i + 1]) || (y > 0 && cur[i - w]) || (y < h - 1 && cur[i + w]) { nx[i] = true }
                }
            }
            cur = nx
        }
        return cur
    }

    static func erode(_ a: [Bool], _ w: Int, _ h: Int, _ r: Int) -> [Bool] {
        dilate(a.map { !$0 }, w, h, r).map { !$0 }
    }

    /// Tre kasse-sløringer ≈ Gauss med σ ≈ r (separabel, glidende sum)
    static func boxBlur3(_ src: [Float], _ w: Int, _ h: Int, _ ch: Int, _ r: Int) -> [Float] {
        var a = src
        var b = [Float](repeating: 0, count: src.count)
        for _ in 0..<3 {
            boxPass(a, &b, w, h, ch, r, horizontal: true)
            boxPass(b, &a, w, h, ch, r, horizontal: false)
        }
        return a
    }

    private static func boxPass(_ s: [Float], _ d: inout [Float], _ w: Int, _ h: Int, _ ch: Int, _ r: Int, horizontal: Bool) {
        let len = horizontal ? w : h, lines = horizontal ? h : w
        let step = horizontal ? ch : w * ch, lineStep = horizontal ? w * ch : ch
        let inv = 1 / Float(2 * r + 1)
        s.withUnsafeBufferPointer { s in
            d.withUnsafeMutableBufferPointer { d in
                for l in 0..<lines {
                    for c in 0..<ch {
                        let base = l * lineStep + c
                        // kanterne: gentag yderste pixel
                        var acc: Float = 0
                        for k in -r...r { acc += s[base + max(0, min(len - 1, k)) * step] }
                        for i in 0..<len {
                            d[base + i * step] = acc * inv
                            let add = min(len - 1, i + r + 1), sub = max(0, i - r)
                            acc += s[base + add * step] - s[base + sub * step]
                        }
                    }
                }
            }
        }
    }

    /// Gauss-sløring (separabel), `ch` kanaler pr. pixel
    static func gaussian(_ src: [Float], _ w: Int, _ h: Int, _ ch: Int, _ sigma: Float) -> [Float] {
        let r = max(1, Int((sigma * 3).rounded(.up)))
        var k = (-r...r).map { expf(-Float($0 * $0) / (2 * sigma * sigma)) }
        let sum = k.reduce(0, +)
        k = k.map { $0 / sum }
        var tmp = [Float](repeating: 0, count: src.count)
        var out = [Float](repeating: 0, count: src.count)
        src.withUnsafeBufferPointer { s in
            tmp.withUnsafeMutableBufferPointer { t in
                for y in 0..<h {
                    for x in 0..<w {
                        for c in 0..<ch {
                            var acc: Float = 0
                            for j in -r...r { acc += s[(y * w + max(0, min(w - 1, x + j))) * ch + c] * k[j + r] }
                            t[(y * w + x) * ch + c] = acc
                        }
                    }
                }
            }
        }
        tmp.withUnsafeBufferPointer { s in
            out.withUnsafeMutableBufferPointer { t in
                for y in 0..<h {
                    for x in 0..<w {
                        for c in 0..<ch {
                            var acc: Float = 0
                            for j in -r...r { acc += s[(max(0, min(h - 1, y + j)) * w + x) * ch + c] * k[j + r] }
                            t[(y * w + x) * ch + c] = acc
                        }
                    }
                }
            }
        }
        return out
    }
}
