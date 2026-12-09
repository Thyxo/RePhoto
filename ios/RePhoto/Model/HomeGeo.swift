// Falsk hjemmeskærm (port af fakehome.js fra Notes-app / Stopwatch+): geometrien af tre screenshots af din
// egen hjemmeskærm, kort-input via swipes, analysen af screenshots og import af opsætningen fra webapps.
// Ren Swift (testes på Linux). Visningen er Views/FakeHomeView.swift.
//
// Kort-input (som Stopwatch+, de 4 nederste ikonrækker):
//   side 1 → 2: værdien. Kolonne 2-4 = 1-12 (3 pr. række, oppefra), det tomme felt under ikonerne = K.
//   side 2 → 3: kuløren. Hele rækken: 4. nederste = ♣, 3. = ♥, 2. = ♠, nederste = ♦ (CHSD).
// Feltet, hvor et swipe STARTER, tæller, når swipet ender på næste side; det sidste swipe tæller.
import Foundation

struct HomeGeo: Codable, Equatable {
    var W: Double, H: Double          // screenshot-pixels
    var bg: String                    // "#rrggbb"
    var pagesTop: Double, pagesH: Double
    var dotsTop: Double, dotsH: Double
    var dockTop: Double?, dockH: Double?
    var icon: Double                  // ikonets størrelse
    var cols: [Double]                // ikonernes venstre kant (4)
    var rows: [Double]                // ikonernes øverste kant
    var occupied: [[String]]          // [side][række] = "1101" (felter med et ikon)
    var notes: Target?                // app-ikonet der åbner appen (side 3)

    struct Target: Codable, Equatable { var page: Int, row: Int, col: Int }

    struct Cell: Equatable { var row: Int, col: Int, blank = false }

    /// Feltet under et punkt (screenshot-pixels). `blank` = det tomme felt under ikonerne (til K)
    func cellAt(_ x: Double, _ y: Double) -> Cell? {
        guard rows.count >= 2, cols.count >= 2 else { return nil }
        let last = rows.count - 1
        let blankTop = rows[last] + icon + 10
        let blankBottom = dotsTop - 5
        if y >= blankTop && y <= blankBottom { return Cell(row: -1, col: -1, blank: true) }
        let rowHalf = (rows[1] - rows[0]) / 2, colHalf = (cols[1] - cols[0]) / 2
        guard let row = rows.firstIndex(where: { abs(y - ($0 + icon / 2)) <= rowHalf }) else { return nil }
        let col = cols.firstIndex(where: { abs(x - ($0 + icon / 2)) <= colHalf }) ?? -1
        return Cell(row: row, col: col)
    }

    /// Ikon-feltet under et punkt (som fakehome.js: kun rigtige felter, ikke det tomme)
    func iconCellAt(_ x: Double, _ y: Double) -> Cell? {
        guard let c = cellAt(x, y), !c.blank, c.col >= 0 else { return nil }
        return c
    }

    func hasIcon(page: Int, _ c: Cell) -> Bool {
        guard page < occupied.count, c.row >= 0, c.row < occupied[page].count else { return false }
        let s = Array(occupied[page][c.row])
        return c.col >= 0 && c.col < s.count && s[c.col] == "1"
    }

    /// Værdi 1-13 for et felt på side 1
    func valueAt(_ c: Cell?) -> Int? {
        guard let c else { return nil }
        if c.blank { return 13 }
        let r = c.row - (rows.count - 4)
        guard r >= 0, r <= 3, c.col >= 1, c.col <= 3 else { return nil }
        return r * 3 + c.col
    }

    /// Kulør for et felt på side 2 (hele rækken)
    func suitAt(_ c: Cell?) -> String? {
        guard let c, !c.blank else { return nil }
        let r = c.row - (rows.count - 4)
        return r >= 0 && r <= 3 ? ["C", "H", "S", "D"][r] : nil
    }

