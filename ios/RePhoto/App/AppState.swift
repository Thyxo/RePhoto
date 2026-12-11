// Appens tilstand: biblioteket (hvilket billede står hvor), billedet med kortet, kortlisten og relæet.
import Photos
import SwiftUI
import UIKit

/// Én plads i biblioteket
struct Tile {
    var src: Int32                     // >= 0 puljen, < 0 ægte foto nr. -src-1
    var tint = SIMD3<Float>(0, 0, 0)   // (ikke brugt her; gitteret kan tone felter)
    var alpha: Float = 0
}

@MainActor @Observable
final class AppState {
    var s = Settings.load() { didSet { if s != oldValue { s.save(); applyMode() } } }

    var tiles: [Tile] = []
    var dates: [Date] = []
    var rev = 0                         // tælles op når gitteret skal genindlæses

    var subtitle = ""
    var secretOpen = false
    /// den skjulte liste med 52 kort (hold 0,5 sek. på "Bibliotek")
    var cardListOpen = false
    var viewerIndex: Int?
    /// fremviseren er zoomet ind (så bladres og lukkes der ikke)
    var viewerZoomed = false
    var realLoaded = 0
    var relayStatus = "off"
    var status = ""

    let trick = Trick()

    @ObservationIgnored var visibleItems: () -> [Int] = { [] }
    /// feltets plads på skærmen (til zoom ind/ud af fremviseren)
    @ObservationIgnored var tileRect: (Int, Bool) -> CGRect? = { _, _ in nil }
    /// feltet der er skjult i gitteret, mens fremviseren viser det
    var heroHidden: Int?
    @ObservationIgnored private var relay: RelayClient?
    @ObservationIgnored private var lastRelayAt = UserDefaults.standard.double(forKey: "rephoto.lastRelayAt")
    @ObservationIgnored private var started = false
    @ObservationIgnored private var newestSeen: String?

    /// Den falske hjemmeskærm (kort-input via swipes, se FakeHome)
    let home = FakeHome()

    /// Appens eget kamera med tegnepad (se Camera.swift, Sketch.swift)
    let camera = CameraModel()
    /// Egne eksempler på håndskrift ("Lær min håndskrift")
    var glyphSamples: [Glyphs.Sample] = AppState.loadGlyphs() {
        didSet { saveGlyphs(); userTemplates = Glyphs.templates(user: glyphSamples) }
    }
    /// Sidst tegnede kort (til "Øv")
    var lastDrawn = ""
    @ObservationIgnored private var userTemplates = Glyphs.templates(user: AppState.loadGlyphs())
    @ObservationIgnored private var sketch = SketchInput()
    @ObservationIgnored private var sketchTask: Task<Void, Never>?

    /// Zoom-niveauer (kolonner) som i Fotos
    let levels = [3, 5, 15, 30]

    // MARK: Start

    func start() async {
        guard !started else { return }
        started = true
        applyMode()
        camera.onSaved = { [weak self] _ in Task { await self?.reloadLibrary(force: true) } }
        if s.cameraOnStart { openCamera() } else if s.homeOnStart && home.ready { home.perform() }
        if s.volumeDown { VolumeButton.shared.start() }
        if s.seed == 0 { s.seed = UInt64.random(in: 1...UInt64.max / 2) }
        ImageStore.shared.preloadSmall()
        if RealPhotos.shared.undetermined { _ = await RealPhotos.shared.requestAccess() }
        await reloadLibrary(force: true)
        connectRelay()
    }

    /// Appen kommer frem igen (fx efter et foto er taget i Kamera): er der et nyt foto, bygges biblioteket igen
    func becameActive() async {
        guard started else { return }
        resumeRelay()
        if s.volumeDown { VolumeButton.shared.start(); VolumeButton.shared.resume() } else { VolumeButton.shared.stop() }
        await reloadLibrary(force: false)
    }

    func reloadLibrary(force: Bool) async {
        let real = RealPhotos.shared
        let newest = real.newestID()
        guard force || newest != newestSeen else { return }
        newestSeen = newest
        real.load(count: max(1, s.realCount), pinned: s.source == "pinned" ? s.pinnedID : nil)
        realLoaded = real.assets.count
        buildBase()
        await pickTrickPhoto()
    }

