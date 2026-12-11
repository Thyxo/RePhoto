// Lægger et nyt kort ind i det ægte foto, præcis hvor det gamle kort er. Selve arbejdet sker i Model/CardSwap
// (ren Swift, testet på rigtige fotos): kortets kanter findes præcist, lyset måles på det gamle korts hvide papir,
// og kun trykket skiftes, så fotoets eget lys, støj og skarphed bliver. Fingre og andet over kortet bliver liggende.
// Her: Vision finder kortet, billeder laves om til pixels og tilbage.
//
// Resultatet er et lille gennemsigtigt billede (kun kortets område), der lægges oven på fotoet, så et skift er
// øjeblikkeligt.
import CoreGraphics
import UIKit

struct Overlay {
    var image: CGImage
    var rect: CGRect   // normaliseret (0…1), origo øverst til venstre
}

/// Kortbillederne i Resources/Cards (AS.png, 10H.png, KC.png, back-red.png …)
enum CardArt {
    private static var cache: [String: RGBA8] = [:]
    private static let lock = NSLock()

    static func url(_ name: String) -> URL? {
        Bundle.main.resourceURL?.appendingPathComponent("Cards", isDirectory: true).appendingPathComponent(name + ".png")
    }

    /// Kortet som pixels, lagt på hvidt papir
    static func pixels(_ name: String) -> RGBA8? {
        lock.lock(); defer { lock.unlock() }
        if let c = cache[name] { return c }
        guard let u = url(name), let src = UIImage(contentsOfFile: u.path)?.cgImage,
              let bm = Compositor.pixels(src, w: src.width, h: src.height, background: .white) else { return nil }
        cache[name] = bm
        return bm
    }

    /// Alle 52 forsider, nedskaleret (180 × 251), til genkendelse af det gamle kort (ny metode, beta)
    static let library: CardMatch.Library = {
        var arts: [(name: String, art: RGBA8)] = []
        for c in Card.all {
            guard let u = url(c.code), let src = UIImage(contentsOfFile: u.path)?.cgImage,
                  let bm = Compositor.pixels(src, w: 180, h: 251, background: .white) else { continue }
            arts.append((c.code, bm))
        }
        return CardMatch.Library(arts: arts)
    }()

    static func uiImage(_ name: String) -> UIImage? {
        guard let u = url(name) else { return nil }
        return UIImage(contentsOfFile: u.path)
    }
}

final class Compositor: @unchecked Sendable {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Fotoet som almindelig 8-bit sRGB (hurtigt at vise og zoome i)
    let baseCG: CGImage
    let W: CGFloat
    let H: CGFloat
    /// Kortets hjørner (fundet, finjusteret eller justeret i hånden), normaliseret
    private(set) var quad: Quad
    /// true = kortet er fundet (eller justeret i hånden); false = gættet midt i billedet
    private(set) var found: Bool
    private let lock = NSLock()
    private var swap: CardSwap?
    private var swapTurns = 0
    private var manual: Bool
    /// Ny metode (beta): det gamle kort er genkendt (navn, og om det vender på hovedet i forhold til `quad`)
    private(set) var matched: (name: String, rot: Bool, score: Double)?

    /// Antal forskellige bud på kortet (til "Prøv igen"), og hvilket der er brugt (0 = det bedste)
    private(set) var alternatives = 0
    private(set) var choice = 0

