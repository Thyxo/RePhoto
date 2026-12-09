// Opsætning af den falske hjemmeskærm: tre screenshots af din egen hjemmeskærm (måles automatisk, som i
// webapps), eller importér opsætningen fra en webapp (Stopwatch+, Notes, Noter+: "Del til andre apps").
// Editoren (HomeEditor): byt rundt på siderne, udskift en enkelt side, tryk på Fotos-ikonet, se felterne.
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// En opsætning under redigering: hele skærmbilledet af hver side (W × H) + geometrien
struct HomeDraft {
    var geo: HomeGeo
    var full: [UIImage]
    var warnings: [String] = []

    /// Fra en gemt opsætning eller en importeret fil (strimler → hele sider)
    static func from(geo g: HomeGeo, pages: [Data], bottoms: [Data]) -> HomeDraft? {
        var full: [UIImage] = []
        for i in 0..<3 {
            guard let p = UIImage(data: pages[i]), let b = UIImage(data: bottoms[i]) else { return nil }
            full.append(FakeHome.composite(geo: g, page: p, bottom: b))
        }
        var d = HomeDraft(geo: g, full: full)
        if d.geo.occupied.count != 3 || d.geo.occupied.contains(where: { $0.count != g.rows.count }) {
            d.geo.occupied = full.map { img in
                img.cgImage.flatMap { Compositor.pixels($0, w: $0.width, h: $0.height, background: .black) }.map { g.occupancy($0) }
                    ?? Array(repeating: "1111", count: g.rows.count)
            }
        }
        return d
    }
}

struct HomeSetupView: View {
    @Environment(AppState.self) private var app
    @State private var picks: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var busy = false
    @State private var message = ""
    @State private var editorDraft: HomeDraft?
    @State private var showEditor = false