    /// Biblioteket: puljen blandet + de ægte fotos nederst (nyeste sidst)
    func buildBase() {
        let n = max(1, s.itemCount)
        let real = RealPhotos.shared
        let k = min(real.assets.count, n)
        let seq = Shuffle.pool(count: Pool.shared.count, length: n - k, seed: s.seed)
        var t = seq.map { Tile(src: Int32($0)) }
        for j in stride(from: k - 1, through: 0, by: -1) { t.append(Tile(src: Int32(-j - 1))) }
        tiles = t
        dates = Dates.make(count: n, real: real.assets.prefix(k).map { $0.creationDate ?? Date() }, seed: s.seed)
        rev += 1
    }

    /// Hvilket foto har kortet? Det nyeste (taget lige før) eller det valgte.
    func pickTrickPhoto() async {
        let assets = RealPhotos.shared.assets
        let k: Int?
        if s.source == "pinned", !s.pinnedID.isEmpty {
            k = assets.firstIndex { $0.localIdentifier == s.pinnedID }
        } else {
            // det nyeste foto, men ikke en kopi appen selv har gemt
            let copies = RealPhotos.copies
            k = assets.firstIndex { !copies.contains($0.localIdentifier) }
        }
        guard let k else { trick.clear(); return }
        let asset = assets[k]
        let src = Int32(-k - 1)
        let id = asset.localIdentifier
        if trick.loadingID == id || (trick.loadingID == nil && trick.assetID == id && trick.status != .failed) {
            trick.moved(to: src)     // samme foto; pladsen kan have flyttet sig
            return
        }
        await trick.prepare(asset: asset, src: src, s: s)
        applyMode()
    }

    /// Swipe-måden (også for fotos fra appens kamera: kortet vises med det samme, som normalt)
    func applyMode() {
        trick.setMode(s.reveal)
    }

    /// "Prøv igen": glem justerede hjørner, analysér fotoet forfra og brug det næste bud på kortet
    func retryTrick() async {
        trick.forgetManualQuad()
        trick.nextAttempt()
        trick.clear()
        await pickTrickPhoto()
    }

    func requestPhotos() async {
        _ = await RealPhotos.shared.requestAccess()
        await reloadLibrary(force: true)
    }

    func reshuffle() {
        s.seed = UInt64.random(in: 1...UInt64.max / 2)
        buildBase()
    }

    // MARK: Kortet

    /// Vælg kortet (kortlisten, panelet eller relæet). Det huskes og lægges på det nyeste foto, også et foto
    /// der tages bagefter. nil = originalen.
    func choose(_ card: Card?) {
        trick.setCurrent(card, s: s)
        tick()
    }

    // MARK: Falsk hjemmeskærm

    /// Vis hjemmeskærmen (fra kortlisten eller panelet)
    func startPerform() {
        guard home.ready else { return }
        cardListOpen = false
        secretOpen = false
        viewerIndex = nil
        home.perform()
    }

    /// Fotos-ikonet er trykket: kortet fra swipene vælges (uden vibration), og appen åbner ud af ikonet
    func homeLaunch(_ rect: CGRect, value: Int?, suit: String?) {
        if let code = HomeGeo.card(value: value, suit: suit, fallback: trick.current?.code), let c = Card.parse(code) {
            trick.setCurrent(c, s: s)
        }
        home.launch(from: rect)
    }

    /// 3 tryk på et tomt sted: ud af hjemmeskærmen, til kortlisten
    func homeSecret() {
        home.exit()
        cardListOpen = true
    }

    // MARK: Kameraet

    func openCamera() {
        cardListOpen = false
        secretOpen = false
        viewerIndex = nil
        if home.performing { home.exit() }
        sketch.reset()
        Task { await camera.show(front: !s.camBack) }
    }

    /// Miniaturen i kameraet: Fotos åbner på det nyeste foto (når det er gemt)
    func cameraToPhotos() {
        Task {
            var n = 0
            while camera.saving && n < 60 { try? await Task.sleep(for: .milliseconds(50)); n += 1 }
            await reloadLibrary(force: false)
            // vent til kortet er tegnet på fotoet: intet må skifte, mens billedet ses, så det skal være klar først
            n = 0
            while n < 160 && (trick.status == .loading || (trick.current != nil && trick.ready && !trick.shown)) {
                try? await Task.sleep(for: .milliseconds(50)); n += 1
            }
            camera.hide()
            if realLoaded > 0, !tiles.isEmpty { viewerIndex = tiles.count - 1 }
        }
    }

    /// Hold øverst til venstre i kameraet: kortlisten
    func cameraSecret() {
        camera.hide()
        cardListOpen = true
    }