    /// `method`: "classic" (lyse områder + Vision) eller "match" (beta: kanter + genkendelse blandt de 52 kort;
    /// findes intet sikkert kort, bruges den klassiske). `attempt` > 0 ("Prøv igen"): brug det næste bud
    /// (den anden metode, så de næstbedste firkanter); efter det sidste begyndes forfra.
    /// `hint`: punktet der blev trykket på i kameraet (normaliseret, origo øverst til venstre): kortet ligger dér
    init(image: CGImage, manualQuad: Quad?, method: String = "classic", attempt: Int = 0, hint: P2? = nil) {
        let w = image.width, h = image.height
        let bm = Self.pixels(image, w: w, h: h, background: .black)
        baseCG = bm.flatMap { Self.cgImage($0, premultiplied: false) } ?? image
        W = CGFloat(w)
        H = CGFloat(h)
        quad = Quad.centered(imageW: Double(w), imageH: Double(h))
        found = false
        manual = manualQuad != nil

        if let manualQuad {
            quad = manualQuad
            found = true
        } else if let bm {
            let near = hint.map { P2($0.x * Double(w), $0.y * Double(h)) }
            let visionAll = CardDetector.candidates(image).prefix(8)
            let vision = visionAll.map { c in c.quad.points.map { P2($0.x * Double(w), $0.y * Double(h)) } }
            // genkendelse: altid med "match", ellers kun når der prøves igen
            var match: CardMatch.Result?
            if method == "match" || attempt > 0 {
                match = CardMatch.locate(bm, extra: Array(vision), near: near, library: CardArt.library)
                if let m = match, let near, !CardFinder.covers(m.quad, near) { match = nil }
            }
            // Visions firkanter og CardFinders lyse områder vurderes ens (lys kant, kontrast, størrelse); en firkant
            // inde i en større, der også ligner et kort (en pip, en hylde), taber.
            var classic: [[P2]] = []
            if method != "match" || match == nil || attempt > 0 {
                let small = CardFinder.small(bm)
                var cands = CardFinder.find(bm)
                for (c, q) in zip(visionAll, vision) {
                    cands.append((q, CardFinder.score(small, quad: q) * (0.7 + 0.3 * min(1, c.score))))
                }
                // med et tryk på kortet: kun firkanter om punktet (findes ingen, så alle)
                if let near {
                    let around = cands.filter { CardFinder.covers($0.quad, near) }
                    if !around.isEmpty { cands = around }
                }
                let ranked = CardFinder.rank(cands)
                for (k, c) in ranked.enumerated() where c.score > (k == 0 ? 0.08 : 0.02) && classic.count < 6 {
                    if k > 0 && attempt == 0 { break }
                    classic.append(c.quad)
                }
            }
            // rækkefølgen af bud: metodens bedste, den anden metodes bedste, så de næstbedste firkanter
            var alts: [(q: [P2], m: CardMatch.Result?)] = []
            func add(_ q: [P2], _ m: CardMatch.Result?) {
                let c = CardFinder.center(q), sd = CardFinder.side(q)
                if alts.contains(where: { (CardFinder.center($0.q) - c).length < 0.1 * sd && abs(CardFinder.side($0.q) - sd) < 0.15 * sd }) { return }
                alts.append((q, m))
            }
            if method == "match", let m = match { add(m.quad, m) }
            if let first = classic.first { add(first, nil) }
            if method != "match", let m = match { add(m.quad, m) }
            for q in classic.dropFirst() { add(q, nil) }
            alternatives = alts.count
            if !alts.isEmpty {
                choice = attempt % alts.count
                let a = alts[choice]
                let n = a.q.map { P2($0.x / Double(w), $0.y / Double(h)) }
                quad = Quad(tl: n[0], tr: n[1], br: n[2], bl: n[3])
                found = true
                if let m = a.m { matched = (m.name, m.rot, m.score) }
            }
        }
        if let bm { build(bm, turns: 0) }
    }

    /// Justér hjørnerne i hånden
    func setQuad(_ q: Quad) {
        lock.lock(); defer { lock.unlock() }
        quad = q
        found = true
        manual = true
        if let bm = Self.pixels(baseCG, w: baseCG.width, h: baseCG.height, background: .black) { build(bm, turns: swapTurns) }
    }

    private func build(_ bm: RGBA8, turns: Int) {
        let q = quad.rotated(turns).points.map { P2($0.x * Double(W), $0.y * Double(H)) }
        if let mt = matched, turns % 2 == 0, let old = CardArt.pixels(mt.name) {
            // kortet er genkendt: hjørnerne er allerede præcise, og det vides, hvor det gamle tryk er
            swap = CardSwap(image: bm, quad: q, refine: false, oldArt: old, oldRot: mt.rot != (turns % 4 == 2))
        } else {
            swap = CardSwap(image: bm, quad: q, refine: !manual && found)
        }
        swapTurns = turns
        // de finjusterede hjørner bruges fremover (rammen i panelet, gnid på kortet)
        if let s = swap, s.refined {
            let r = s.quad.map { P2($0.x / Double(W), $0.y / Double(H)) }
            quad = Quad(tl: r[0], tr: r[1], br: r[2], bl: r[3]).rotated(-turns)
        }
    }

