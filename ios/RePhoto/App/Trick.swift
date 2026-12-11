// Billedet med kortet: hvilket foto det er, hvor kortet sidder, og hvilket kort der vises.
// Kortet huskes (også når appen lukkes) og lægges på det nyeste foto, så snart det er analyseret: vælges kortet,
// før fotoet tages, er det skiftet, når appen åbnes. Det nye kort er et lille lag oven på fotoet (Compositor).
//
// Det, gitteret og fremviseren viser, er `view`: et færdigt sæt (foto + kort), der skiftes på én gang, så et nyt
// foto aldrig vises med det gamle fotos kort. Står fremviseren på billedet, ændres det synlige ikke, før man går
// væk fra det (`setViewing`). Standard (`reveal` = swipe): billedet viser det valgte kort (fake), og swiper man over
// kortet, forsvinder det, og det ægte foto kommer frem. `swipeIn` er omvendt; `ready` viser kortet hele tiden.
import Photos
import SwiftUI
import UIKit

/// Hvad et swipe over kortet gør
enum SwipeKind { case none, reveal, erase }   // intet / kortet kommer frem / kortet forsvinder

/// Det der vises: fotoet og (måske) kortet ovenpå
struct TrickView {
    var src: Int32
    var assetID: String
    var base: CGImage
    var aspect: CGFloat
    var overlay: Overlay?
    var card: Card?
    /// swipe: kortet er skjult og kommer frem (reveal), eller vises og forsvinder (erase)
    var swipe: SwipeKind
    var small: CGImage?
    var big: CGImage?