    /// Værdi + kulør → kortkode ("7H"). Mangler en del, tages den fra `fallback`. nil hvis intet er swipet.
    static func card(value: Int?, suit: String?, fallback: String?) -> String? {
        guard value != nil || suit != nil else { return nil }
        let fb = fallback ?? "AS"
        let names = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]
        let v = value.map { names[$0 - 1] } ?? String(fb.dropLast())
        let s = suit ?? String(fb.suffix(1))
        return v + s
    }

    /// Hvilke felter har et ikon på en side (hele skærmbilledet, W × H): midten af feltet afviger fra baggrunden
    func occupancy(_ img: RGBA8) -> [String] {
        let (r, g, b) = bgRGB
        let bg = [r * 255, g * 255, b * 255]
        let sx = Double(img.w) / W, sy = Double(img.h) / H
        return rows.map { top in
            String(cols.map { left -> Character in
                var hit = 0, n = 0
                let step = max(1.0, icon / 24)
                var y = top + icon * 0.2
                while y < top + icon * 0.8 {
                    var x = left + icon * 0.2
                    while x < left + icon * 0.8 {
                        let px = min(img.w - 1, max(0, Int(x * sx))), py = min(img.h - 1, max(0, Int(y * sy)))
                        let k = (py * img.w + px) * 4
                        n += 1
                        if (0..<3).contains(where: { abs(Double(img.px[k + $0]) - bg[$0]) > 22 }) { hit += 1 }
                        x += step
                    }
                    y += step
                }
                return n > 0 && hit * 10 > n * 3 ? "1" : "0"
            })
        }
    }

    /// Byt to sider (geometrien er ens; felterne og Fotos-ikonet følger med)
    mutating func swapPages(_ a: Int, _ b: Int) {
        guard a != b, a >= 0, b >= 0, a < 3, b < 3 else { return }
        if occupied.count == 3 { occupied.swapAt(a, b) }
        if let n = notes, n.page == a || n.page == b { notes = nil }
    }

    var bgRGB: (Double, Double, Double) {
        let hex = bg.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard hex.count == 6, let v = Int(hex, radix: 16) else { return (0, 0, 0) }
        return (Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255)
    }
}

// MARK: - Opsætning fra webapps ("Del til andre apps": hjemmeskaerm.json)

enum HomeSetupFile {
    struct Parsed {
        var geo: HomeGeo
        var pages: [Data]     // ikon-strimlen pr. side (pagesTop … pagesTop + pagesH)
        var bottoms: [Data]   // prikkerne og docken pr. side (dotsTop … H)
        var icon: Data        // app-ikonet i filen (en anden app; vælges igen)
    }

    enum Failure: Error, CustomStringConvertible {
        case notSetup, badImage
        var description: String {
            switch self {
            case .notSetup: return "Det er ikke en hjemmeskærm-fil"
            case .badImage: return "Ugyldig fil"
            }
        }
    }

    static func parse(_ data: Data) throws -> Parsed {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["type"] as? String == "fakehome-setup",
              let g = obj["geo"], let files = obj["files"] as? [String: Any],
              let pages = files["pages"] as? [String], let bottoms = files["bottoms"] as? [String],
              pages.count == 3, bottoms.count == 3 else { throw Failure.notSetup }
        let geoData = try JSONSerialization.data(withJSONObject: g)
        let geo = try JSONDecoder().decode(HomeGeo.self, from: geoData)
        func decode(_ s: String) throws -> Data {
            guard let comma = s.firstIndex(of: ","), s.hasPrefix("data:"),
                  let d = Data(base64Encoded: String(s[s.index(after: comma)...]), options: .ignoreUnknownCharacters) else { throw Failure.badImage }
            return d
        }
        let icon = try (files["noter"] as? String).map(decode) ?? Data()
        return Parsed(geo: geo, pages: try pages.map(decode), bottoms: try bottoms.map(decode), icon: icon)
    }

    /// Til eksport (samme format som webapps)
    static func make(geo: HomeGeo, pages: [Data], bottoms: [Data], icon: Data) throws -> Data {
        let geoObj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(geo))
        func url(_ d: Data) -> String { "data:image/png;base64," + d.base64EncodedString() }
        let obj: [String: Any] = ["type": "fakehome-setup", "version": 1, "geo": geoObj,
                                  "files": ["pages": pages.map(url), "bottoms": bottoms.map(url), "noter": url(icon)]]
        return try JSONSerialization.data(withJSONObject: obj)
    }
}

// MARK: - Analyse af tre screenshots (port af analyzeHomeScreens)

enum HomeAnalyzer {
    struct Failure: Error, CustomStringConvertible { let description: String }

    static let bgTol = 22, diffTol = 48

