// Hemmeligt panel (tandhjulet i kortlisten): billedet, kortet, realisme, relæ og biblioteket.
import PhotosUI
import SwiftUI

struct SecretPanel: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var pick: PhotosPickerItem?
    @State private var startSettings = Settings()
    @State private var editing = false
    @State private var fingers: CGImage?
    @State private var showFingers = false
    @State private var relayText = ""
    @State private var saved = ""

    var body: some View {
        @Bindable var app = app
        let trick = app.trick
        NavigationStack {
            Form {
                // MARK: Billedet
                Section {
                    HStack(alignment: .top, spacing: 12) {
                        TrickPreview(showQuad: true, fingers: showFingers ? fingers : nil)
                            .frame(width: 120, height: 160)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(statusText).font(.headline)
                            Text("Kort: \(trick.current?.label ?? "originalen")")
                                .font(.subheadline)
                            if let old = trick.oldCard {
                                Text("Gammelt kort: \(old.label) (beta)").font(.footnote).foregroundStyle(.secondary)
                            }
                            if trick.ready {
                                Text(trick.oldIsBack ? "Bagside: fingre findes på hudfarven" : (trick.fingerShare > 0.005 ? "Finger over kortet bevares" : "Ingen finger over kortet"))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            if !app.status.isEmpty { Text(app.status).font(.footnote).foregroundStyle(.secondary) }
                        }
                    }
                    Picker("Find kortet", selection: $app.s.method) {
                        Text("Klassisk").tag("classic")
                        Text("Ny (beta)").tag("match")
                    }
                    if trick.base != nil {
                        Button("Justér kortets hjørner …") { editing = true }
                        Button(trick.alternatives > 1 ? "Prøv igen – næste bud (\(trick.attempt + 1)/\(trick.alternatives))" : "Prøv igen (analysér forfra)") {
                            Task { await app.reloadLibrary(force: true); await app.retryTrick() }
                        }
                        Toggle("Vis fingre (rødt = bevares)", isOn: $showFingers)
                            .onChange(of: showFingers) { _, on in
                                if on { Task { fingers = await trick.fingerPreview() } }
                            }
                        Button("Nulstil (vis originalen)", role: .destructive) { app.panic() }
                    } else if !RealPhotos.shared.authorized {
                        Button("Giv adgang til fotos") { Task { await app.requestPhotos() } }
                    }
                } header: { Text("Billedet") } footer: {
                    Text("Det nyeste foto i kamerarullen bruges. Tag billedet med den rigtige Kamera-app, og åbn så denne app. Grøn ramme = kortet. Ny (beta): finder kortet på dets fire kanter og genkender det gamle kort blandt de 52 (Bicycle), så hjørnerne passer præcist, også i modlys. Kan den ikke genkende kortet, bruges den klassiske.")
                }

                // MARK: Kort
                Section {
                    CardGrid(selected: trick.current) { c in app.choose(c) }
                    Picker("Swipe", selection: $app.s.reveal) {
                        Text("Fake → ægte").tag("swipe")
                        Text("Ægte → fake").tag("swipeIn")
                        Text("Altid fake").tag("ready")
                    }
                    Toggle("Lyd ned = kortet skifter", isOn: $app.s.volumeDown)
                        .onChange(of: app.s.volumeDown) { _, on in if on { VolumeButton.shared.start() } else { VolumeButton.shared.stop() } }
                    Toggle("Lille vibration ved valg", isOn: $app.s.haptics)
                } header: { Text("Kortet") } footer: {
                    Text("Hurtigere: hold 0,5 sek. på \"Bibliotek\" = kortlisten. Kortet huskes og lægges også på et foto, der tages bagefter. Fake → ægte: billedet viser det valgte kort; swipe oppefra og ned over kortet, så forsvinder det, og det ægte foto kommer frem (billedet står stille imens). Et nyt kortvalg gør klar igen. \"Originalen\" i kortlisten = nulstil.")
                }

                // MARK: Kameraet
                Section {
                    Button { dismiss(); app.openCamera() } label: { Label("Åbn kameraet", systemImage: "camera.fill") }
                    Toggle("Start i kameraet", isOn: $app.s.cameraOnStart)
                    Picker("Kamera", selection: $app.s.camBack) {
                        Text("Bag").tag(true)
                        Text("Front").tag(false)
                    }
                    Picker("Swipe (kamera-fotos)", selection: $app.s.camReveal) {
                        Text("Ægte → fake").tag("swipeIn")
                        Text("Fake → ægte").tag("swipe")
                        Text("Altid fake").tag("ready")
                    }
                    Picker("Streg når du tegner", selection: $app.s.drawTrace) {
                        Text("Ingen").tag("none")
                        Text("Svag").tag("faint")
                        Text("Tydelig").tag("clear")
                    }
                    Stepper(String(format: "Pause før kortet vælges: %.1f s", app.s.drawPause), value: $app.s.drawPause, in: 0.5...2.0, step: 0.1)
                    Toggle("Lille vibration når kortet er tegnet", isOn: $app.s.drawHaptic)
                    NavigationLink { HandwritingView() } label: {
                        Label(app.glyphSamples.isEmpty ? "Lær min håndskrift …" : "Håndskrift: \(app.glyphSamples.count) eksempler", systemImage: "scribble")
                    }
                } header: { Text("Kameraet") } footer: {
                    Text("Tryk på kortet i søgeren (gul firkant): kortet findes dér. Tag billedet. Tegnepad i søgeren: swipe mod kuløren (op ♥, venstre ♣, højre ♠, ned ♦), og tegn værdien (A, 2-10, J, Q, K). Miniaturen nederst til venstre åbner Fotos på billedet. Lyd ned = udløser. Hold øverst til venstre = kortlisten. Lær appen din håndskrift for sikker genkendelse.")
                }

                // MARK: Falsk hjemmeskærm
                Section {
                    if app.home.ready {
                        Button { app.startPerform() } label: { Label("Perform – vis hjemmeskærm", systemImage: "house.fill") }
                    }
                    NavigationLink { HomeSetupView() } label: {
                        Label(app.home.ready ? "Hjemmeskærm: sat op" : "Opsæt egen hjemmeskærm …", systemImage: "iphone")
                    }
                    Toggle("Start i hjemmeskærmen", isOn: $app.s.homeOnStart)
                        .disabled(!app.home.ready)
                } header: { Text("Falsk hjemmeskærm") } footer: {
                    Text("Som i dine webapps: dine swipes vælger kortet (side 1 → 2 = værdi, side 2 → 3 = kulør), og et tryk på Fotos åbner appen med kortet på fotoet. 3 tryk på et tomt sted = kortlisten.")
                }

                // MARK: Kilde
                Section("Hvilket foto") {
                    Picker("Foto", selection: $app.s.source) {
                        Text("Nyeste").tag("latest")
                        Text("Valgt").tag("pinned")
                    }
                    .pickerStyle(.segmented)
                    if app.s.source == "pinned" {
                        PhotosPicker(selection: $pick, matching: .images, photoLibrary: .shared()) {
                            Label(app.s.pinnedID.isEmpty ? "Vælg foto …" : "Vælg et andet foto …", systemImage: "photo")
                        }
                    }
                }

                // MARK: Realisme
                Section {
                    slider("Lys", $app.s.brightness, 0.6...1.4, pct: true)
                    slider("Sort-niveau", $app.s.blackLevel, 0...2.5, pct: true)
                    slider("Blødhed", $app.s.softness, 0...3, pct: true)
                    slider("Korn", $app.s.noise, 0...2.5, pct: true)
                    slider("Skarphed", $app.s.sharpen, 0...1.5, pct: true)
                    Toggle("Bevar fingre over kortet", isOn: $app.s.keepFingers)
                    Stepper("Drej kortet: \(app.s.turns * 90)°", value: $app.s.turns, in: 0...3)
                } header: { Text("Realisme") } footer: {
                    Text("Lys og farvetone måles automatisk på det gamle kort. Justér kun, hvis det nye kort ser forkert ud.")
                }

                // MARK: Relæ
                Section {
                    HStack {
                        TextField("Rum-kode", text: $app.s.room)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Circle().fill(relayColor).frame(width: 10, height: 10)
                        Text(relayStatusText).font(.footnote).foregroundStyle(.secondary)
                    }
                    Toggle("Feltet \"kort\"", isOn: $app.s.listenCard)
                    Toggle("Google-søgning (\"google\")", isOn: $app.s.listenGoogle)
                    Toggle("Navn fra Noter+ (\"force\")", isOn: $app.s.listenForce)
                    HStack {
                        TextField("fx KH eller hjerter konge", text: $relayText).autocorrectionDisabled()
                        Button("Send") { let t = relayText; Task { await app.relayTest(t) } }.buttonStyle(.borderless)
                    }
                } header: { Text("Relæ") } footer: {
                    Text("Samme relæ som Mosaik, Noter+ og Lommeregneren. Kortet kan skrives som KH, 10♦, \"hjerter konge\" eller \"queen of hearts\".")
                }

                // MARK: Kamerarulle
                Section {
                    Stepper("Ægte fotos nederst: \(app.s.realCount)", value: $app.s.realCount, in: 6...300, step: 6)
                    if !RealPhotos.shared.authorized {
                        Button("Giv adgang til fotos") { Task { await app.requestPhotos() } }
                    } else {
                        Text("\(app.realLoaded) indlæst\(RealPhotos.shared.limited ? " (begrænset adgang – giv adgang til alle fotos i Indstillinger)" : "")")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if trick.overlay != nil {
                        Button("Gem billedet med kortet i kamerarullen") {
                            Task {
                                let asset = RealPhotos.shared.assets.first { $0.localIdentifier == trick.assetID }
                                if let img = trick.composite(), await RealPhotos.shared.saveCopy(img, like: asset) {
                                    saved = "Gemt (samme dato som originalen)"
                                } else { saved = "Kunne ikke gemme" }
                            }
                        }
                        if !saved.isEmpty { Text(saved).font(.footnote).foregroundStyle(.secondary) }
                    }
                } header: { Text("Kamerarulle") } footer: {
                    Text("De nyeste fotos ligger nederst. Resten er fra den indbyggede pulje.")
                }

                Section("Bibliotek") {
                    Stepper("Emner: \(Dates.number(app.s.itemCount))", value: $app.s.itemCount, in: 300...20000, step: 100)
                    TextField("Ord efter antal", text: $app.s.itemsWord)
                    Button("Bland biblioteket igen") { app.reshuffle() }
                }
            }
            .navigationTitle("RePhoto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Færdig") { dismiss() } }
            }
            .sheet(isPresented: $editing) { CornerEditor() }
        }
        .onAppear { startSettings = app.s }
        .onDisappear { applyChanges() }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            if let id = item.itemIdentifier {
                app.s.pinnedID = id
                Task { await app.reloadLibrary(force: true) }
            } else {
                app.status = "Fotoet kunne ikke vælges (mangler adgang?)"
            }
            pick = nil
        }
    }

    private func applyChanges() {
        let a = startSettings, b = app.s
        if a.room != b.room { app.connectRelay() }
        if a.method != b.method {
            let st = self.app
            Task { st.trick.clear(); await st.pickTrickPhoto() }
        }
        if a.itemCount != b.itemCount || a.realCount != b.realCount || a.source != b.source || a.pinnedID != b.pinnedID {
            Task { await app.reloadLibrary(force: true) }
        }
        if a.brightness != b.brightness || a.blackLevel != b.blackLevel || a.softness != b.softness || a.noise != b.noise
            || a.sharpen != b.sharpen || a.keepFingers != b.keepFingers || a.turns != b.turns {
            app.trick.rerender(s: b)
        }
    }

    private var statusText: String {
        switch app.trick.status {
        case .none: return "Intet foto"
        case .loading: return "Leder efter kortet …"
        case .found: return "Kortet er fundet"
        case .guessed: return "Intet kort fundet – justér hjørnerne"
        case .failed: return "Kunne ikke hente fotoet"
        }
    }

    private func slider(_ title: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, pct: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(title): \(pct ? "\(Int((v.wrappedValue * 100).rounded())) %" : String(format: "%.3f", v.wrappedValue))")
                .font(.subheadline)
            Slider(value: v, in: r, onEditingChanged: { editing in
                if !editing { app.trick.rerender(s: app.s) }
            })
        }
    }

    private var relayColor: Color {
        switch app.relayStatus {
        case "online": return .green
        case "connecting": return .orange
        case "offline": return .red
        default: return .gray
        }
    }
    private var relayStatusText: String {
        switch app.relayStatus {
        case "online": return "Forbundet"
        case "connecting": return "Forbinder …"
        case "offline": return "Offline"
        default: return "Fra"
        }
    }
}

