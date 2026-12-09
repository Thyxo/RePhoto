// Billedet med kortet: hvilket foto det er, hvor kortet sidder, og hvilket kort der vises.
// Kortet huskes (også når appen lukkes) og lægges på det nyeste foto, så snart det er analyseret: vælges kortet,
// før fotoet tages, er det skiftet, når appen åbnes. Det nye kort er et lille lag oven på fotoet (Compositor).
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
    /// Det valgte kort (nil = originalen)
    var current: Card? = Trick.savedCard()
    /// Kortet tegnet på fotoet (nil = originalen, eller kortet er ikke tegnet endnu)
    var overlay: Overlay?
    /// Kortet som `overlay` viser
    private(set) var overlayCard: Card?
    /// Det valgte kort er tegnet på fotoet
    var shown: Bool { current != nil && overlay != nil && overlayCard == current }
    /// Hvor meget af kortet fingre o.l. dækker (0…1), og om det gamle kort er en bagside
    var fingerShare = 0.0
    var oldIsBack = false
    var rev = 0                     // tælles op, når miniaturerne skal hentes igen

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
        overlay = nil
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
        // det valgte kort lægges på med det samme
        if current != nil { setCurrent(current, s: s) }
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
        overlay = nil
        TrickThumbs.shared.set(src: nil, small: nil, big: nil)
        rev += 1
    }

    // MARK: Kort

    /// Vis dette kort nu (nil = originalen)
    func setCurrent(_ card: Card?, s: Settings) {
        current = card
        Self.saveCard(card)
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
            overlayCard = o == nil ? nil : card
            updateThumbs()
        }
    }

    /// Panik / nulstil: originalen igen
    func reset() {
        renderJob += 1
        current = nil
        Self.saveCard(nil)
        overlay = nil
        updateThumbs()
    }

    /// Tegn kortet igen efter ændrede indstillinger
    func rerender(s: Settings) {
        setCurrent(current, s: s)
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

    private static func savedCard() -> Card? {
        UserDefaults.standard.string(forKey: "rephoto.card").flatMap { Card.parse($0) }
    }

    private static func saveCard(_ c: Card?) {
        UserDefaults.standard.set(c?.code, forKey: "rephoto.card")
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
