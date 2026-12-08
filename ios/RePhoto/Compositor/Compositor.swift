// Lægger et nyt kort ind i det ægte foto, præcis hvor det gamle kort er:
//  1. kortets fire hjørner (Vision, eller justeret i hånden)            → perspektiv
//  2. lyset på det gamle kort, målt i 2 × 2 felter + sort-niveau          → samme lys, farvetone og skygge
//  3. sløring efter kortets størrelse + lidt korn                       → samme skarphed som fotoet
//  4. fingre over kortet (Vision håndled + hudfarve)                    → fingrene bliver liggende ovenpå
// Resultatet er et lille gennemsigtigt billede (kun kortets område), der lægges oven på fotoet. Det tager ca.
// 10–40 ms at lave og kan derfor skiftes på et øjeblik.
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

struct Overlay {
    var image: CGImage
    var rect: CGRect   // normaliseret (0…1), origo øverst til venstre
}

/// Kortbillederne i Resources/Cards (AS.png, 10H.png, KC.png, back-red.png …)
enum CardArt {
    private static var cache: [String: CIImage] = [:]
    private static let lock = NSLock()

    static func url(_ name: String) -> URL? {
        Bundle.main.resourceURL?.appendingPathComponent("Cards", isDirectory: true).appendingPathComponent(name + ".png")
    }

    static func image(_ name: String) -> CIImage? {
        lock.lock(); defer { lock.unlock() }
        if let c = cache[name] { return c }
        guard let u = url(name), let img = CIImage(contentsOf: u) else { return nil }
        let moved = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        cache[name] = moved
        return moved
    }

    static func uiImage(_ name: String) -> UIImage? {
        guard let u = url(name) else { return nil }
        return UIImage(contentsOfFile: u.path)
    }
}

final class Compositor: @unchecked Sendable {
    static let context = CIContext(options: [.cacheIntermediates: false])
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    let baseCG: CGImage
    let base: CIImage
    let W: CGFloat
    let H: CGFloat
    /// Kortets hjørner (fundet eller justeret), uden udvidelse
    private(set) var quad: Quad
    /// true = Vision fandt et kort; false = gættet midt i billedet
    private(set) var found: Bool
    private(set) var light = LightEstimate.neutral
    private(set) var hands: [CardDetector.HandShape] = []
    private var mask: CIImage?
    private var maskBuilt = false
    private let small: Bitmap

    struct Bitmap {
        var data: [UInt8]
        var w: Int
        var h: Int
        /// sRGB 0…1 ved et normaliseret punkt (origo øverst til venstre)
        func rgb(_ x: CGFloat, _ y: CGFloat) -> SIMD3<Float> {
            let px = min(w - 1, max(0, Int(x * CGFloat(w)))), py = min(h - 1, max(0, Int(y * CGFloat(h))))
            let o = (py * w + px) * 4
            return SIMD3(Float(data[o]), Float(data[o + 1]), Float(data[o + 2])) / 255
        }
    }

    init(image: CGImage, manualQuad: Quad?) {
        baseCG = image
        base = CIImage(cgImage: image)
        W = CGFloat(image.width)
        H = CGFloat(image.height)
        small = Self.bitmap(image, maxPx: 900) ?? Bitmap(data: [0, 0, 0, 0], w: 1, h: 1)
        quad = Quad.centered(imageW: Double(image.width), imageH: Double(image.height))
        found = false

        if let manualQuad {
            quad = manualQuad
            found = true
        } else {
            // de bedste kandidater; lyse firkanter (hvid forside eller hvid kant) foretrækkes
            var best: (Quad, Double)?
            for c in CardDetector.candidates(image).prefix(5) {
                let px = sample(c.quad, w: 24, h: 34)
                let e = Lighting.estimate(rgb: px, w: 24, h: 34)
                let s = c.score * (0.35 + Double(Lighting.luma(e.meanWhite)))
                if best == nil || s > best!.1 { best = (c.quad, s) }
            }
            if let best { quad = best.0; found = true }
        }
        hands = CardDetector.hands(image).compactMap { CardDetector.shape($0, imageW: W, imageH: H) }
        measureLight()
        _ = fingerMask()      // laves her, så overlay() kun læser (kan køre på flere tråde)
    }

    /// Justér hjørnerne i hånden
    func setQuad(_ q: Quad) {
        quad = q
        found = true
        measureLight()
    }

    private func measureLight() {
        light = Lighting.estimate(rgb: sample(quad, w: 40, h: 56), w: 40, h: 56)
    }

    // MARK: Koordinater

    /// Normaliseret (origo øverst til venstre) → Core Image-pixels (origo nederst til venstre)
    func ci(_ p: P2) -> CGPoint { CGPoint(x: CGFloat(p.x) * W, y: (1 - CGFloat(p.y)) * H) }