    /// Tre screenshots (side 1, 2, 3) i fuld størrelse → geometri (screenshot-pixels) og advarsler
    static func analyze(_ imgs: [RGBA8]) throws -> (geo: HomeGeo, warnings: [String]) {
        guard imgs.count == 3 else { throw Failure(description: "Vælg tre screenshots.") }
        let W = imgs[0].w, H = imgs[0].h
        if imgs.contains(where: { $0.w != W || $0.h != H }) {
            throw Failure(description: "De tre screenshots har ikke samme størrelse. Tag dem på samme telefon.")
        }
        if W >= H { throw Failure(description: "Tag screenshots med telefonen på højkant.") }
        let scale = min(1, 600 / Double(W))
        let w = Int((Double(W) * scale).rounded()), h = Int((Double(H) * scale).rounded())
        let pages = imgs.map { downscale($0, w, h) }
        var warnings: [String] = []

        // 1. baggrundsfarven = den klart hyppigste farve
        var counts: [Int: Int] = [:]
        for d in pages { var i = 0; while i < d.count { counts[key(d, i), default: 0] += 1; i += 8 } }
        let topKey = counts.max { $0.value < $1.value }!.key
        var sum = [0.0, 0.0, 0.0], n = 0.0
        for d in pages {
            var i = 0
            while i < d.count {
                if key(d, i) == topKey { sum[0] += Double(d[i]); sum[1] += Double(d[i + 1]); sum[2] += Double(d[i + 2]); n += 1 }
                i += 8
            }
        }
        let bg = sum.map { $0 / n }

        // 2. masker
        let masks: [[Bool]] = pages.map { d in
            (0..<(w * h)).map { p in
                let i = p * 4
                return abs(Double(d[i]) - bg[0]) > Double(bgTol) || abs(Double(d[i + 1]) - bg[1]) > Double(bgTol)
                    || abs(Double(d[i + 2]) - bg[2]) > Double(bgTol)
            }
        }
        var union = [Bool](repeating: false, count: w * h)
        var rowContent = [Int](repeating: 0, count: h), rowVary = rowContent
        var rowMinX = [Int](repeating: w, count: h), rowMaxX = [Int](repeating: -1, count: h)
        for y in 0..<h {
            for x in 0..<w {
                let p = y * w + x
                if masks[0][p] || masks[1][p] || masks[2][p] {
                    union[p] = true
                    rowContent[y] += 1
                    rowMinX[y] = min(rowMinX[y], x); rowMaxX[y] = max(rowMaxX[y], x)
                }
                let i = p * 4
                for c in 0..<3 {
                    let v = [pages[0][i + c], pages[1][i + c], pages[2][i + c]]
                    if Int(v.max()!) - Int(v.min()!) > diffTol { rowVary[y] += 1; break }
                }
            }
        }
        // ensfarvet? kanterne midt på skærmen må kun være baggrund
        var edge = 0, edgeHits = 0
        for y in Int((Double(h) * 0.12).rounded())..<Int(Double(h) * 0.78) {
            for x in [1, 3, 5, w - 2, w - 4, w - 6] { edge += 1; if union[y * w + x] { edgeHits += 1 } }
        }
        if Double(edgeHits) / Double(max(1, edge)) > 0.03 {
            throw Failure(description: "Baggrunden ser ikke ensfarvet ud. Brug et helt ensfarvet baggrundsbillede (uden farveovergang) og tag screenshots igen.")
        }
        if (0.2126 * bg[0] + 0.7152 * bg[1] + 0.0722 * bg[2]) / 255 > 0.45 {
            warnings.append("Farven er lys. Statuslinjen har hvid tekst, så en mørk farve ser mest ægte ud.")
        }

        // 3. vandrette bånd med indhold
        struct Band { var a: Int, b: Int, content = 0, vary = 0, minX: Int, maxX: Int }
        var bands: [Band] = []
        for y in 0..<h where rowContent[y] >= 2 {
            if let last = bands.last, y - last.b <= 1 { bands[bands.count - 1].b = y + 1 }
            else { bands.append(Band(a: y, b: y + 1, minX: w, maxX: -1)) }
            let k = bands.count - 1
            bands[k].content += rowContent[y]; bands[k].vary += rowVary[y]
            bands[k].minX = min(bands[k].minX, rowMinX[y]); bands[k].maxX = max(bands[k].maxX, rowMaxX[y])
        }
        // statuslinjen: lave bånd helt i toppen
        var y0 = 0
        for b in bands {
            if Double(b.a) > 0.08 * Double(h) || Double(b.b - b.a) >= 0.05 * Double(h) { break }
            y0 = b.b
        }
        y0 = min(h - 1, y0 + 1)
        // bunden: spring docken over; første bånd nedefra, der ændrer sig
        var y1: Int?
        var i = bands.count - 1
        while i >= 0 {
            let b = bands[i]
            if b.a < y0 { break }
            if Double(b.vary) <= Double(b.content) * 0.08 { i -= 1; continue }
            if Double(b.b - b.a) < 0.025 * Double(h) && looksLikeDots(union, w, b.a, b.b, b.minX, b.maxX) {
                if i > 0, bands[i - 1].b > y0 { y1 = (bands[i - 1].b + b.a) / 2 } else { y1 = b.a - 2 }
            } else {
                y1 = i + 1 < bands.count ? (b.b + bands[i + 1].a) / 2 : min(h, b.b + 2)
            }
            break
        }
        guard let y1, Double(y1 - y0) >= Double(h) * 0.3 else {
            throw Failure(description: "Kunne ikke finde ikonerne. Er det tre forskellige sider af hjemmeskærmen?")
        }

        // 4. ikoner → gitter
        let icons = masks.map { findIcons($0, w, y0, y1, Double(w) * 0.1, Double(w) * 0.3) }
        let all = icons.flatMap { $0 }
        guard all.count >= 4 else { throw Failure(description: "Fandt for få app-ikoner. Har siderne apps (ikke kun widgets)?") }
        let size = all.map(\.size).sorted()[all.count / 2]
        let good = all.filter { abs($0.size - size) <= size * 0.15 }
        // kolonner: altid 4, symmetrisk om midten
        let colGroups = cluster(good.map { $0.x - Double(w) / 2 }, size / 3)
        var bestD = size * 1.02, bestErr = Double.infinity
        var d = size * 1.02
        while d <= size * 2 {
            if 1.5 * d + size / 2 > Double(w) / 2 { break }
            var err = 0.0
            for g in colGroups {
                let k = max(0, min(3, (g.at / d + 1.5).rounded()))
                err += Double(g.n) * pow(g.at - (k - 1.5) * d, 2)
            }
            if err < bestErr - 1e-6 { bestErr = err; bestD = d }
            d += 0.25
        }
        // rækker: fast afstand
        let rowGroups = cluster(good.map(\.y), size / 3)
        var bestP = size * 1.24, bestRowErr = Double.infinity
        var p = size * 1.02
        while p <= size * 2.2 {
            let first = rowGroups[0].at
            var err = 0.0
            for g in rowGroups { let k = ((g.at - first) / p).rounded(); err += Double(g.n) * pow(g.at - first - k * p, 2) }
            if err < bestRowErr - 1e-6 { bestRowErr = err; bestP = p }
            p += 0.25
        }
        let rowStep = rowGroups.count > 1 ? bestP : size * 1.24
        let firstGroup = rowGroups[0].at
        var offset = 0.0, weight = 0.0
        for g in rowGroups {
            let k = ((g.at - firstGroup) / rowStep).rounded()
            offset += Double(g.n) * (g.at - k * rowStep); weight += Double(g.n)
        }
        var firstCenter = offset / weight
        while firstCenter - rowStep - size / 2 >= Double(y0) { firstCenter -= rowStep }
        var rowCenters: [Double] = []
        var c = firstCenter
        while c + size / 2 <= Double(y1 + 1) { rowCenters.append(c); c += rowStep }
        guard rowCenters.count >= 4 else { throw Failure(description: "Fandt for få ikonrækker til kortet (der skal være mindst 4).") }
        let colCenters = (0..<4).map { Double(w) / 2 + (Double($0) - 1.5) * bestD }
        let occupied = (0..<3).map { page in
            rowCenters.map { cy in
                String(colCenters.map { cx in
                    icons[page].contains { abs($0.x - cx) < size * 0.3 && abs($0.y - cy) < size * 0.3 } ? "1" : "0"
                }.joined())
            }
        }
        let k = 1 / scale
        let geo = HomeGeo(W: Double(W), H: Double(H),
                          bg: String(format: "#%02x%02x%02x", Int(bg[0].rounded()), Int(bg[1].rounded()), Int(bg[2].rounded())),
                          pagesTop: (Double(y0) * k).rounded(), pagesH: (Double(y1 - y0) * k).rounded(),
                          dotsTop: (Double(y1) * k).rounded(), dotsH: Double(H) - (Double(y1) * k).rounded(),
                          dockTop: nil, dockH: nil, icon: (size * k).rounded(),
                          cols: colCenters.map { (($0 - size / 2) * k).rounded() },
                          rows: rowCenters.map { (($0 - size / 2) * k).rounded() },
                          occupied: occupied, notes: nil)
        return (geo, warnings)
    }

