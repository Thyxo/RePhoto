// Finder kortet i det ægte foto med Vision (firkanter med et korts form). CardSwap finjusterer bagefter kanterne.
import CoreGraphics
import Vision

enum CardDetector {
    struct Candidate {
        var quad: Quad
        var score: Double
    }

    /// Firkanter der ligner et kort, bedste først. Koordinater: normaliseret, origo øverst til venstre, kortet på højkant.
    static func candidates(_ image: CGImage) -> [Candidate] {
        let w = Double(image.width), h = Double(image.height)
        let req = VNDetectRectanglesRequest()
        req.minimumAspectRatio = 0.45
        req.maximumAspectRatio = 0.95
        req.minimumSize = 0.03
        req.maximumObservations = 16
        req.quadratureTolerance = 35
        req.minimumConfidence = 0.3
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        do { try handler.perform([req]) } catch { return [] }
        var out: [Candidate] = []
        for o in req.results ?? [] {
            // Vision: origo nederst til venstre
            let pts = [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft].map { P2(Double($0.x), 1 - Double($0.y)) }
            guard let q = Quad.sorted(pts) else { continue }
            let s = q.cardScore(w: w, h: h, confidence: Double(o.confidence))
            if s > 0.02 { out.append(Candidate(quad: q.portrait(w: w, h: h), score: s)) }
        }
        return out.sorted { $0.score > $1.score }
    }
}
