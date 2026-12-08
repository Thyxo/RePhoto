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
        maskBuilt = false          // hudfarven måles uden for kortet, så masken laves igen
        mask = nil
        _ = fingerMask()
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
        return bitmap(image, w: max(1, Int((CGFloat(image.width) * s).rounded())), h: max(1, Int((CGFloat(image.height) * s).rounded())))
    }

    /// Tegn et CGImage ind i en RGBA8-bitmap på præcis w × h (række 0 = øverst)
    static func bitmap(_ image: CGImage, w: Int, h: Int) -> Bitmap? {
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
    //
    // Vision giver håndleddene. Omkring fingrene tegnes et bredt omrids; inden for det bevares kun de pixels, der har
    // samme farve som hånden selv (målt på led, der ligger uden for kortet). Så bliver en finger foran kortet liggende,
    // mens kortets eget mønster (fx gult/sort på en bagside) ikke forveksles med hud.

    /// Hudfarven: gennemsnit omkring håndled uden for kortet (RGB 0…255), eller nil
    private func referenceSkin(_ pix: Bitmap) -> SIMD3<Float>? {
        let card = quad.expanded(0.12, w: Double(W), h: Double(H))
        var sum = SIMD3<Float>(0, 0, 0)
        var n: Float = 0
        for hand in hands {
            for p in hand.fingers.flatMap({ $0 }) + hand.thumb + hand.palm {
                let x = Double(p.x), y = 1 - Double(p.y)        // Vision: origo nederst
                if card.contains(P2(x, y)) { continue }
                for dy in -1...1 {
                    for dx in -1...1 {
                        let c = pix.rgb(CGFloat(x) + CGFloat(dx) / CGFloat(pix.w), CGFloat(y) + CGFloat(dy) / CGFloat(pix.h)) * 255
                        sum += c
                        n += 1
                    }
                }
            }
        }
        return n >= 9 ? sum / n : nil
    }

    /// Har pixlen (RGB 0…255) hudens farve?
    private static func isSkin(_ c: SIMD3<Float>, ref: SIMD3<Float>?) -> Bool {
        let s = c.x + c.y + c.z
        guard s > 30 else { return false }
        if let ref {
            let rs = ref.x + ref.y + ref.z
            let dr = c.x / s - ref.x / rs, dg = c.y / s - ref.y / rs
            let ratio = s / max(1, rs)
            return (dr * dr + dg * dg).squareRoot() < 0.035 && ratio > 0.55 && ratio < 1.6
        }
        // ingen reference: bredt YCbCr-interval
        let cb = 128 - 0.168736 * c.x - 0.331264 * c.y + 0.5 * c.z
        let cr = 128 + 0.5 * c.x - 0.418688 * c.y - 0.081312 * c.z
        return cb >= 77 && cb <= 127 && cr >= 133 && cr <= 173
    }

    /// Maske: hvid = kortet ses, sort = finger (fotoet bliver liggende ovenpå)
    private func fingerMask() -> CIImage? {
        if maskBuilt { return mask }
        maskBuilt = true
        guard !hands.isEmpty else { return nil }
        let f: CGFloat = 4
        let mw = max(1, Int(W / f)), mh = max(1, Int(H / f))
        guard mw >= 3, mh >= 3, let pix = Self.bitmap(baseCG, w: mw, h: mh) else { return nil }

        // 1. bredt omrids om fingre og håndflade (hvid = måske finger)
        var zone = [UInt8](repeating: 0, count: mw * mh)
        let drewZone = zone.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: mw, height: mh, bitsPerComponent: 8, bytesPerRow: mw,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.setStrokeColor(gray: 1, alpha: 1)
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            func m(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * CGFloat(mw), y: p.y * CGFloat(mh)) }   // CGContext: y op, som Vision
            for hand in hands {
                let wpx = hand.width * W / f
                for (chain, scale) in hand.fingers.map({ ($0, CGFloat(1.5)) }) + [(hand.thumb, CGFloat(1.7))] where chain.count >= 2 {
                    ctx.setLineWidth(wpx * scale)
                    ctx.move(to: m(chain[0]))
                    for p in chain.dropFirst() { ctx.addLine(to: m(p)) }
                    ctx.strokePath()
                }
                if hand.palm.count >= 4 {
                    ctx.move(to: m(hand.palm[0]))
                    for p in hand.palm.dropFirst() { ctx.addLine(to: m(p)) }
                    ctx.closePath()
                    ctx.fillPath()
                }
            }
            return true
        }
        guard drewZone else { return nil }

        // 2. inden for omridset: pixels med hudens farve = finger
        let ref = referenceSkin(pix)
        var out = [UInt8](repeating: 255, count: mw * mh)
        var any = false
        for i in 0..<(mw * mh) where zone[i] > 127 {
            let o = i * 4
            let c = SIMD3(Float(pix.data[o]), Float(pix.data[o + 1]), Float(pix.data[o + 2]))
            if Self.isSkin(c, ref: ref) { out[i] = 0; any = true }
        }
        guard any else { return nil }
        // små huller lukkes (én pixel i maskens opløsning)
        var closed = out
        for y in 1..<(mh - 1) {
            for x in 1..<(mw - 1) where out[y * mw + x] == 255 && zone[y * mw + x] > 127 {
                var black = 0
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] where out[(y + dy) * mw + x + dx] == 0 { black += 1 }
                if black >= 3 { closed[y * mw + x] = 0 }
            }
        }
        guard let provider = CGDataProvider(data: Data(closed) as CFData),
              let cg = CGImage(width: mw, height: mh, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: mw,
                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let img = CIImage(cgImage: cg)
            .transformed(by: CGAffineTransform(scaleX: W / CGFloat(mw), y: H / CGFloat(mh)))
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 1.4)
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
