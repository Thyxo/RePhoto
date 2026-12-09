// Perspektiv mellem to firkanter (3×3-matrix). Bruges til at rette kortet op og lægge det nye kort tilbage.
import Foundation

struct Homography {
    var m: [Double]   // 9 tal, række for række

    /// Den matrix der sender s[i] over i d[i] (fire punkter hver)
    static func map(_ s: [P2], _ d: [P2]) -> Homography? {
        guard s.count == 4, d.count == 4 else { return nil }
        // 8 ligninger i h0…h7 (h8 = 1)
        var a = [[Double]](repeating: [Double](repeating: 0, count: 9), count: 8)
        for i in 0..<4 {
            let (x, y, u, v) = (s[i].x, s[i].y, d[i].x, d[i].y)
            a[2 * i] = [x, y, 1, 0, 0, 0, -u * x, -u * y, u]
            a[2 * i + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y, v]
        }
        // Gauss-elimination med pivotering
        for c in 0..<8 {
            var p = c
            for r in c..<8 where abs(a[r][c]) > abs(a[p][c]) { p = r }
            guard abs(a[p][c]) > 1e-12 else { return nil }
            a.swapAt(c, p)
            for r in 0..<8 where r != c {
                let f = a[r][c] / a[c][c]
                if f == 0 { continue }
                for k in c..<9 { a[r][k] -= f * a[c][k] }
            }
        }
        var h = (0..<8).map { a[$0][8] / a[$0][$0] }
        h.append(1)
        return Homography(m: h)
    }

    func apply(_ p: P2) -> P2 {
        let w = m[6] * p.x + m[7] * p.y + m[8]
        return P2((m[0] * p.x + m[1] * p.y + m[2]) / w, (m[3] * p.x + m[4] * p.y + m[5]) / w)
    }

    var inverse: Homography? {
        let a = m
        let c0 = a[4] * a[8] - a[5] * a[7], c1 = a[5] * a[6] - a[3] * a[8], c2 = a[3] * a[7] - a[4] * a[6]
        let det = a[0] * c0 + a[1] * c1 + a[2] * c2
        guard abs(det) > 1e-15 else { return nil }
        let i = [c0, a[2] * a[7] - a[1] * a[8], a[1] * a[5] - a[2] * a[4],
                 c1, a[0] * a[8] - a[2] * a[6], a[2] * a[3] - a[0] * a[5],
                 c2, a[1] * a[6] - a[0] * a[7], a[0] * a[4] - a[1] * a[3]]
        return Homography(m: i.map { $0 / det })
    }
}
