// Appens tilstand: biblioteket (hvilket billede står hvor), billedet med kortet, den hemmelige indtastning og relæet.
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
    var s = Settings.load() { didSet { if s != oldValue { s.save() } } }

    var tiles: [Tile] = []
    var dates: [Date] = []
    var rev = 0                         // tælles op når gitteret skal genindlæses

    var subtitle = ""
    var secretOpen = false
    var viewerIndex: Int?
    /// fremviseren er zoomet ind (så bladres og lukkes der ikke)
    var viewerZoomed = false
    /// fremviseren viser lige nu billedet med kortet
    var viewingTrick = false
    var realLoaded = 0
    var relayStatus = "off"
    var status = ""

    let trick = Trick()

    /// hemmelig indtastning (to tryk)
    var gridInput = TapInput()
    var viewerInput = TapInput()

    @ObservationIgnored var visibleItems: () -> [Int] = { [] }
    /// feltets plads på skærmen (til zoom ind/ud af fremviseren)
    @ObservationIgnored var tileRect: (Int, Bool) -> CGRect? = { _, _ in nil }
    /// feltet der er skjult i gitteret, mens fremviseren viser det
    var heroHidden: Int?
    @ObservationIgnored private var relay: RelayClient?
    @ObservationIgnored private var lastRelayAt = UserDefaults.standard.double(forKey: "rephoto.lastRelayAt")
    @ObservationIgnored private var started = false
    @ObservationIgnored private var newestSeen: String?

    /// Zoom-niveauer (kolonner) som i Fotos
    let levels = [3, 5, 15, 30]

    // MARK: Start

    func start() async {
        guard !started else { return }
        started = true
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
        if trick.assetID == asset.localIdentifier && trick.status != .failed {
            trick.src = src          // samme foto; pladsen kan have flyttet sig
            return
        }
        gridInput.reset()
        viewerInput.reset()
        await trick.prepare(asset: asset, src: src, s: s)
    }

    func requestPhotos() async {
        _ = await RealPhotos.shared.requestAccess()
        await reloadLibrary(force: true)
    }

    func reshuffle() {
        s.seed = UInt64.random(in: 1...UInt64.max / 2)
        buildBase()
    }

    // MARK: Hemmelig indtastning

    /// Venter biblioteket på kortet? (to tryk i gitteret)
    var gridInputActive: Bool {
        s.gridInput && trick.ready && trick.current == nil && trick.next == nil
    }

    /// Tryk i gitteret. true = trykket blev brugt til indtastning (der åbnes intet billede).
    func gridTap(_ p: CGPoint) -> Bool {
        guard gridInputActive else { return false }
        if let card = gridInput.tap(x: Double(p.x), y: Double(p.y), band: .library, now: Date().timeIntervalSince1970) {
            trick.setCurrent(card, s: s)
            tick()
        }
        return true
    }

    /// Tryk i fremviseren på billedet med kortet: to tryk = næste kort
    func viewerTap(_ p: CGPoint) {
        guard viewingTrick, s.viewerInput, trick.ready else { return }
        if let card = viewerInput.tap(x: Double(p.x), y: Double(p.y), band: .viewer, now: Date().timeIntervalSince1970) {
            trick.setNext(card, s: s)
            tick()
        }
    }

    /// Tilskueren gnider på kortet
    func rubbed() {
        guard s.changeRub else { return }
        trick.commitNext(s: s)
    }

    func volumePressed() {
        guard s.changeVolume, viewingTrick else { return }
        trick.commitNext(s: s)
    }

    /// Panik: hold på titlen. Originalen igen, indtastningen nulstilles.
    func panic() {
        trick.reset()
        gridInput.reset()
        viewerInput.reset()
    }

    private func tick() {
        guard s.haptics else { return }
        let g = UIImpactFeedbackGenerator(style: .soft)
        g.impactOccurred(intensity: 0.6)
    }

    /// Er feltet billedet med kortet?
    func isTrick(_ index: Int) -> Bool {
        guard let src = trick.src, tiles.indices.contains(index) else { return false }
        return tiles[index].src == src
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
        // ses billedet lige nu (eller er der allerede et kort), bliver det næste kort; ellers kortet
        if viewingTrick || trick.current != nil { trick.setNext(card, s: s) } else { trick.setCurrent(card, s: s) }
        tick()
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
