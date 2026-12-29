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
                    app.player.cameBack()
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
                Group {
                    switch app.tab {
                    case .tables: TablesView()
                    case .channels: ChannelsView()
                    default: SportsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .bottom, spacing: 0) { TabStrip() }
                // Keeps the clock and battery readable when the page scrolls.
                .overlay(alignment: .top) { Color.ground.frame(height: 0).background(Color.ground.ignoresSafeArea(edges: .top)) }
                .ignoresSafeArea(.keyboard, edges: .bottom)
            }
            if app.player.open {
                PlayerView().transition(.move(edge: .bottom)).zIndex(2)
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.9), value: app.player.open)
        .sheet(item: $app.sheet) { g in MatchSheet(id: g.id, first: g) }
        .fullScreenCover(isPresented: $app.showSettings) { SettingsView() }
        // While Settings is open, it shows this page itself.
        .background(Color.clear.sheet(isPresented: Binding(get: { app.showNetworks && !app.showSettings && !app.playlists.isEmpty }, set: { if !$0 { app.showNetworks = false } })) { NetworkPicker() })
        .background(Color.clear.sheet(item: $app.incoming) { ImportSheet(file: $0) })
        .onOpenURL { u in
            guard u.isFileURL, let f = Incoming(u) else { return }
            app.showSettings = false; app.sheet = nil; app.showNetworks = false
            app.incoming = f
        }
    }
}

/// The floating bar at the bottom.
private struct TabStrip: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Prefs.Tab.shown, id: \.self) { t in
                let on = app.tab == t
                Button { app.tab = t } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon).font(.system(size: 20, weight: .semibold)).frame(height: 24)
                        Text(t.title).font(.body(12, .semibold))
                    }
                    .foregroundStyle(on ? Color.ink : Color(hex: 0xD5D5D8))
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background(on ? Color(hex: 0x38383A) : .clear, in: Capsule())
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color.bar, in: Capsule())
        .overlay(Capsule().strokeBorder(Color(hex: 0x333336), lineWidth: 1))
        .padding(.horizontal, 24).padding(.top, 8)
        .background(LinearGradient(colors: [.clear, .ground.opacity(0.9), .ground], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}