    /// Et strøg i søgeren: kulør-swipe, så værdien; efter en pause vælges kortet (uden vibration som standard)
    func sketchStroke(_ pts: [P2]) {
        sketchTask?.cancel()
        let now = Date().timeIntervalSince1970
        if sketch.add(pts, at: now) != nil { return }
        guard sketch.waitingForValue, !sketch.strokes.isEmpty else { return }
        let pause = max(0.4, s.drawPause)
        sketchTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(pause))
            guard !Task.isCancelled else { return }
            self?.finishSketch()
        }
    }

    private func finishSketch() {
        guard let code = sketch.finish(templates: userTemplates), let c = Card.parse(code) else { return }
        lastDrawn = c.label
        trick.setCurrent(c, s: s)
        if s.drawHaptic { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5) }
    }

    private static func loadGlyphs() -> [Glyphs.Sample] {
        guard let d = UserDefaults.standard.data(forKey: "rephoto.glyphs") else { return [] }
        return (try? JSONDecoder().decode([Glyphs.Sample].self, from: d)) ?? []
    }

    private func saveGlyphs() {
        if let d = try? JSONEncoder().encode(glyphSamples) { UserDefaults.standard.set(d, forKey: "rephoto.glyphs") }
    }

    /// Panik / nulstil: originalen igen.
    func panic() {
        trick.reset()
    }

    private func tick() {
        guard s.haptics else { return }
        let g = UIImpactFeedbackGenerator(style: .soft)
        g.impactOccurred(intensity: 0.6)
    }

    // MARK: Relæ

    func connectRelay() {
        relay?.stop()
        relay = nil
        guard RelayClient.clean(s.room).count >= 3 else { relayStatus = "off"; return }
        let r = RelayClient(room: s.room, onState: { [weak self] st in self?.relayState(st) },
                            onStatus: { [weak self] st in self?.relayStatus = st })
        relay = r
        r.start()
    }

    func pauseRelay() { relay?.stop() }
    func resumeRelay() { if let r = relay { r.start() } else { connectRelay() } }

    private func relayState(_ st: [String: Any]) {
        var best: (at: Double, value: String)?
        func consider(_ at: Double?, _ value: String?) {
            guard let at, let value, !value.isEmpty else { return }
            if best == nil || at > best!.at { best = (at, value) }
        }
        if s.listenCard, let k = st["kort"] as? [String: Any] {
            let at = (k["at"] as? NSNumber)?.doubleValue
            consider(at, (k["card"] as? String) ?? (k["q"] as? String))
        }
        if s.listenGoogle, let g = st["google"] as? [String: Any] {
            consider((g["at"] as? NSNumber)?.doubleValue, g["q"] as? String)
        }
        if s.listenForce, let f = st["force"] as? [String: Any] {
            consider((f["at"] as? NSNumber)?.doubleValue, f["name"] as? String)
        }
        guard let b = best, b.at > lastRelayAt else { return }
        lastRelayAt = b.at
        UserDefaults.standard.set(b.at, forKey: "rephoto.lastRelayAt")
        if Date().timeIntervalSince1970 * 1000 - b.at > 6 * 3600 * 1000 { return }   // over 6 timer gammel
        guard let card = Card.parse(b.value) else { status = "Relæ: forstod ikke \"\(b.value)\""; return }
        status = "Relæ: \(card.label)"
        choose(card)
    }

    /// Send en test-besked gennem relæet (som en anden app ville gøre)
    func relayTest(_ q: String) async {
        let r = relay ?? RelayClient(room: s.room, onState: { _ in }, onStatus: { _ in })
        await r.publish(["kort": ["card": q, "at": Int(Date().timeIntervalSince1970 * 1000)]])
    }

    // MARK: Undertitel

    @ObservationIgnored private var lastInfo = (-1, false, -1)
    func gridInfo(topIndex: Int, atBottom: Bool, cols: Int) {
        guard (topIndex, atBottom, cols) != lastInfo else { return }
        lastInfo = (topIndex, atBottom, cols)
        // Fotos: antallet nederst; ellers datoerne for de viste billeder (3/5 kolonner)
        if atBottom { subtitle = "\(Dates.number(tiles.count)) \(s.itemsWord)" }
        else if cols <= 5, !dates.isEmpty {
            let a = min(topIndex, dates.count - 1)
            let b = min(dates.count - 1, a + cols * 6)
            subtitle = Dates.range(dates[a], dates[b])
        } else { subtitle = "" }
    }
}