    private static func key(_ d: [UInt8], _ i: Int) -> Int {
        (Int(d[i] >> 3) << 10) | (Int(d[i + 1] >> 3) << 5) | Int(d[i + 2] >> 3)
    }

    /// Gennemsnit af områder (som et lærred der skalerer ned)
    static func downscale(_ img: RGBA8, _ w: Int, _ h: Int) -> [UInt8] {
        if img.w == w && img.h == h { return img.px }
        var out = [UInt8](repeating: 0, count: w * h * 4)
        let sx = Double(img.w) / Double(w), sy = Double(img.h) / Double(h)
        for y in 0..<h {
            let ya = Int(Double(y) * sy), yb = max(ya + 1, min(img.h, Int(Double(y + 1) * sy)))
            for x in 0..<w {
                let xa = Int(Double(x) * sx), xb = max(xa + 1, min(img.w, Int(Double(x + 1) * sx)))
                var s = [0, 0, 0, 0], n = 0
                for yy in ya..<yb { for xx in xa..<xb {
                    let k = (yy * img.w + xx) * 4
                    s[0] += Int(img.px[k]); s[1] += Int(img.px[k + 1]); s[2] += Int(img.px[k + 2]); s[3] += Int(img.px[k + 3]); n += 1
                } }
                let o = (y * w + x) * 4
                for c in 0..<4 { out[o + c] = UInt8((s[c] + n / 2) / n) }
            }
        }
        return out
    }