    /// Kortets område rettet op til w × h pixels (sRGB 0…1, rækkevis fra øverst). Kanten skæres lidt fra.
    func sample(_ q: Quad, w: Int, h: Int) -> [Float] {
        let inner = q.expanded(-0.05, w: Double(W), h: Double(H))
        let f = CIFilter.perspectiveCorrection()
        f.inputImage = base
        f.topLeft = ci(inner.tl)
        f.topRight = ci(inner.tr)
        f.bottomRight = ci(inner.br)
        f.bottomLeft = ci(inner.bl)
        guard let out = f.outputImage, out.extent.width > 1, out.extent.height > 1 else { return [] }
        let e = out.extent
        let scaled = out
            .transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(w) / e.width, y: CGFloat(h) / e.height))
        guard let cg = Self.context.createCGImage(scaled, from: CGRect(x: 0, y: 0, width: w, height: h),
                                                  format: .RGBA8, colorSpace: Self.sRGB),
              let bm = Self.bitmap(cg, maxPx: max(w, h)), bm.w == w, bm.h == h else { return [] }
        var out3 = [Float](repeating: 0, count: w * h * 3)
        for i in 0..<(w * h) {
            out3[i * 3] = Float(bm.data[i * 4]) / 255
            out3[i * 3 + 1] = Float(bm.data[i * 4 + 1]) / 255
            out3[i * 3 + 2] = Float(bm.data[i * 4 + 2]) / 255
        }
        return out3
    }

    /// Tegn et CGImage ind i en RGBA8-bitmap (række 0 = øverst), højst maxPx på den lange led
    static func bitmap(_ image: CGImage, maxPx: Int) -> Bitmap? {
        let s = min(1, CGFloat(maxPx) / CGFloat(max(image.width, image.height)))
        let w = max(1, Int((CGFloat(image.width) * s).rounded())), h = max(1, Int((CGFloat(image.height) * s).rounded()))
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? Bitmap(data: data, w: w, h: h) : nil
    }

    // MARK: Fingre

    /// Ligner farverne langs et stykke finger hud? (YCbCr, bredt interval)
    private func skinFraction(_ a: CGPoint, _ b: CGPoint) -> Double {
        var hits = 0
        let n = 7
        for i in 0..<n {
            let t = CGFloat(i) / CGFloat(n - 1)
            // Vision: origo nederst til venstre
            let x = a.x + (b.x - a.x) * t, y = 1 - (a.y + (b.y - a.y) * t)
            let c = small.rgb(x, y) * 255
            let cb = 128 - 0.168736 * c.x - 0.331264 * c.y + 0.5 * c.z
            let cr = 128 + 0.5 * c.x - 0.418688 * c.y - 0.081312 * c.z
            let lum = 0.299 * c.x + 0.587 * c.y + 0.114 * c.z
            if cb >= 70 && cb <= 135 && cr >= 128 && cr <= 182 && lum > 25 { hits += 1 }
        }
        return Double(hits) / Double(n)
    }

    /// Maske: hvid = kortet ses, sort = finger (fotoet bliver liggende ovenpå)
    private func fingerMask() -> CIImage? {
        if maskBuilt { return mask }
        maskBuilt = true
        guard !hands.isEmpty else { return nil }
        let f: CGFloat = 4
        let mw = max(1, Int(W / f)), mh = max(1, Int(H / f))
        guard let ctx = CGContext(data: nil, width: mw, height: mh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: mw, height: mh))
        ctx.setStrokeColor(gray: 0, alpha: 1)
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        var drew = false
        func m(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * CGFloat(mw), y: p.y * CGFloat(mh)) }   // CGContext: y op, som Vision
        for hand in hands {
            let wpx = hand.width * W / f
            for (chain, scale) in hand.fingers.map({ ($0, CGFloat(1)) }) + [(hand.thumb, CGFloat(1.12))] where chain.count >= 2 {
                ctx.setLineWidth(wpx * scale)
                for i in 0..<(chain.count - 1) where skinFraction(chain[i], chain[i + 1]) >= 0.4 {
                    ctx.move(to: m(chain[i]))
                    ctx.addLine(to: m(chain[i + 1]))
                    ctx.strokePath()
                    drew = true
                }
            }
            if hand.palm.count >= 4 {
                let c = hand.palm.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x / CGFloat(hand.palm.count), y: $0.y + $1.y / CGFloat(hand.palm.count)) }
                if skinFraction(c, hand.palm[0]) >= 0.5 {
                    ctx.move(to: m(hand.palm[0]))
                    for p in hand.palm.dropFirst() { ctx.addLine(to: m(p)) }
                    ctx.closePath()
                    ctx.fillPath()
                    drew = true
                }
            }
        }
        guard drew, let cg = ctx.makeImage() else { return nil }
        let img = CIImage(cgImage: cg)
            .transformed(by: CGAffineTransform(scaleX: W / CGFloat(mw), y: H / CGFloat(mh)))
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 1.6)
            .cropped(to: base.extent)
        mask = img
        return img
    }

    /// Hvor fingrene er (til forhåndsvisningen i panelet): sort = finger
    func fingerPreview() -> CGImage? {
        guard let m = fingerMask() else { return nil }
        return Self.context.createCGImage(m, from: base.extent)
    }

    // MARK: Kortet

    /// Det nye kort som et gennemsigtigt billede over kortets område
    func overlay(_ name: String, s: Settings) -> Overlay? {
        guard let card = CardArt.image(name) else { return nil }
        let cw = card.extent.width, ch = card.extent.height
        let q = quad.rotated(s.turns).expanded(s.expand, w: Double(W), h: Double(H))

        // 1. sort tryk løftes (et foto har aldrig helt sort) + lysstyrke
        let black = CGFloat(Lighting.linear(min(0.3, light.black * Float(s.blackLevel))))
        let k = CGFloat(1) - black
        var img = card.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: black, y: black, z: black, w: 0),
        ])

        // 2. lyset: 2 × 2 felter med hvidfarven, glat overgang imellem (bilineær)
        let b = Float(s.brightness)
        func px(_ c: SIMD3<Float>, _ x: CGFloat, _ y: CGFloat) -> CIImage {
            let v = simd_clamp3(c * b, 0, 1)
            let col = CIColor(red: CGFloat(v.x), green: CGFloat(v.y), blue: CGFloat(v.z), alpha: 1, colorSpace: Self.sRGB)
                ?? CIColor(red: CGFloat(v.x), green: CGFloat(v.y), blue: CGFloat(v.z))
            return CIImage(color: col).cropped(to: CGRect(x: x, y: y, width: 1, height: 1))
        }
        let wl = light.white.count == 4 ? light.white : LightEstimate.neutral.white
        // CI: y op → øverste række ligger ved y = 1
        let gain = px(wl[0], 0, 1)
            .composited(over: px(wl[1], 1, 1))
            .composited(over: px(wl[2], 0, 0))
            .composited(over: px(wl[3], 1, 0))
            .clampedToExtent()
            .samplingLinear()
            .transformed(by: CGAffineTransform(scaleX: cw / 2, y: ch / 2))
            .cropped(to: card.extent)
        img = gain.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: img])
        img = img.applyingFilter("CIBlendWithAlphaMask", parameters: [
            kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: card,
        ])

        // 3. perspektiv
        let pt = CIFilter.perspectiveTransform()
        pt.inputImage = img
        pt.topLeft = ci(q.tl)
        pt.topRight = ci(q.tr)
        pt.bottomRight = ci(q.br)
        pt.bottomLeft = ci(q.bl)
        guard var warped = pt.outputImage else { return nil }

        // 4. skarphed: et foto er aldrig knivskarpt; mere sløring jo større kortet er i billedet
        let side = q.sides(w: Double(W), h: Double(H))
        let radius = CGFloat(s.softness) * CGFloat(0.35 + side.height / 1100)
        if radius > 0.05 { warped = warped.applyingGaussianBlur(sigma: Double(radius)) }

        // 5. korn (kun på kortet)
        if s.grain > 0.001 {
            let a = CGFloat(s.grain)
            let noise = CIFilter.randomGenerator().outputImage!
                .transformed(by: CGAffineTransform(scaleX: 1.4, y: 1.4))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: a, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: a, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: a, y: 0, z: 0, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: -a / 2, y: -a / 2, z: -a / 2, w: 0),
                ])
                .cropped(to: warped.extent)
            let noisy = noise.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: warped])
            warped = noisy.applyingFilter("CIBlendWithAlphaMask", parameters: [
                kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: warped,
            ])
        }

        // 6. fingre ovenpå
        if s.keepFingers, let m = fingerMask() {
            warped = warped.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: m,
            ])
        }

        let box = warped.extent.intersection(base.extent).integral
        guard box.width >= 1, box.height >= 1,
              let cg = Self.context.createCGImage(warped, from: box, format: .RGBA8, colorSpace: Self.sRGB) else { return nil }
        return Overlay(image: cg, rect: CGRect(x: box.minX / W, y: (H - box.maxY) / H, width: box.width / W, height: box.height / H))
    }

    // MARK: Samlet billede

    /// Fotoet med kortet, højst maxPx på den lange led (miniaturer, gem i kamerarullen)
    static func compose(base: CGImage, overlay: Overlay?, maxPx: CGFloat) -> CGImage? {
        let s = min(1, maxPx / CGFloat(max(base.width, base.height)))
        let size = CGSize(width: (CGFloat(base.width) * s).rounded(), height: (CGFloat(base.height) * s).rounded())
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 1
        f.opaque = true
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