    var body: some View {
        let home = app.home
        Form {
            Section {
                if let g = home.geo, home.ready {
                    Label("Sat op (\(Int(g.W)) × \(Int(g.H)), \(g.rows.count) rækker)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Button { edit() } label: { Label("Redigér (sider, rækkefølge, Fotos-ikon)", systemImage: "square.and.pencil") }
                    if let url = home.exportFile() {
                        ShareLink(item: url) { Label("Del opsætningen (til webapps)", systemImage: "square.and.arrow.up") }
                    }
                    Button("Slet opsætningen", role: .destructive) { home.remove() }
                } else {
                    Label("Ikke sat op endnu", systemImage: "exclamationmark.circle").foregroundStyle(.orange)
                }
            }

            Section {
                PhotosPicker(selection: $picks, maxSelectionCount: 3, selectionBehavior: .ordered, matching: .screenshots,
                             photoLibrary: .shared()) {
                    Label("Ny: vælg 3 screenshots", systemImage: "photo.on.rectangle")
                }
                Button { importing = true } label: {
                    Label("Importér fra en webapp (hjemmeskaerm.json)", systemImage: "square.and.arrow.down")
                }
                if busy { HStack { ProgressView(); Text("Måler hjemmeskærmen …") } }
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Opsætning") } footer: {
                Text("1) Indstillinger → Baggrund → Tilføj → Farve: en mørk, helt ensfarvet farve. 2) Læg Fotos-ikonet (denne app) på en af siderne, og tag ét screenshot af hver af de tre første sider på den telefon, du optræder med. 3) Vælg dem her. Rækkefølgen og Fotos-ikonet vælges bagefter i editoren. Har du sat hjemmeskærmen op i Stopwatch+ eller Notes: Del til andre apps → Gem i Filer, og importér filen her.")
            }

            Section {
                Text("Side 1 → 2: værdien. Start swipet på et ikon i de 4 nederste rækker, kolonne 2-4: 1·2·3 / 4·5·6 / 7·8·9 / 10·J·Q (oppefra). K = det tomme felt under ikonerne.")
                Text("Side 2 → 3: kuløren. Start swipet hvor som helst i rækken: 4. nederste = ♣, 3. = ♥, 2. = ♠, nederste = ♦.")
                Text("Tryk på Fotos: appen åbner ud af ikonet, med kortet på det nyeste foto. Swiper du forkert, så swipe tilbage og om igen (det sidste swipe tæller). 3 tryk på et tomt sted = kortlisten.")
            } header: { Text("Sådan bruges den") }
        }
        .navigationTitle("Falsk hjemmeskærm")
        .navigationDestination(isPresented: $showEditor) {
            if let d = editorDraft { HomeEditor(draft: d) }
        }
        .onChange(of: picks) { _, items in
            guard !items.isEmpty else { return }
            guard items.count == 3 else { message = "Vælg alle tre sider (\(items.count) valgt)."; picks = []; return }
            Task { await analyze(items) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .data]) { r in
            if case .success(let url) = r { load(url) }
        }
    }

    private func open(_ d: HomeDraft) {
        editorDraft = d
        showEditor = true
    }

    private func edit() {
        guard let s = FakeHome.read() else { return }
        var g = s.geo
        if g.notes?.page != 2 { g.notes = nil }
        if let d = HomeDraft.from(geo: g, pages: s.pages, bottoms: s.bottoms) { open(d) } else { message = "Opsætningen kunne ikke åbnes." }
    }

    // MARK: Screenshots

    private func analyze(_ items: [PhotosPickerItem]) async {
        busy = true
        message = ""
        defer { busy = false; picks = [] }
        var imgs: [UIImage] = []
        for it in items {
            guard let data = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: data) else {
                message = "Et af billederne kunne ikke åbnes."
                return
            }
            imgs.append(img)
        }
        let screen = UIScreen.main.bounds.size
        let result: Result<HomeDraft, Error> = await Task.detached(priority: .userInitiated) {
            do {
                // billederne tegnes op i deres pixelstørrelse (retning rettet), så alt måles i screenshot-pixels
                let flat = imgs.map { FakeHome.normalized($0) }
                let px = flat.compactMap { img -> RGBA8? in
                    guard let cg = img.cgImage else { return nil }
                    return Compositor.pixels(cg, w: cg.width, h: cg.height, background: .black)
                }
                guard px.count == 3 else { throw HomeAnalyzer.Failure(description: "Billederne kunne ikke læses.") }
                var (geo, warnings) = try HomeAnalyzer.analyze(px)
                if abs(geo.H / geo.W - Double(screen.height / screen.width)) > 0.03 {
                    warnings.append("Screenshots ser ud til at være fra en anden iPhone end denne. Tag dem på den telefon, du optræder med.")
                }
                geo.notes = nil
                return .success(HomeDraft(geo: geo, full: flat, warnings: warnings))
            } catch { return .failure(error) }
        }.value
        switch result {
        case .success(let d): message = ""; open(d)
        case .failure(let e): message = "\(e)"
        }
    }

    // MARK: Import

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let p = try HomeSetupFile.parse(try Data(contentsOf: url))
            var geo = p.geo
            geo.notes = nil
            guard let d = HomeDraft.from(geo: geo, pages: p.pages, bottoms: p.bottoms) else {
                message = "Billederne i filen kunne ikke åbnes."
                return
            }
            message = ""
            open(d)
        } catch {
            message = "\(error)"
        }
    }
}

// MARK: - Editoren

