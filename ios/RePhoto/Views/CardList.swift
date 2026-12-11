// Den skjulte kortliste (hold 0,5 sek. på "Bibliotek"): alle 52 kort, ét tryk = valgt, og listen lukker.
// Bruges uset, før telefonen vises. Øverst ses fotoet med kortet, så man kan se, at kortet er fundet.
// Tandhjulet åbner indstillingerne (det hemmelige panel).
import SwiftUI

struct CardList: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var settings = false

    private let suits: [Suit] = [.spades, .hearts, .clubs, .diamonds]

    var body: some View {
        let t = app.trick
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                TrickPreview(showQuad: true)
                    .frame(width: 66, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 3) {
                    Text(status).font(.system(size: 15, weight: .semibold))
                    Text("Kort: \(t.current?.label ?? "originalen")").font(.system(size: 13)).foregroundStyle(.secondary)
                    if t.base != nil || t.status == .guessed {
                        // fotoet analyseres forfra, og næste bud på kortet bruges (forkert sted, halvt kort)
                        Button { Task { await app.retryTrick() } } label: {
                            Label(t.alternatives > 1 ? "Prøv igen (\(t.attempt + 1)/\(t.alternatives))" : "Prøv igen",
                                  systemImage: "arrow.clockwise")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .disabled(t.status == .loading)
                    }
                }
                Spacer()
                Button { app.openCamera() } label: {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 18))
                        .frame(width: 40, height: 40)
                }
                if app.home.ready {
                    // falsk hjemmeskærm: kortet vælges med swipes
                    Button { app.startPerform() } label: {
                        Image(systemName: "house.fill")
                            .font(.system(size: 19))
                            .frame(width: 40, height: 40)
                    }
                }
                Button { settings = true } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 20))
                        .frame(width: 40, height: 40)
                }
                Button("Luk") { dismiss() }
                    .font(.system(size: 16, weight: .medium))
            }
            .padding(.horizontal, 14)

            // 4 kolonner (kulør) × 13 rækker (A … K): store felter, ét tryk
            VStack(spacing: 4) {
                ForEach(1...13, id: \.self) { r in
                    HStack(spacing: 4) {
                        ForEach(suits, id: \.rawValue) { suit in
                            let c = Card(r, suit)
                            Button { pick(c) } label: {
                                Text(c.label)
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(suit.isRed ? Color.red : Color.white)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(t.current == c ? Color.accentColor.opacity(0.45) : Color.white.opacity(0.08),
                                                in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)

            Button { pick(nil) } label: {
                Text("Originalen (intet kort)")
                    .font(.system(size: 15, weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
        }
        .padding(.vertical, 8)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $settings) { SecretPanel() }
    }

    private func pick(_ c: Card?) {
        app.choose(c)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { dismiss() }
    }

    private var status: String {
        let t = app.trick
        switch t.status {
        case .none: return RealPhotos.shared.authorized ? "Intet foto" : "Mangler adgang til fotos"
        case .loading: return "Leder efter kortet …"
        case .failed: return "Kunne ikke hente fotoet"
        case .guessed: return "Kortet blev ikke fundet – justér i panelet"
        case .found:
            if t.current == nil { return "Kortet er fundet" }
            if !t.shown { return "Tegner kortet …" }
            if t.waitingForSwipe { return "Klar – swipe over kortet" }
            return t.revealed && t.mode != "ready" ? "Swipet (vælg kortet igen for at gentage)" : "Klar"
        }
    }
}
