// Billedet med kortet: hvilket foto det er, hvor kortet sidder, og hvilket kort der vises nu / næste gang.
// Det nye kort er et lille lag oven på fotoet (Compositor), så et skift er øjeblikkeligt.
import Photos
import SwiftUI
import UIKit

@MainActor @Observable
final class Trick {
    enum Status: Equatable { case none, loading, found, guessed, failed }

    var status: Status = .none
    var assetID: String?
    /// Feltets src i biblioteket (ægte foto nr. k = -k-1)
    var src: Int32?
    /// Fotoet (op til 3.000 px, vender rigtigt)
    var base: CGImage?
    var aspect: CGFloat = 1
    /// Kortets hjørner (fundet eller justeret), uden udvidelse
    var quad: Quad?
    var current: Card?
    var next: Card?
    /// Kortet der vises nu (nil = originalen)
    var overlay: Overlay?
    /// Næste kort, færdigt tegnet (ligger skjult ovenpå og kommer frem ved gnid)
    private(set) var nextOverlay: Overlay?
    /// Hvor meget af kortet fingre o.l. dækker (0…1), og om det gamle kort er en bagside
    var fingerShare = 0.0
    var oldIsBack = false
    var rev = 0                     // tælles op, når miniaturerne skal hentes igen

    @ObservationIgnored private var nextFor: Card?
    @ObservationIgnored private var comp: Compositor?
    @ObservationIgnored private var job = 0          // forberedelse af et foto
    @ObservationIgnored private var renderJob = 0    // tegning af det viste kort
    @ObservationIgnored private var baseSmall: CGImage?
    @ObservationIgnored private var baseBig: CGImage?

    var ready: Bool { comp != nil && (status == .found || status == .guessed) }

    // MARK: Forbered

    func prepare(asset: PHAsset, src: Int32, s: Settings) async {
        job += 1
        let myJob = job
        assetID = asset.localIdentifier
        self.src = src
        status = .loading
        current = nil
        next = nil
        overlay = nil
        nextOverlay = nil
        comp = nil
        quad = nil
        TrickThumbs.shared.set(src: nil, small: nil, big: nil)
        rev += 1

        guard let img = await RealPhotos.shared.image(asset, px: 3000, quality: true, fit: true) else {
            if myJob == job { status = .failed }
            return
        }
        let manual = Self.savedQuad(asset.localIdentifier)
        let c = await Task.detached(priority: .userInitiated) { Compositor(image: img, manualQuad: manual) }.value
        guard myJob == job else { return }
        base = c.baseCG
        aspect = CGFloat(img.width) / CGFloat(max(1, img.height))
        baseSmall = Compositor.compose(base: img, overlay: nil, maxPx: 220)
        baseBig = Compositor.compose(base: img, overlay: nil, maxPx: 640)
        comp = c
        quad = c.quad
        fingerShare = c.fingerShare
        oldIsBack = c.oldCardIsBack
        status = c.found ? .found : .guessed
        if s.haptics { UINotificationFeedbackGenerator().notificationOccurred(c.found ? .success : .warning) }
    }

    /// Glem billedet helt (fx når adgang til fotos mangler)
    func clear() {
        job += 1
        status = .none
        assetID = nil
        src = nil
        base = nil
        comp = nil
        quad = nil
        current = nil
        next = nil
        overlay = nil
        nextOverlay = nil
        TrickThumbs.shared.set(src: nil, small: nil, big: nil)
        rev += 1
    }

    // MARK: Kort

    /// Vis dette kort nu (nil = originalen)
    func setCurrent(_ card: Card?, s: Settings) {
        current = card
        guard let card, let comp else {
            overlay = nil
            updateThumbs()
            return
        }
        renderJob += 1
        let myJob = renderJob
        Task {
            let o = await Task.detached(priority: .userInitiated) { comp.overlay(card.code, s: s) }.value
            guard myJob == renderJob, current == card else { return }
            overlay = o
            updateThumbs()
        }
    }

    /// Næste kort: laves færdigt nu, så skiftet (gnid / lydstyrke) er øjeblikkeligt
    func setNext(_ card: Card?, s: Settings) {
        next = card
        nextOverlay = nil
        nextFor = nil
        guard let card, let comp else { return }
        Task {
            let o = await Task.detached(priority: .userInitiated) { comp.overlay(card.code, s: s) }.value
            guard next == card else { return }
            nextOverlay = o
            nextFor = card
        }
    }

    /// Skift til næste kort. false = intet næste kort.
    @discardableResult
    func commitNext(s: Settings) -> Bool {
        guard let n = next else { return false }
        if let o = nextOverlay, nextFor == n {
            renderJob += 1
            overlay = o
            current = n
            next = nil
            nextOverlay = nil
            updateThumbs()
        } else {
            next = nil
            setCurrent(n, s: s)
        }
        return true
    }

    /// Panik / nulstil: originalen igen
    func reset() {
        renderJob += 1
        current = nil
        next = nil
        overlay = nil
        nextOverlay = nil
        updateThumbs()
    }

    /// Tegn kortet igen efter ændrede indstillinger
    func rerender(s: Settings) {
        let c = current, n = next
        setCurrent(c, s: s)
        if n != nil { setNext(n, s: s) }
    }

    // MARK: Hjørner

    func setQuad(_ q: Quad, s: Settings) {
        guard let comp, let id = assetID else { return }
        quad = q
        status = .found
        Self.saveQuad(q, for: id)
        let myJob = job
        Task {
            await Task.detached(priority: .userInitiated) { comp.setQuad(q) }.value
            guard myJob == job else { return }
            fingerShare = comp.fingerShare
            oldIsBack = comp.oldCardIsBack
            rerender(s: s)
        }
    }

    func forgetManualQuad() {
        if let id = assetID { UserDefaults.standard.removeObject(forKey: "rephoto.quad." + id) }
    }

    private static func savedQuad(_ id: String) -> Quad? {
        guard let d = UserDefaults.standard.data(forKey: "rephoto.quad." + id) else { return nil }
        return try? JSONDecoder().decode(Quad.self, from: d)
    }

    private static func saveQuad(_ q: Quad, for id: String) {
        if let d = try? JSONEncoder().encode(q) { UserDefaults.standard.set(d, forKey: "rephoto.quad." + id) }
    }

    // MARK: Miniaturer og gem

    private func updateThumbs() {
        guard let src else { return }
        if overlay == nil {
            TrickThumbs.shared.set(src: nil, small: nil, big: nil)
        } else if let bs = baseSmall, let bb = baseBig {
            TrickThumbs.shared.set(src: src, small: Compositor.compose(base: bs, overlay: overlay, maxPx: 220),
                                   big: Compositor.compose(base: bb, overlay: overlay, maxPx: 640))
        }
        rev += 1
    }

    /// Fotoet med kortet i fuld størrelse (op til 3.000 px)
    func composite() -> CGImage? {
        guard let base else { return nil }
        return Compositor.compose(base: base, overlay: overlay, maxPx: 3000)
    }

    func fingerPreview() async -> CGImage? {
        guard let comp else { return nil }
        return await Task.detached { comp.fingerPreview() }.value
    }
}
