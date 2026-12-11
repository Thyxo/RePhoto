// Tegnepad i kameraets søger: først et swipe mod kuløren (op ♥, venstre ♣, højre ♠, ned ♦), så tegnes værdien
// (A, 2-10, J, Q, K). Værdien genkendes med $P (punktsky: rækkefølge og retning af strøgene er ligegyldig).
import Foundation

/// Genkender et tegnet tegn blandt skabelonerne (Vatavu, Anthony & Wobbrock: $P point-cloud recognizer)
enum Glyphs {
    static let n = 32

    struct Template {
        let value: Int          // 1 = es … 13 = konge
        let points: [P2]
    }

    /// Strøg (hver en liste af punkter) → punktsky med n punkter, flyttet til tyngdepunktet og skaleret til 0…1
    static func normalize(_ strokes: [[P2]]) -> [P2] {
        let s = strokes.filter { !$0.isEmpty }
        guard !s.isEmpty else { return [] }
        var total = 0.0
        for st in s { for i in 1..<max(1, st.count) { total += (st[i] - st[i - 1]).length } }
        var pts: [P2] = []
        if total < 1e-9 {
            pts = Array(repeating: s[0][0], count: n)
        } else {
            // n punkter med ens afstand langs alle strøg (et spring mellem strøg tæller ikke)
            let step = total / Double(n - 1)
            var acc = 0.0
            pts.append(s[0][0])
            for st in s {
                guard st.count > 1 else { continue }
                var prev = st[0]
                var i = 1
                while i < st.count {
                    let cur = st[i]
                    let d = (cur - prev).length
                    if acc + d >= step && d > 0 {
                        let t = (step - acc) / d
                        let q = prev + (cur - prev) * t
                        pts.append(q)
                        prev = q
                        acc = 0
                    } else {
                        acc += d
                        prev = cur
                        i += 1
                    }
                }
            }
            while pts.count < n { pts.append(s.last!.last!) }
            if pts.count > n { pts = Array(pts.prefix(n)) }
        }
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in pts { minX = min(minX, p.x); minY = min(minY, p.y); maxX = max(maxX, p.x); maxY = max(maxY, p.y) }
        let size = max(maxX - minX, maxY - minY, 1e-9)
        var c = P2(0, 0)
        for p in pts { c = c + p }
        c = c * (1 / Double(pts.count))
        return pts.map { ($0 - c) * (1 / size) }
    }

    private static func cloudDistance(_ a: [P2], _ b: [P2], start: Int) -> Double {
        var matched = [Bool](repeating: false, count: n)
        var sum = 0.0
        var i = start
        repeat {
            var best = Double.infinity, index = 0
            for j in 0..<n where !matched[j] {
                let d = (a[i] - b[j]).length
                if d < best { best = d; index = j }
            }
            matched[index] = true
            let w = 1 - Double((i - start + n) % n) / Double(n)
            sum += w * best
            i = (i + 1) % n
        } while i != start
        return sum
    }

    static func distance(_ a: [P2], _ b: [P2]) -> Double {
        guard a.count == n, b.count == n else { return .infinity }
        let step = Int(Double(n).squareRoot())
        var best = Double.infinity
        for i in stride(from: 0, to: n, by: step) {
            best = min(best, cloudDistance(a, b, start: i), cloudDistance(b, a, start: i))
        }
        return best
    }

    /// Bedste værdi (1-13) og afstanden (lavere = sikrere), og afstanden til den bedste anden værdi
    static func recognize(_ strokes: [[P2]], templates: [Template] = Glyphs.templates)
        -> (value: Int, distance: Double, runnerUp: Double)? {
        let p = normalize(strokes)
        guard p.count == n else { return nil }
        var best: [Int: Double] = [:]
        for t in templates {
            let d = distance(p, t.points)
            if d < best[t.value] ?? .infinity { best[t.value] = d }
        }
        let sorted = best.sorted { $0.value < $1.value }
        guard let first = sorted.first else { return nil }
        return (first.key, first.value, sorted.count > 1 ? sorted[1].value : .infinity)
    }

    // MARK: Skabeloner (tegnet i en kasse ca. 0,6 bred × 1 høj, y nedad)