    /// Det man ser på siden med `src` (tom = fotoet som det er)
    func visible(_ s: Int32) -> String {
        guard s == src, overlay != nil, swipe != .reveal else { return "" }
        return assetID + "|" + (card?.code ?? "?")
    }
}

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
    /// Der er swipet (nulstilles ved nyt foto, kortvalg og panik)
    private(set) var revealed = false
    /// swipe (fake → ægte) | swipeIn (ægte → fake) | ready (fake hele tiden)
    private(set) var mode = "swipe"
    /// Hvor meget af kortet fingre o.l. dækker (0…1), og om det gamle kort er en bagside
    var fingerShare = 0.0
    var oldIsBack = false
    /// Ny metode (beta): det gamle kort, som det blev genkendt (nil = ikke genkendt / klassisk metode)
    var oldCard: Card?
    var rev = 0                     // tælles op, når miniaturerne skal hentes igen
    /// "Prøv igen": hvilket bud på kortet der bruges (0 = det bedste), og hvor mange der er
    private(set) var attempt = 0
    private(set) var alternatives = 0
    @ObservationIgnored private var attemptFor: String?

    /// Det gitteret og fremviseren viser
    private(set) var view: TrickView?
    /// Felter hvis miniature er skiftet (gitteret henter dem igen)
    @ObservationIgnored private(set) var staleSrcs: [Int32] = []
    /// src på siden fremviseren står på (nil = fremviseren er lukket)
    @ObservationIgnored private var viewing: Int32?
    /// Venter på, at fremviseren går væk fra billedet
    @ObservationIgnored private var pending = false

    @ObservationIgnored private var comp: Compositor?
    @ObservationIgnored private var job = 0          // forberedelse af et foto
    @ObservationIgnored private var renderJob = 0    // tegning af det viste kort
    @ObservationIgnored private var baseSmall: CGImage?
    @ObservationIgnored private var baseBig: CGImage?
    /// Fotoet der analyseres lige nu, og dets plads
    @ObservationIgnored private(set) var loadingID: String?
    @ObservationIgnored private var loadingSrc: Int32 = 0

    var ready: Bool { comp != nil && (status == .found || status == .guessed) }
    /// Kortet ligger klar og venter på swipe
    var waitingForSwipe: Bool { mode != "ready" && shown && !revealed }

    // MARK: Forbered

    func prepare(asset: PHAsset, src: Int32, s: Settings) async {
        job += 1
        renderJob += 1
        let myJob = job
        status = .loading
        comp = nil
        loadingID = asset.localIdentifier
        loadingSrc = src

        guard let img = await RealPhotos.shared.image(asset, px: 3000, quality: true, fit: true) else {
            if myJob == job { status = .failed; loadingID = nil }
            return
        }
        let manual = Self.savedQuad(asset.localIdentifier)
        if attemptFor != asset.localIdentifier { attempt = 0; attemptFor = asset.localIdentifier }
        let att = attempt
        let hint = Self.savedHint(asset.localIdentifier)
        // fotoet analyseres og det valgte kort tegnes i ét stræk: intet vises, før begge dele er klar
        let code = current?.code
        let (c, o) = await Task.detached(priority: .userInitiated) { () -> (Compositor, Overlay?) in
            let c = Compositor(image: img, manualQuad: manual, method: s.method, attempt: att, hint: hint)
            return (c, code.flatMap { c.overlay($0, s: s) })
        }.value
        guard myJob == job else { return }
        let small = Compositor.compose(base: img, overlay: nil, maxPx: 220)
        let big = Compositor.compose(base: img, overlay: nil, maxPx: 640)
        renderJob += 1
        loadingID = nil
        assetID = asset.localIdentifier
        self.src = loadingSrc
        base = c.baseCG
        aspect = CGFloat(img.width) / CGFloat(max(1, img.height))
        baseSmall = small
        baseBig = big
        comp = c
        quad = c.quad
        fingerShare = c.fingerShare
        oldIsBack = c.oldCardIsBack
        oldCard = c.matched.flatMap { Card.parse($0.name) }
        status = c.found ? .found : .guessed
        alternatives = c.alternatives
        attempt = c.choice
        overlay = o
        overlayCard = o == nil ? nil : current
        revealed = false
        publish()
        // kortet blev skiftet, mens fotoet blev analyseret
        if current?.code != code { setCurrent(current, s: s) }
    }

    /// Samme foto, men pladsen i biblioteket har flyttet sig
    func moved(to s: Int32) {
        if loadingID != nil { loadingSrc = s; return }
        guard src != s else { return }
        src = s
        publish()
    }

    /// Glem billedet helt (fx når adgang til fotos mangler)
    func clear() {
        job += 1
        loadingID = nil
        renderJob += 1
        status = .none
        assetID = nil
        src = nil
        base = nil
        comp = nil
        quad = nil
        overlay = nil
        overlayCard = nil
        oldCard = nil
        publish()
    }

    // MARK: Kort

    /// Vis dette kort (nil = originalen)
    func setCurrent(_ card: Card?, s: Settings) {
        revealed = false        // et kortvalg gør klar til et nyt swipe
        current = card
        Self.saveCard(card)
        renderJob += 1
        guard let card, let comp else {
            overlay = nil
            overlayCard = nil
            publish()
            return
        }
        let myJob = renderJob
        Task {
            let o = await Task.detached(priority: .userInitiated) { comp.overlay(card.code, s: s) }.value
            guard myJob == renderJob, current == card else { return }
            overlay = o
            overlayCard = o == nil ? nil : card
            publish()
        }
    }

    /// Panik / nulstil: originalen igen
    func reset() {
        renderJob += 1
        current = nil
        Self.saveCard(nil)
        overlay = nil
        overlayCard = nil
        revealed = false
        publish()
    }

    /// Tegn kortet igen efter ændrede indstillinger
    func rerender(s: Settings) {
        setCurrent(current, s: s)
    }

    func setMode(_ m: String) {
        guard m != mode else { return }
        mode = m
        revealed = false
        publish()
    }

    /// Der er swipet i fremviseren (det ses allerede)
    func revealDone() {
        guard !revealed else { return }
        revealed = true
        publish(force: true)
    }

    // MARK: Det der vises

    /// Fremviseren står på siden `s` (nil = lukket). Ventende ændringer vises, når man går væk fra billedet.
    func setViewing(_ s: Int32?) {
        viewing = s
        if pending { publish() }
    }

    private func make() -> TrickView? {
        guard let src, let assetID, let base else { return nil }
        var ov = overlay
        let kind: SwipeKind
        switch mode {
        case "ready": kind = .none
        case "swipeIn": kind = revealed ? .none : .reveal
        default:
            // fake → ægte: efter swipet er det det ægte foto
            kind = revealed ? .none : .erase
            if revealed { ov = nil }
        }
        return TrickView(src: src, assetID: assetID, base: base, aspect: aspect, overlay: ov,
                         card: ov == nil ? nil : overlayCard, swipe: kind, small: baseSmall, big: baseBig)
    }

    /// Vis det nye sæt på én gang. Står fremviseren på billedet, og ville det se anderledes ud, venter det.
    private func publish(force: Bool = false) {
        let next = make()
        if !force, let v = viewing, (view?.visible(v) ?? "") != (next?.visible(v) ?? "") {
            pending = true
            return
        }
        pending = false
        let old = view
        view = next
        updateThumbs(old: old)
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

    /// "Prøv igen": næste bud på kortet ved næste forberedelse af samme foto
    func nextAttempt() {
        if let id = assetID ?? loadingID { attemptFor = id }
        attempt += 1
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

    /// Punktet der blev trykket på i appens kamera (kortet ligger dér), normaliseret i det opretstående foto
    static func savedHint(_ id: String) -> P2? {
        guard let d = UserDefaults.standard.data(forKey: "rephoto.hint." + id) else { return nil }
        return try? JSONDecoder().decode(P2.self, from: d)
    }

    static func saveHint(_ p: P2, for id: String) {
        if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: "rephoto.hint." + id) }
    }

    /// Fotoet er taget med appens kamera
    static func fromCamera(_ id: String) -> Bool {
        Set(UserDefaults.standard.stringArray(forKey: "rephoto.camshots") ?? []).contains(id)
    }

    static func markCamera(_ id: String) {
        var a = UserDefaults.standard.stringArray(forKey: "rephoto.camshots") ?? []
        a.append(id)
        UserDefaults.standard.set(Array(a.suffix(200)), forKey: "rephoto.camshots")
    }

    private static func savedQuad(_ id: String) -> Quad? {
        guard let d = UserDefaults.standard.data(forKey: "rephoto.quad." + id) else { return nil }
        return try? JSONDecoder().decode(Quad.self, from: d)
    }

    private static func saveQuad(_ q: Quad, for id: String) {
        if let d = try? JSONEncoder().encode(q) { UserDefaults.standard.set(d, forKey: "rephoto.quad." + id) }
    }

    // MARK: Miniaturer og gem

    private func updateThumbs(old: TrickView?) {
        let v = view
        if let v, v.overlay != nil, v.swipe != .reveal, let bs = v.small, let bb = v.big {
            TrickThumbs.shared.set(src: v.src, small: Compositor.compose(base: bs, overlay: v.overlay, maxPx: 220),
                                   big: Compositor.compose(base: bb, overlay: v.overlay, maxPx: 640))
        } else {
            TrickThumbs.shared.set(src: nil, small: nil, big: nil)
        }
        staleSrcs = [old?.src, v?.src].compactMap { $0 }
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