    static func cluster(_ values: [Double], _ tol: Double) -> [(at: Double, n: Int)] {
        var groups: [(sum: Double, n: Int, max: Double)] = []
        for v in values.sorted() {
            if let last = groups.last, v - last.max <= tol {
                groups[groups.count - 1].sum += v; groups[groups.count - 1].n += 1; groups[groups.count - 1].max = v
            } else { groups.append((v, 1, v)) }
        }
        return groups.map { ($0.sum / Double($0.n), $0.n) }
    }

    static func findIcons(_ mask: [Bool], _ w: Int, _ y0: Int, _ y1: Int, _ minSize: Double, _ maxSize: Double) -> [(x: Double, y: Double, size: Double)] {
        var seen = [Bool](repeating: false, count: mask.count)
        var found: [(x: Double, y: Double, size: Double)] = []
        var stack: [Int] = []
        for y in y0..<y1 {
            for x in 0..<w {
                let s0 = y * w + x
                if seen[s0] || !mask[s0] { continue }
                stack = [s0]; seen[s0] = true
                var minX = x, maxX = x, minY = y, maxY = y, count = 0
                while let p = stack.popLast() {
                    let px = p % w, py = p / w
                    count += 1
                    minX = min(minX, px); maxX = max(maxX, px); minY = min(minY, py); maxY = max(maxY, py)
                    for (q, ok) in [(p - 1, px > 0), (p + 1, px < w - 1), (p - w, py > y0), (p + w, py < y1 - 1)] where ok && !seen[q] && mask[q] {
                        seen[q] = true; stack.append(q)
                    }
                }
                let bw = Double(maxX - minX + 1), bh = Double(maxY - minY + 1)
                let ratio = bw / bh
                if bw >= minSize && bw <= maxSize && ratio > 0.8 && ratio < 1.25 && Double(count) > bw * bh * 0.1 {
                    found.append((Double(minX + maxX + 1) / 2, Double(minY + maxY + 1) / 2, (bw + bh) / 2))
                }
            }
        }
        return found
    }

    /// Er et smalt bånd sidens prikker? (lige store, runde, samme afstand, midt på skærmen)
    static func looksLikeDots(_ mask: [Bool], _ w: Int, _ a: Int, _ b: Int, _ minX: Int, _ maxX: Int) -> Bool {
        let height = Double(b - a)
        let center = Double(minX + maxX) / 2
        if abs(center - Double(w) / 2) > 0.04 * Double(w) || Double(maxX - minX) > 0.3 * Double(w) { return false }
        var columns = [Bool](repeating: false, count: w + 1)
        for y in a..<b { for x in minX...maxX where mask[y * w + x] { columns[x] = true } }
        var segs: [(start: Int, end: Int)] = []
        var start: Int?
        for x in minX...(maxX + 1) {
            if columns[x] && start == nil { start = x }
            if !columns[x], let s = start { segs.append((s, x)); start = nil }
        }
        guard segs.count >= 2 else { return false }
        let widths = segs.map { Double($0.end - $0.start) }
        let median = widths.sorted()[widths.count / 2]
        if widths.contains(where: { abs($0 - median) > max(2, median * 0.4) }) { return false }
        if median < height * 0.5 || median > height * 2 { return false }
        let centers = segs.map { Double($0.start + $0.end) / 2 }
        let gaps = zip(centers.dropFirst(), centers).map { $0 - $1 }
        let gap = gaps.sorted()[gaps.count / 2]
        return gaps.allSatisfy { abs($0 - gap) <= max(2, gap * 0.2) }
    }
}