struct HomeEditor: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: HomeDraft
    @State private var selected = 2
    @State private var pick: PhotosPickerItem?
    @State private var zones = false
    @State private var message = ""
    @State private var busy = false

    init(draft: HomeDraft) { _draft = State(initialValue: draft) }

    var body: some View {
        VStack(spacing: 10) {
            // de tre sider: tryk = vis stor, pilene = flyt
            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(spacing: 6) {
                        Button { selected = i } label: {
                            Image(uiImage: draft.full[i])
                                .resizable()
                                .aspectRatio(draft.geo.W / draft.geo.H, contentMode: .fit)
                                .frame(height: 118)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .stroke(selected == i ? Color.accentColor : Color.white.opacity(0.25), lineWidth: selected == i ? 3 : 1))
                                .overlay(alignment: .bottom) {
                                    Text(draft.geo.notes?.page == i ? "Side \(i + 1) · Fotos" : "Side \(i + 1)")
                                        .font(.system(size: 11, weight: .semibold))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(.black.opacity(0.7), in: Capsule())
                                        .padding(4)
                                }
                        }
                        .buttonStyle(.plain)
                        HStack(spacing: 18) {
                            Button { move(i, -1) } label: { Image(systemName: "chevron.left") }.disabled(i == 0)
                            Button { move(i, 1) } label: { Image(systemName: "chevron.right") }.disabled(i == 2)
                        }
                        .font(.system(size: 17, weight: .semibold))
                    }
                }
            }
            .padding(.top, 6)

            // den valgte side stort: tryk på Fotos-ikonet
            PagePreview(geo: draft.geo, image: draft.full[selected], page: selected, zones: zones) { cell in tapped(cell) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 12)

            Text(hint)
                .font(.footnote)
                .foregroundStyle(draft.geo.notes == nil ? .orange : .secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
            ForEach(draft.warnings, id: \.self) { Text($0).font(.footnote).foregroundStyle(.orange).padding(.horizontal, 16) }

            HStack {
                PhotosPicker(selection: $pick, matching: .screenshots, photoLibrary: .shared()) {
                    Label("Udskift side \(selected + 1)", systemImage: "photo")
                }
                Spacer()
                Toggle("Vis felter", isOn: $zones).fixedSize()
            }
            .padding(.horizontal, 16)

            Button { save() } label: {
                Text("Gem og brug").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(draft.geo.notes == nil || busy)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .navigationTitle("Redigér hjemmeskærm")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: pick) { _, item in
            guard let item else { return }
            pick = nil
            Task { await replace(selected, item) }
        }
    }

    private var hint: String {
        if !message.isEmpty { return message }
        if draft.geo.notes == nil { return "Tryk på Fotos-ikonet (på den side, hvor det ligger). Siden flyttes selv til plads 3." }
        return "Rækkefølgen: side 1 → 2 = værdi, side 2 → 3 = kulør, Fotos på side 3. Pilene flytter en side."
    }

    private func move(_ i: Int, _ d: Int) {
        let j = i + d
        guard j >= 0, j < 3 else { return }
        swap(i, j)
        if selected == i { selected = j } else if selected == j { selected = i }
        message = ""
    }

    private func swap(_ a: Int, _ b: Int) {
        let n = draft.geo.notes
        draft.geo.swapPages(a, b)
        draft.full.swapAt(a, b)
        // Fotos-ikonet følger med sin side, hvis den stadig er side 3
        if let n, n.page == a || n.page == b {
            let newPage = n.page == a ? b : a
            if newPage == 2 { draft.geo.notes = .init(page: 2, row: n.row, col: n.col) }
        }
    }

    private func tapped(_ cell: HomeGeo.Cell) {
        guard draft.geo.hasIcon(page: selected, cell) else { message = "Tryk midt på et app-ikon."; return }
        if selected != 2 {
            swap(selected, 2)
            selected = 2
        }
        draft.geo.notes = .init(page: 2, row: cell.row, col: cell.col)
        message = ""
    }

    private func replace(_ i: Int, _ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self), let raw = UIImage(data: data) else {
            message = "Billedet kunne ikke åbnes."
            return
        }
        let img = FakeHome.normalized(raw)
        guard let cg = img.cgImage, cg.width == Int(draft.geo.W), cg.height == Int(draft.geo.H) else {
            message = "Screenshottet skal være \(Int(draft.geo.W)) × \(Int(draft.geo.H)) – tag det på samme telefon."
            return
        }
        let geo = draft.geo
        let occ = await Task.detached { Compositor.pixels(cg, w: cg.width, h: cg.height, background: .black).map { geo.occupancy($0) } }.value
        draft.full[i] = img
        if let occ, i < draft.geo.occupied.count { draft.geo.occupied[i] = occ }
        if let n = draft.geo.notes, n.page == i, !draft.geo.hasIcon(page: i, HomeGeo.Cell(row: n.row, col: n.col)) { draft.geo.notes = nil }
        message = "Side \(i + 1) udskiftet – tryk Gem og brug."
    }

    private func save() {
        let g = draft.geo
        guard let n = g.notes else { return }
        busy = true
        defer { busy = false }
        let pages = draft.full.compactMap { FakeHome.crop($0, CGRect(x: 0, y: g.pagesTop, width: g.W, height: g.pagesH)) }
        let bottoms = draft.full.compactMap { FakeHome.crop($0, CGRect(x: 0, y: g.dotsTop, width: g.W, height: g.dotsH)) }
        guard pages.count == 3, bottoms.count == 3,
              let icon = FakeHome.crop(draft.full[2], CGRect(x: g.cols[n.col], y: g.rows[n.row], width: g.icon, height: g.icon)) else {
            message = "Kunne ikke klippe siderne ud."
            return
        }
        do {
            try app.home.save(.init(geo: g, pages: pages, bottoms: bottoms, icon: icon))
            dismiss()
        } catch {
            message = "Kunne ikke gemme: \(error.localizedDescription)"
        }
    }
}

