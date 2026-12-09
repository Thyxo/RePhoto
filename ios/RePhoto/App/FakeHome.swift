// Falsk hjemmeskærm: din egen hjemmeskærm (tre screenshots) vises, mens tilskueren "leder efter Fotos".
// Dine swipes vælger kortet (Model/HomeGeo.swift), og et tryk på Fotos-ikonet åbner appen ud af ikonet,
// med kortet allerede på fotoet. Opsætningen gemmes i Application Support/FakeHome.
import SwiftUI
import UIKit

@MainActor @Observable
final class FakeHome {
    private(set) var geo: HomeGeo?
    private(set) var pages: [UIImage] = []
    private(set) var bottoms: [UIImage] = []
    private(set) var icon: UIImage?
    /// Hjemmeskærmen vises
    var performing = false
    /// Appen vokser ud af ikonet (0 → 1)
    var launching = false
    var launchP: CGFloat = 1
    var iconRect: CGRect = .zero

    var ready: Bool { geo?.notes != nil && pages.count == 3 && bottoms.count == 3 }

    nonisolated private static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("FakeHome", isDirectory: true)
    }

    init() { load() }

    // MARK: Lager

    struct Stored {
        var geo: HomeGeo
        var pages: [Data]
        var bottoms: [Data]
        var icon: Data
    }

    func load() {
        guard let s = Self.read() else { geo = nil; pages = []; bottoms = []; icon = nil; return }
        geo = s.geo
        pages = s.pages.compactMap { UIImage(data: $0) }
        bottoms = s.bottoms.compactMap { UIImage(data: $0) }
        icon = UIImage(data: s.icon)
    }

    nonisolated static func read() -> Stored? {
        let d = dir
        guard let gd = try? Data(contentsOf: d.appendingPathComponent("geo.json")),
              let geo = try? JSONDecoder().decode(HomeGeo.self, from: gd) else { return nil }
        let pages = (0..<3).compactMap { try? Data(contentsOf: d.appendingPathComponent("page\($0)")) }
        let bottoms = (0..<3).compactMap { try? Data(contentsOf: d.appendingPathComponent("bottom\($0)")) }
        let icon = (try? Data(contentsOf: d.appendingPathComponent("icon"))) ?? Data()
        guard pages.count == 3, bottoms.count == 3 else { return nil }
        return Stored(geo: geo, pages: pages, bottoms: bottoms, icon: icon)
    }

    func save(_ s: Stored) throws {
        let d = Self.dir
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try JSONEncoder().encode(s.geo).write(to: d.appendingPathComponent("geo.json"))
        for i in 0..<3 {
            try s.pages[i].write(to: d.appendingPathComponent("page\(i)"))
            try s.bottoms[i].write(to: d.appendingPathComponent("bottom\(i)"))
        }
        try s.icon.write(to: d.appendingPathComponent("icon"))
        load()
    }

    func remove() {
        try? FileManager.default.removeItem(at: Self.dir)
        performing = false
        load()
    }

    /// Opsætningen som fil (samme format som webapps: Del til andre apps / Importér)
    func exportFile() -> URL? {
        guard let s = Self.read(), let data = try? HomeSetupFile.make(geo: s.geo, pages: s.pages, bottoms: s.bottoms, icon: s.icon) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hjemmeskaerm.json")
        try? data.write(to: url)
        return url
    }

    // MARK: Vis og åbn

    func perform() {
        guard ready else { return }
        launching = false
        launchP = 1
        performing = true
    }

    func exit() {
        performing = false
        launching = false
        launchP = 1
    }

    /// Fotos-ikonet er trykket: appen vokser ud af ikonet (ligesom iOS)
    func launch(from rect: CGRect) {
        iconRect = rect
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            launchP = 0
            launching = true
        }
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.2, 0.85, 0.25, 1, duration: 0.52)) { self.launchP = 1 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.56) {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                self.performing = false
                self.launching = false
                self.launchP = 1
            }
        }
    }

    // MARK: Opsætning

    /// Hele skærmbilledet af en side (baggrund + ikoner + bund), til at vælge ikonet
    nonisolated static func composite(geo: HomeGeo, page: UIImage, bottom: UIImage) -> UIImage {
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 1
        let size = CGSize(width: geo.W, height: geo.H)
        let (r, g, b) = geo.bgRGB
        return UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            UIColor(red: r, green: g, blue: b, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            page.draw(in: CGRect(x: 0, y: geo.pagesTop, width: geo.W, height: geo.pagesH))
            bottom.draw(in: CGRect(x: 0, y: geo.dotsTop, width: geo.W, height: geo.dotsH))
        }
    }

    /// Billedet i sin pixelstørrelse, retning rettet og skala 1 (så alt måles i screenshot-pixels)
    nonisolated static func normalized(_ img: UIImage) -> UIImage {
        if img.imageOrientation == .up && img.scale == 1 { return img }
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 1
        let size = CGSize(width: (img.size.width * img.scale).rounded(), height: (img.size.height * img.scale).rounded())
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// Et udsnit af et billede som PNG (screenshot-pixels)
    nonisolated static func crop(_ img: UIImage, _ rect: CGRect) -> Data? {
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 1
        let sx = img.size.width * img.scale, sy = img.size.height * img.scale
        return UIGraphicsImageRenderer(size: rect.size, format: f).pngData { _ in
            img.draw(in: CGRect(x: -rect.minX, y: -rect.minY, width: sx, height: sy))
        }
    }
}

