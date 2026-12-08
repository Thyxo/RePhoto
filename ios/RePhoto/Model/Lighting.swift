// Lyset på kortet i det ægte foto. Billedet af det gamle kort rettes op (kortets eget koordinatsystem) og deles i
// 2 × 2 felter. I hvert felt er de lyseste pixels kortets hvide (forsiden eller den hvide kant på bagsiden), så de
// giver farven og styrken af lyset dér. Det nye kort ganges med dem, så det får samme lys, farvetone og skygge.
import Foundation

struct LightEstimate: Codable, Equatable {
    /// Hvid i hvert felt (sRGB 0…1): øverst v, øverst h, nederst v, nederst h
    var white: [SIMD3<Float>]
    /// Mørkeste niveau i billedet af kortet (sRGB 0…1): sort tryk bliver aldrig helt sort på et foto
    var black: Float

    static let neutral = LightEstimate(white: Array(repeating: SIMD3(0.92, 0.92, 0.92), count: 4), black: 0.04)

    var meanWhite: SIMD3<Float> { white.reduce(SIMD3<Float>(0, 0, 0), +) / Float(max(1, white.count)) }
}

enum Lighting {
    static func luma(_ c: SIMD3<Float>) -> Float { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }

    /// - rgb: w × h pixels, rækkevis fra øverst til venstre, 3 værdier pr. pixel (sRGB 0…1)
    static func estimate(rgb: [Float], w: Int, h: Int) -> LightEstimate {
        guard w >= 2, h >= 2, rgb.count >= w * h * 3 else { return .neutral }
        func px(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let o = (y * w + x) * 3
            return SIMD3(rgb[o], rgb[o + 1], rgb[o + 2])
        }
        var whites: [SIMD3<Float>] = []
        var all: [Float] = []
        all.reserveCapacity(w * h)
        for qy in 0..<2 {
            for qx in 0..<2 {
                var cell: [SIMD3<Float>] = []
                for y in (qy * h / 2)..<((qy + 1) * h / 2) {
                    for x in (qx * w / 2)..<((qx + 1) * w / 2) { cell.append(px(x, y)) }
                }
                cell.sort { luma($0) < luma($1) }
                // gennemsnit af de lyseste 8 % (men ikke de allerlyseste 1 %: refleksioner)
                let n = cell.count
                let lo = Int(Double(n) * 0.91), hi = max(lo + 1, Int(Double(n) * 0.99))
                var sum = SIMD3<Float>(0, 0, 0)
                for i in lo..<min(n, hi) { sum += cell[i] }
                whites.append(sum / Float(max(1, min(n, hi) - lo)))
                all.append(contentsOf: cell.map(luma))
            }
        }
        // felter der er meget mørkere end de andre (en finger, en skygge fra hånden) trækkes mod midten
        let lumas = whites.map(luma).sorted()
        let median = (lumas[1] + lumas[2]) / 2
        for i in whites.indices {
            let l = luma(whites[i])
            if median > 0.02 && l < median * 0.6 { whites[i] = whites[i] * (median * 0.6 / max(0.001, l)) }
            if median > 0.02 && l > median * 1.5 { whites[i] = whites[i] * (median * 1.5 / l) }
            whites[i] = simd_clamp3(whites[i], 0.06, 1)
        }
        all.sort()
        let black = all[min(all.count - 1, Int(Double(all.count) * 0.02))]
        return LightEstimate(white: whites, black: min(0.15, max(0, black * 0.8)))
    }

    /// sRGB → lineært lys (Core Image regner lineært)
    static func linear(_ v: Float) -> Float {
        v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
    }

    static func linear(_ c: SIMD3<Float>) -> SIMD3<Float> { SIMD3(linear(c.x), linear(c.y), linear(c.z)) }
}

func simd_clamp3(_ v: SIMD3<Float>, _ lo: Float, _ hi: Float) -> SIMD3<Float> {
    SIMD3(min(hi, max(lo, v.x)), min(hi, max(lo, v.y)), min(hi, max(lo, v.z)))
}