/// En side stort, med Fotos-ikonet markeret og (valgfrit) felterne til værdi og kulør. Tryk = det felt.
private struct PagePreview: View {
    let geo: HomeGeo
    let image: UIImage
    let page: Int
    let zones: Bool
    var onTap: (HomeGeo.Cell) -> Void

    var body: some View {
        GeometryReader { box in
            let k = min(box.size.width / geo.W, box.size.height / geo.H)
            let w = geo.W * k, h = geo.H * k
            Image(uiImage: image)
                .resizable()
                .frame(width: w, height: h)
                .overlay(alignment: .topLeading) { marks(k) }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { v in
                    if let c = geo.iconCellAt(Double(v.location.x / k), Double(v.location.y / k)) { onTap(c) }
                })
                .position(x: box.size.width / 2, y: box.size.height / 2)
        }
    }

    @ViewBuilder
    private func marks(_ k: CGFloat) -> some View {
        let s = geo.icon * k
        ZStack(alignment: .topLeading) {
            if zones && page < 2 {
                let first = geo.rows.count - 4
                ForEach(0..<4, id: \.self) { r in
                    if page == 0 {
                        ForEach(1...3, id: \.self) { c in
                            label(["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q"][r * 3 + c - 1],
                                  x: geo.cols[c] * k, y: geo.rows[first + r] * k, w: s, h: s)
                        }
                    } else {
                        label(["♣", "♥", "♠", "♦"][r], x: geo.cols[0] * k, y: geo.rows[first + r] * k,
                              w: (geo.cols[3] - geo.cols[0]) * k + s, h: s)
                    }
                }
                if page == 0, let last = geo.rows.last {
                    let top = (last + geo.icon + 10) * k, bottom = (geo.dotsTop - 5) * k
                    if bottom - top > 8 { label("K", x: 0, y: top, w: geo.W * k, h: bottom - top) }
                }
            }
            if let n = geo.notes, n.page == page {
                RoundedRectangle(cornerRadius: s * 0.23, style: .continuous)
                    .stroke(Color.accentColor, lineWidth: 3)
                    .frame(width: s, height: s)
                    .offset(x: geo.cols[n.col] * k, y: geo.rows[n.row] * k)
                Text("Fotos")
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Color.accentColor, in: Capsule())
                    .offset(x: geo.cols[n.col] * k, y: geo.rows[n.row] * k - 16)
            }
        }
        .allowsHitTesting(false)
    }

    private func label(_ t: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> some View {
        Text(t)
            .font(.system(size: 15, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: w, height: h)
            .background(Color.accentColor.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
            .offset(x: x, y: y)
    }
}
