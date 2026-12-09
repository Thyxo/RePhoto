// Opsætning af den falske hjemmeskærm: tre screenshots af din egen hjemmeskærm (måles automatisk, som i
// webapps), eller importér opsætningen fra en webapp (Stopwatch+, Notes, Noter+: "Del til andre apps").
// Til sidst trykkes på Fotos-ikonet på side 3.
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct HomeSetupView: View {
    @Environment(AppState.self) private var app
    @State private var picks: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var busy = false
    @State private var message = ""
    @State private var draft: Draft?

    struct Draft {
        var geo: HomeGeo
        var pages: [Data]
        var bottoms: [Data]
        var page3: UIImage        // hele side 3, til at vælge ikonet
        var warnings: [String]
    }

    var body: some View {
        let home = app.home
        Form {
            Section {
                if let g = home.geo, home.ready {
                    Label("Sat op (\(Int(g.W)) × \(Int(g.H)), \(g.rows.count) rækker)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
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
                    Label("Vælg 3 screenshots (side 1, 2, 3)", systemImage: "photo.on.rectangle")
                }
                Button { importing = true } label: {
                    Label("Importér fra en webapp (hjemmeskaerm.json)", systemImage: "square.and.arrow.down")
                }
                if busy { HStack { ProgressView(); Text("Måler hjemmeskærmen …") } }
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Opsætning") } footer: {
                Text("1) Indstillinger → Baggrund → Tilføj → Farve: en mørk, helt ensfarvet farve (ingen overgang). 2) Læg Fotos-ikonet (denne app) på side 3, og tag ét screenshot af hver side 1, 2 og 3, på den telefon du optræder med. 3) Vælg dem her i rækkefølge, og tryk på Fotos-ikonet. Har du sat hjemmeskærmen op i Stopwatch+ eller Notes: Del til andre apps → Gem i Filer, og importér filen her.")
            }

            if let d = draft {
                Section {
                    IconPicker(draft: Binding(get: { d }, set: { draft = $0 }))
                        .frame(height: 420)
                    ForEach(d.warnings, id: \.self) { Text($0).font(.footnote).foregroundStyle(.orange) }
                    Button("Gem og brug") { save(d) }
                        .disabled(d.geo.notes == nil)
                } header: { Text("Tryk på Fotos-ikonet") } footer: {
                    Text("Ikonet på side 3, der skal åbne denne app.")
                }
            }

            Section {
                Text("Side 1 → 2: værdien. Start swipet på et ikon i de 4 nederste rækker, kolonne 2-4: 1·2·3 / 4·5·6 / 7·8·9 / 10·J·Q (oppefra). K = det tomme felt under ikonerne.")
                Text("Side 2 → 3: kuløren. Start swipet hvor som helst i rækken: 4. nederste = ♣, 3. = ♥, 2. = ♠, nederste = ♦.")
                Text("Tryk på Fotos: appen åbner ud af ikonet, med kortet på det nyeste foto. Swiper du forkert, så swipe tilbage og om igen (det sidste swipe tæller). Mangler værdi eller kulør, beholdes den del fra kortet før. 3 tryk på et tomt sted = kortlisten.")
            } header: { Text("Sådan bruges den") }
        }
        .navigationTitle("Falsk hjemmeskærm")
        .onChange(of: picks) { _, items in
            guard items.count == 3 else {
                if !items.isEmpty { message = "Vælg alle tre sider (\(items.count) valgt)." }
                return
            }
            Task { await analyze(items) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .data]) { r in
            if case .success(let url) = r { load(url) }
        }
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
        let result: Result<Draft, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let px = imgs.compactMap { img -> RGBA8? in
                    guard let cg = img.cgImage else { return nil }
                    return Compositor.pixels(cg, w: cg.width, h: cg.height, background: .black)
                }
                guard px.count == 3 else { throw HomeAnalyzer.Failure(description: "Billederne kunne ikke læses.") }
                var (geo, warnings) = try HomeAnalyzer.analyze(px)
                if abs(geo.H / geo.W - Double(screen.height / screen.width)) > 0.03 {
                    warnings.append("Screenshots ser ud til at være fra en anden iPhone end denne. Tag dem på den telefon, du optræder med.")
                }
                geo.notes = nil
                let pages = imgs.compactMap { FakeHome.crop($0, CGRect(x: 0, y: geo.pagesTop, width: geo.W, height: geo.pagesH)) }
                let bottoms = imgs.compactMap { FakeHome.crop($0, CGRect(x: 0, y: geo.dotsTop, width: geo.W, height: geo.dotsH)) }
                guard pages.count == 3, bottoms.count == 3 else { throw HomeAnalyzer.Failure(description: "Kunne ikke klippe siderne ud.") }
                return .success(Draft(geo: geo, pages: pages, bottoms: bottoms, page3: imgs[2], warnings: warnings))
            } catch { return .failure(error) }
        }.value
        switch result {
        case .success(let d): draft = d; message = ""
        case .failure(let e): message = "\(e)"
        }
    }

    // MARK: Import

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let p = try HomeSetupFile.parse(try Data(contentsOf: url))
            guard let page = UIImage(data: p.pages[2]), let bottom = UIImage(data: p.bottoms[2]) else {
                message = "Billederne i filen kunne ikke åbnes."
                return
            }
            var geo = p.geo
            geo.notes = nil
            draft = Draft(geo: geo, pages: p.pages, bottoms: p.bottoms,
                          page3: FakeHome.composite(geo: geo, page: page, bottom: bottom), warnings: [])
            message = "Importeret – tryk på Fotos-ikonet."
        } catch {
            message = "\(error)"
        }
    }

    private func save(_ d: Draft) {
        guard let n = d.geo.notes,
              let icon = FakeHome.crop(d.page3, CGRect(x: d.geo.cols[n.col], y: d.geo.rows[n.row], width: d.geo.icon, height: d.geo.icon)) else { return }
        do {
            try app.home.save(.init(geo: d.geo, pages: d.pages, bottoms: d.bottoms, icon: icon))
            draft = nil
            message = "Gemt. Perform: kortlisten → huset, eller panelet."
        } catch {
            message = "Kunne ikke gemme: \(error.localizedDescription)"
        }
    }
}

/// Side 3 som billede; tryk på et ikon for at vælge det
private struct IconPicker: View {
    @Binding var draft: HomeSetupView.Draft

    var body: some View {
        GeometryReader { box in
            let g = draft.geo
            let k = min(box.size.width / g.W, box.size.height / g.H)
            let w = g.W * k, h = g.H * k
            let x0 = (box.size.width - w) / 2, y0 = (box.size.height - h) / 2
            ZStack(alignment: .topLeading) {
                Image(uiImage: draft.page3)
                    .resizable()
                    .frame(width: w, height: h)
                    .offset(x: x0, y: y0)
                if let n = g.notes {
                    RoundedRectangle(cornerRadius: g.icon * k * 0.23, style: .continuous)
                        .stroke(Color.accentColor, lineWidth: 3)
                        .frame(width: g.icon * k, height: g.icon * k)
                        .offset(x: x0 + g.cols[n.col] * k, y: y0 + g.rows[n.row] * k)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { p in
                let x = (p.x - x0) / k, y = (p.y - y0) / k
                if let c = g.iconCellAt(x, y), g.hasIcon(page: 2, c) {
                    draft.geo.notes = .init(page: 2, row: c.row, col: c.col)
                }
            }
        }
    }
}