/// Fotoet med kortet (og evt. den fundne firkant / fingrene) til panelet
struct TrickPreview: View {
    @Environment(AppState.self) private var app
    var showQuad = true
    var fingers: CGImage? = nil

    var body: some View {
        let t = app.trick
        GeometryReader { geo in
            let a = max(0.1, t.aspect)
            let w = min(geo.size.width, geo.size.height * a), h = w / a
            ZStack(alignment: .topLeading) {
                Color.black
                if let base = t.base {
                    Image(decorative: base, scale: 1).resizable().frame(width: w, height: h)
                    if let o = t.overlay {
                        Image(decorative: o.image, scale: 1).resizable()
                            .frame(width: o.rect.width * w, height: o.rect.height * h)
                            .offset(x: o.rect.minX * w, y: o.rect.minY * h)
                    }
                    if let f = fingers {
                        // kortet rettet op: rødt = bevares fra fotoet, blåt = det gamle tryk
                        Color.black.frame(width: w, height: h)
                        Image(decorative: f, scale: 1).resizable().scaledToFit().frame(width: w, height: h)
                    }
                    if showQuad, fingers == nil, let q = t.quad {
                        Path { p in
                            p.move(to: CGPoint(x: q.tl.x * w, y: q.tl.y * h))
                            p.addLine(to: CGPoint(x: q.tr.x * w, y: q.tr.y * h))
                            p.addLine(to: CGPoint(x: q.br.x * w, y: q.br.y * h))
                            p.addLine(to: CGPoint(x: q.bl.x * w, y: q.bl.y * h))
                            p.closeSubpath()
                        }
                        .stroke(t.status == .found ? Color.green : Color.orange, lineWidth: 1.5)
                    }
                } else if t.status == .loading {
                    ProgressView().frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(width: w, height: h)
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// 52 kort i fire rækker (én pr. kulør)
struct CardGrid: View {
    var selected: Card?
    var pick: (Card?) -> Void

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Suit.allCases, id: \.rawValue) { suit in
                HStack(spacing: 3) {
                    ForEach(1...13, id: \.self) { r in
                        let c = Card(r, suit)
                        Button { pick(selected == c ? nil : c) } label: {
                            VStack(spacing: 0) {
                                Text(c.rankText).font(.system(size: 12, weight: .semibold))
                                Text(suit.symbol).font(.system(size: 11))
                            }
                            .foregroundStyle(suit.isRed ? Color.red : Color.primary)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(selected == c ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}
