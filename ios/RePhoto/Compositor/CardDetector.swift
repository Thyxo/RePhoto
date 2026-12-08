// Finder kortet og hænderne i det ægte foto med Vision.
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

    /// Hænder i billedet (til at bevare fingre, der ligger over kortet)
    static func hands(_ image: CGImage) -> [VNHumanHandPoseObservation] {
        let req = VNDetectHumanHandPoseRequest()
        req.maximumHandCount = 4
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        do { try handler.perform([req]) } catch { return [] }
        return req.results ?? []
    }

    /// Fingrenes led som kæder (fra roden ud mod spidsen) + håndfladen. Punkter: normaliseret, origo nederst til venstre.
    struct HandShape {
        var fingers: [[CGPoint]]
        var thumb: [CGPoint]
        var palm: [CGPoint]
        var width: CGFloat          // fingerbredde i normaliserede x-enheder (ganges med billedets bredde)
    }

    static func shape(_ o: VNHumanHandPoseObservation, imageW: CGFloat, imageH: CGFloat, minConfidence: Float = 0.35) -> HandShape? {
        guard let pts = try? o.recognizedPoints(.all) else { return nil }
        func p(_ j: VNHumanHandPoseObservation.JointName) -> CGPoint? {
            guard let r = pts[j], r.confidence >= minConfidence else { return nil }
            return r.location
        }
        func chain(_ js: [VNHumanHandPoseObservation.JointName]) -> [CGPoint] { js.compactMap(p) }
        // fingerbredde ud fra afstanden mellem knoerne (i pixels)
        func dist(_ a: CGPoint?, _ b: CGPoint?) -> CGFloat? {
            guard let a, let b else { return nil }
            return hypot((a.x - b.x) * imageW, (a.y - b.y) * imageH)
        }
        let pairs: [(VNHumanHandPoseObservation.JointName, VNHumanHandPoseObservation.JointName)] =
            [(.indexMCP, .middleMCP), (.middleMCP, .ringMCP), (.ringMCP, .littleMCP)]
        let ds = pairs.compactMap { dist(p($0.0), p($0.1)) }
        var widthPx: CGFloat
        if !ds.isEmpty { widthPx = ds.reduce(0, +) / CGFloat(ds.count) * 0.95 }
        else if let d = dist(p(.wrist), p(.middleMCP)) { widthPx = d * 0.22 }
        else if let d = dist(p(.indexPIP), p(.indexTip)) { widthPx = d * 0.45 }
        else { return nil }
        widthPx = max(4, widthPx)
        let fingers = [
            chain([.indexMCP, .indexPIP, .indexDIP, .indexTip]),
            chain([.middleMCP, .middlePIP, .middleDIP, .middleTip]),
            chain([.ringMCP, .ringPIP, .ringDIP, .ringTip]),
            chain([.littleMCP, .littlePIP, .littleDIP, .littleTip]),
        ].filter { $0.count >= 2 }
        let thumb = chain([.thumbCMC, .thumbMP, .thumbIP, .thumbTip])
        let palm = chain([.wrist, .thumbCMC, .indexMCP, .middleMCP, .ringMCP, .littleMCP])
        return HandShape(fingers: fingers, thumb: thumb, palm: palm.count >= 4 ? palm : [], width: widthPx / imageW)
    }
}
