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
        let home = app.home
        ZStack {
            ZStack {
                MainTabs()
                if let i = app.viewerIndex {
                    ViewerView(start: i)
                        .id(i)
                        .zIndex(10)
                }
            }
            // appen vokser ud af Fotos-ikonet på den falske hjemmeskærm
            .modifier(LaunchEffect(p: home.launchP, active: home.launching, icon: home.iconRect, image: home.icon))
            .zIndex(home.launching ? 30 : 0)

            if home.performing, let geo = home.geo {
                FakeHomeScreen(geo: geo, pages: home.pages, bottoms: home.bottoms,
                               onLaunch: { r, v, s in app.homeLaunch(r, value: v, suit: s) },
                               onSecret: { app.homeSecret() })
                    .ignoresSafeArea()
                    .scaleEffect(home.launching ? 1 + 0.12 * home.launchP : 1)
                    .opacity(home.launching ? 1 - 0.6 * Double(home.launchP) : 1)
                    .allowsHitTesting(!home.launching)
                    .zIndex(20)
            }

            if app.camera.open {
                CameraView().zIndex(25)
            }
        }
        .sheet(isPresented: $app.secretOpen) { SecretPanel() }
        .fullScreenCover(isPresented: $app.cardListOpen) { CardList() }
    }
}