// MARK: - Appen vokser ud af ikonet

/// Lægges på hele appen: ved `p` = 0 ligger et kvadrat midt i appen præcis over ikonet (afrundet som et ikon),
/// ved `p` = 1 er appen normal. Samme bevægelse som fakehome.js / iOS.
struct LaunchEffect: ViewModifier, Animatable {
    var p: CGFloat
    let active: Bool
    let icon: CGRect          // ikonet (skærm-koordinater)
    let image: UIImage?
    @State private var frame: CGRect = .zero

    var animatableData: CGFloat {
        get { p }
        set { p = newValue }
    }

    func body(content: Content) -> some View {
        let screen = UIScreen.main.bounds
        let f = frame
        let q = active ? p : 1
        let side = screen.width
        let sq = CGRect(x: 0, y: (screen.height - side) / 2, width: side, height: side)
        let s = max(0.01, icon.width / side)
        let k = s + (1 - s) * q
        let tx = (icon.minX - sq.minX * s) * (1 - q), ty = (icon.minY - sq.minY * s) * (1 - q)
        // klip (før flytningen, i appens egne koordinater)
        let top = sq.minY * (1 - q), bottom = sq.maxY + (screen.height - sq.maxY) * q
        let clip = CGRect(x: -f.minX, y: top - f.minY, width: screen.width, height: bottom - top)
        let radius = (icon.width * 0.23 / s) * (1 - q)
        let move = CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: f.minX * k + tx - f.minX, ty: f.minY * k + ty - f.minY)
        content
            // appens plads på skærmen (måles kun i ro, ellers ville flytningen måle sig selv)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if !active { frame = $0 } }
            .overlay(alignment: .topLeading) {
                if active, let image {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: sq.width, height: sq.height)
                        .offset(x: sq.minX - f.minX, y: sq.minY - f.minY)
                        .opacity(Double(max(0, 1 - q / 0.38)))
                        .allowsHitTesting(false)
                }
            }
            .clipShape(ClipRect(rect: active ? clip : CGRect(x: -f.minX - 2000, y: -f.minY - 2000, width: 6000, height: 6000), radius: radius))
            .transformEffect(active ? move : .identity)
    }

    struct ClipRect: Shape {
        var rect: CGRect
        var radius: CGFloat
        func path(in _: CGRect) -> Path { Path(roundedRect: rect, cornerRadius: radius, style: .continuous) }
    }
}