    private static func line(_ p: (Double, Double)...) -> [P2] { p.map { P2($0.0, $0.1) } }

    /// Bue om (cx, cy) med radier (rx, ry) fra vinkel a til b i grader (0 = højre, 90 = ned)
    private static func arc(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ a: Double, _ b: Double) -> [P2] {
        let k = max(6, Int(abs(b - a) / 12))
        return (0...k).map { i in
            let t = (a + (b - a) * Double(i) / Double(k)) * .pi / 180
            return P2(cx + rx * cos(t), cy + ry * sin(t))
        }
    }

    /// Hver værdi med de måder, den typisk tegnes på
    static let shapes: [(Int, [[P2]])] = {
        var s: [(Int, [[P2]])] = []
        // A (og et "1" tæller som es)
        s.append((1, [line((0, 1), (0.3, 0), (0.6, 1)), line((0.12, 0.62), (0.48, 0.62))]))
        s.append((1, [line((0, 1), (0.3, 0), (0.6, 1))]))
        s.append((1, [line((0.1, 0.18), (0.3, 0), (0.3, 1))]))
        s.append((1, [line((0.3, 0), (0.3, 1))]))
        // 2
        s.append((2, [arc(0.3, 0.27, 0.3, 0.27, 200, 380) + line((0.0, 1), (0.62, 1))]))
        s.append((2, [arc(0.3, 0.3, 0.3, 0.3, 190, 360) + line((0.6, 0.3), (0.0, 1), (0.62, 1))]))
        // 3
        s.append((3, [arc(0.3, 0.25, 0.28, 0.25, 210, 450) + arc(0.3, 0.75, 0.3, 0.25, 270, 510)]))
        s.append((3, [line((0, 0), (0.6, 0), (0.2, 0.42)) + arc(0.3, 0.7, 0.3, 0.3, 250, 500)]))
        // 4
        s.append((4, [line((0.45, 0), (0, 0.68), (0.62, 0.68)), line((0.45, 0.3), (0.45, 1))]))
        s.append((4, [line((0.05, 0), (0.02, 0.6), (0.62, 0.6)), line((0.45, 0), (0.45, 1))]))
        // 5
        s.append((5, [line((0.58, 0), (0.08, 0), (0.05, 0.45)) + arc(0.3, 0.7, 0.3, 0.3, 225, 495)]))
        s.append((5, [line((0.08, 0), (0.05, 0.45)) + arc(0.3, 0.7, 0.3, 0.3, 225, 495), line((0.08, 0), (0.58, 0))]))
        // 6
        s.append((6, [arc(0.6, 0.62, 0.55, 0.62, 255, 180) + arc(0.3, 0.72, 0.28, 0.28, 180, 540)]))
        s.append((6, [line((0.45, 0), (0.05, 0.62)) + arc(0.3, 0.72, 0.28, 0.28, 180, 540)]))
        // 7
        s.append((7, [line((0, 0), (0.6, 0), (0.18, 1))]))
        s.append((7, [line((0, 0), (0.6, 0), (0.18, 1)), line((0.12, 0.5), (0.52, 0.5))]))
        // 8
        s.append((8, [arc(0.3, 0.24, 0.22, 0.24, 0, 360), arc(0.3, 0.73, 0.28, 0.27, 0, 360)]))
        s.append((8, [arc(0.3, 0.24, 0.22, 0.24, 330, 90) + arc(0.3, 0.73, 0.28, 0.27, 270, -90) + arc(0.3, 0.24, 0.22, 0.24, 90, -30)]))
        // 9
        s.append((9, [arc(0.3, 0.28, 0.28, 0.28, 0, 360) + line((0.58, 0.28), (0.55, 1))]))
        s.append((9, [arc(0.3, 0.28, 0.28, 0.28, 0, 360) + arc(0.25, 0.4, 0.33, 0.6, 0, 110)]))
        // 10 (eller X)
        s.append((10, [line((0.02, 0.15), (0.12, 0), (0.12, 1)), arc(0.5, 0.5, 0.2, 0.5, 0, 360)]))
        s.append((10, [line((0.12, 0), (0.12, 1)), arc(0.5, 0.5, 0.2, 0.5, 0, 360)]))
        s.append((10, [line((0, 0), (0.7, 1)), line((0.7, 0), (0, 1))]))
        // J
        s.append((11, [line((0.5, 0), (0.5, 0.75)) + arc(0.27, 0.75, 0.23, 0.25, 0, 180)]))
        s.append((11, [line((0.15, 0), (0.75, 0)), line((0.5, 0), (0.5, 0.75)) + arc(0.27, 0.75, 0.23, 0.25, 0, 180)]))
        // Q
        s.append((12, [arc(0.3, 0.45, 0.3, 0.45, 0, 360), line((0.35, 0.7), (0.68, 1))]))
        s.append((12, [arc(0.3, 0.45, 0.3, 0.45, 270, 630) + line((0.3, 0), (0.35, 0.7), (0.68, 1))]))
        // K
        s.append((13, [line((0, 0), (0, 1)), line((0.55, 0), (0.02, 0.55), (0.55, 1))]))
        s.append((13, [line((0, 0), (0, 1)), line((0.55, 0), (0.02, 0.55)), line((0.18, 0.42), (0.55, 1))]))
        return s
    }()

