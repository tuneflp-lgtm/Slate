import SwiftUI
import BackgroundTasks
import LocalAuthentication
import SlateCore

final class Delegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { Orientation.mask }
}

@main
struct SlateApp: App {
    static let refresh = "slate.refresh"
    @UIApplicationDelegateAdaptor(Delegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    @State private var app = AppModel()
    @State private var locked = true
    @State private var left = Date.distantPast

    var body: some Scene {
        WindowGroup {
            ZStack {
                Root()
                if app.prefs.faceID && locked { Lock { unlock() } }
            }
            .environment(app)
            .preferredColorScheme(.dark)
            .tint(.accent)
            .task { await app.open() }
            .onChange(of: phase, initial: true) { _, p in
                switch p {
                case .active:
                    if app.prefs.faceID && locked { unlock() }
                    if app.loaded { Task { await app.refreshGames(); if app.prefs.refreshOnOpen { await app.syncIfDue() } } }
                case .background:
                    left = Date()
                    if !app.player.open { locked = true }
                    schedule()
                default: break
                }
            }
        }
        .backgroundTask(.appRefresh(Self.refresh)) {
            await schedule()
            await app.refreshGames(force: true)
            await app.syncIfDue()
        }
    }

    private func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: Self.refresh)
        r.earliestBeginDate = Date().addingTimeInterval(TimeInterval(min(6, app.prefs.everyHours)) * 3600)
        try? BGTaskScheduler.shared.submit(r)
    }

    private func unlock() {
        let c = LAContext()
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { locked = false; return }
        c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open Slate") { ok, _ in
            Task { @MainActor in if ok { locked = false } }
        }
    }
}

private struct Lock: View {
    let open: () -> Void
    var body: some View {
        VStack(spacing: 18) {
            Text("Slate is locked").font(.head(30)).foregroundStyle(Color.ink)
            Button(action: open) {
                Text("Unlock").font(.body(17, .semibold)).foregroundStyle(Color.onAccent).padding(.horizontal, 28).frame(height: 50).background(Color.accent, in: Capsule())
            }.buttonStyle(.press)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.ground).ignoresSafeArea()
    }
}

struct Root: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var app = app
        ZStack {
            Color.ground.ignoresSafeArea()
            if app.playlists.isEmpty {
                SetupView()
            } else {
                VStack(spacing: 0) {
                    ZStack {
                        switch app.tab {
                        case .games: GamesView()
                        case .tables: TablesView()
                        case .channels: ChannelsView()
                        case .teams: TeamsView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    TabStrip()
                }
            }
            if app.player.open {
                PlayerView().transition(.move(edge: .bottom)).zIndex(2)
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.9), value: app.player.open)
        .sheet(item: $app.sheet) { g in MatchSheet(id: g.id, first: g) }
        .fullScreenCover(isPresented: $app.showSettings) { SettingsView() }
    }
}

private struct TabStrip: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Prefs.Tab.allCases, id: \.self) { t in
                Button { app.tab = t } label: {
                    Text(t.rawValue).font(.body(15, .semibold)).foregroundStyle(app.tab == t ? Color.accent : Color.soft)
                        .frame(maxWidth: .infinity).frame(height: 54)
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(app.tab == t ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .background(Color.bar.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Color.rule.frame(height: 1) }
    }
}