    private func current(turns: Int) -> CardSwap? {
        lock.lock(); defer { lock.unlock() }
        if turns != swapTurns, let bm = Self.pixels(baseCG, w: baseCG.width, h: baseCG.height, background: .black) {
            build(bm, turns: turns)
        }
        return swap
    }

    /// Hvor stor en del af kortet fingre o.l. dækker (til panelet)
    var fingerShare: Double {
        lock.lock(); defer { lock.unlock() }
        guard let s = swap else { return 0 }
        return Double(s.fingerPixels) / Double(max(1, s.cw * s.ch))
    }

    /// Det gamle kort er en bagside (eller mest tryk): fingre findes da på hudfarven
    var oldCardIsBack: Bool {
        lock.lock(); defer { lock.unlock() }
        return (swap?.whiteFraction ?? 1) < 0.35
    }

    // MARK: Kortet

    func overlay(_ name: String, s: Settings) -> Overlay? {
        guard let sw = current(turns: s.turns), let art = CardArt.pixels(name) else { return nil }
        var p = CardSwap.Params()
        p.brightness = Float(s.brightness)
        p.black = Float(s.blackLevel)
        p.softness = Float(s.softness)
        p.noise = Float(s.noise)
        p.sharpen = Float(s.sharpen)
        p.fingers = s.keepFingers
        let o = sw.render(art: art, p: p)
        guard let cg = Self.cgImage(o, premultiplied: true) else { return nil }
        let b = sw.box
        return Overlay(image: cg, rect: CGRect(x: CGFloat(b.x) / W, y: CGFloat(b.y) / H,
                                               width: CGFloat(b.w) / W, height: CGFloat(b.h) / H))
    }

    /// Kontrolbillede af kortet: rødt = bevares fra fotoet (finger), blåt = det gamle tryk
    func fingerPreview() -> CGImage? {
        lock.lock()
        let sw = swap
        lock.unlock()
        guard let sw else { return nil }
        return Self.cgImage(sw.debugMask(), premultiplied: false)
    }

    // MARK: Pixels

    /// Tegn et CGImage ind i 8-bit sRGB-pixels på w × h (række 0 = øverst), på en ensfarvet baggrund
    static func pixels(_ image: CGImage, w: Int, h: Int, background: UIColor) -> RGBA8? {
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.setFillColor(background.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? RGBA8(w: w, h: h, px: data) : nil
    }

    static func cgImage(_ b: RGBA8, premultiplied: Bool) -> CGImage? {
        guard b.w > 0, b.h > 0, let provider = CGDataProvider(data: Data(b.px) as CFData) else { return nil }
        let info = premultiplied ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast
        return CGImage(width: b.w, height: b.h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: b.w * 4, space: sRGB,
                       bitmapInfo: CGBitmapInfo(rawValue: info.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }

    // MARK: Samlet billede

    /// Fotoet med kortet, højst maxPx på den lange led (miniaturer, gem i kamerarullen)
    static func compose(base: CGImage, overlay: Overlay?, maxPx: CGFloat) -> CGImage? {
        let s = min(1, maxPx / CGFloat(max(base.width, base.height)))
        let size = CGSize(width: (CGFloat(base.width) * s).rounded(), height: (CGFloat(base.height) * s).rounded())
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 1
        f.opaque = true
        f.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            UIImage(cgImage: base).draw(in: CGRect(origin: .zero, size: size))
            if let o = overlay {
                let r = CGRect(x: o.rect.minX * size.width, y: o.rect.minY * size.height,
                               width: o.rect.width * size.width, height: o.rect.height * size.height)
                UIImage(cgImage: o.image).draw(in: r)
            }
        }.cgImage
    }
}