    static let templates: [Template] = shapes.map { Template(value: $0.0, points: normalize($0.1)) }

    /// Egne eksempler ("Lær min håndskrift"): tegnet af brugeren, gemt som strøg
    struct Sample: Codable, Equatable {
        var v: Int
        var s: [[P2]]
    }

    static func templates(user: [Sample]) -> [Template] {
        templates + user.map { Template(value: $0.v, points: normalize($0.s)) }
    }

    static func name(_ v: Int) -> String { ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"][v - 1] }
}

/// Tegnepaddens forløb: kulør-swipe → værdi → kort. Ren logik (tidspunkter gives udefra).
struct SketchInput {
    enum Phase: Equatable { case suit, value(String) }

    private(set) var phase: Phase = .suit
    private(set) var strokes: [[P2]] = []
    private var lastAt = 0.0
    /// Mindste længde (pt) og retlinethed for et kulør-swipe
    var minSwipe = 70.0
    /// Ingen værdi inden for så mange sekunder efter kulør-swipet: forfra
    var timeout = 8.0

    /// Kuløren for et lige strøg (op ♥, venstre ♣, højre ♠, ned ♦), ellers nil
    static func suit(_ stroke: [P2], minLength: Double = 70) -> String? {
        guard let a = stroke.first, let b = stroke.last, stroke.count > 1 else { return nil }
        let d = b - a
        guard d.length >= minLength else { return nil }
        var path = 0.0
        for i in 1..<stroke.count { path += (stroke[i] - stroke[i - 1]).length }
        guard d.length >= 0.8 * path else { return nil }
        if abs(d.x) > abs(d.y) { return d.x < 0 ? "C" : "S" }
        return d.y < 0 ? "H" : "D"
    }

    /// Et strøg er tegnet. Giver kuløren, når den lige er valgt.
    @discardableResult
    mutating func add(_ stroke: [P2], at t: Double) -> String? {
        if case .value = phase, t - lastAt > timeout, strokes.isEmpty { phase = .suit }
        lastAt = t
        switch phase {
        case .suit:
            guard let s = Self.suit(stroke, minLength: minSwipe) else { return nil }
            phase = .value(s)
            strokes = []
            return s
        case .value:
            strokes.append(stroke)
            return nil
        }
    }

    /// Pause efter tegningen: værdien genkendes, og kortet (fx "QH") gives. Padden er klar til et nyt kort.
    mutating func finish(templates: [Glyphs.Template] = Glyphs.templates) -> String? {
        guard case .value(let s) = phase, !strokes.isEmpty else { return nil }
        let r = Glyphs.recognize(strokes, templates: templates)
        phase = .suit
        strokes = []
        guard let r else { return nil }
        return Glyphs.name(r.value) + s
    }

    /// Venter på en værdi (der er swipet en kulør, men ikke tegnet færdigt)
    var waitingForValue: Bool { if case .value = phase { return true } else { return false } }

    mutating func reset() { phase = .suit; strokes = [] }
}
