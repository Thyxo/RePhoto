// RePhoto – falsk Fotos-app. Kortet på det foto, I lige har taget, skifter til det kort, tilskueren nævner.
import SwiftUI

@main
struct RePhotoApp: App {
    @State private var app = AppState()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .task { await app.start() }
                .onChange(of: phase) { _, p in
                    if p == .active { Task { await app.becameActive() } }
                    else if p == .background { app.pauseRelay() }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        ZStack {
            MainTabs()
            if let i = app.viewerIndex {
                ViewerView(start: i)
                    .id(i)
                    .zIndex(10)
            }
        }
        .sheet(isPresented: $app.secretOpen) { SecretPanel() }
        .fullScreenCover(isPresented: $app.cardListOpen) { CardList() }
    }
}
