import SwiftUI
import SlateCore

struct PlayerView: View {
    @Environment(AppModel.self) private var app
    @State private var controls = true
    @State private var hide: Task<Void, Never>?
    @State private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            VStack(spacing: 0) {
                video(wide).frame(maxWidth: .infinity).frame(height: wide ? nil : geo.size.width * 9 / 16)
                if !wide { details }
            }
            .background((wide ? Color.black : Color.ground).ignoresSafeArea())
            .statusBarHidden(wide)
            .persistentSystemOverlays(wide ? .hidden : .automatic)
        }
        .offset(y: drag)
        .onAppear { Orientation.allow(.allButUpsideDown); reveal() }
        .onChange(of: app.games) { _, g in app.player.updateGame(g) }
        .onChange(of: app.player.phase) { _, _ in reveal() }
        .task {
            // Keeps the score moving while watching.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                if !Task.isCancelled { await app.refreshGames() }
            }
        }
    }

    private func reveal() {
        withAnimation(.easeOut(duration: 0.15)) { controls = true }
        hide?.cancel()
        guard app.player.phase == .playing else { return }
        hide = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.25)) { controls = false } }
        }
    }

    private func video(_ wide: Bool) -> some View {
        let p = app.player
        return ZStack {
            Color.black
            VideoView(surface: p.surface)
            Color.clear.contentShape(Rectangle())
                .onTapGesture { if controls && p.phase == .playing { hide?.cancel(); withAnimation(.easeOut(duration: 0.2)) { controls = false } } else { reveal() } }
                .gesture(DragGesture(minimumDistance: 20).onChanged { if !wide { drag = max(0, $0.translation.height) } }
                    .onEnded { v in
                        if !wide && v.translation.height > 120 { p.stop(); drag = 0 } else { withAnimation(.spring(response: 0.3)) { drag = 0 } }
                    })
                .accessibilityLabel("Video").accessibilityAction { reveal() }
            if p.phase == .loading { ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false) }
            if case .failed(let why) = p.phase {
                VStack(spacing: 12) {
                    Text(why).font(.body(15)).foregroundStyle(.white).multilineTextAlignment(.center)
                    Button { p.toggle() } label: {
                        Text("Try again").font(.body(15, .semibold)).foregroundStyle(Color.onAccent).padding(.horizontal, 20).frame(height: 44).background(Color.accent, in: Capsule())
                    }.buttonStyle(.press)
                }.padding(.horizontal, 60)
            }
            if controls { buttons(wide).transition(.opacity) }
        }
        .ignoresSafeArea(edges: wide ? .all : [])
    }

    private func round(_ icon: String, _ label: String, size: CGFloat = 44, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Image(systemName: icon).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.white).frame(width: size, height: size).background(.black.opacity(0.6), in: Circle())
        }.buttonStyle(.press).accessibilityLabel(label)
    }

    private func buttons(_ wide: Bool) -> some View {
        let p = app.player
        return ZStack {
            if p.phase == .playing || p.phase == .paused {
                round(p.phase == .playing ? "pause.fill" : "play.fill", p.phase == .playing ? "Pause" : "Play", size: 60) { p.toggle(); reveal() }
            }
            VStack {
                HStack(spacing: 10) {
                    round("chevron.down", "Close") { if wide { Orientation.allow(.allButUpsideDown, turn: .portrait) } else { p.stop() } }
                    if wide, let g = p.game {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(g.a == nil || g.state == .before ? g.name : "\(g.a!.short) \(app.score(g.scoreA))–\(app.score(g.scoreB)) \(g.b!.short)").font(.head(24)).foregroundStyle(.white)
                            Text(g.clock).font(.body(13)).foregroundStyle(.white.opacity(0.85))
                        }.shadow(radius: 4)
                    }
                    Spacer()
                    if p.engine == .apple { AirPlayButton().frame(width: 44, height: 44).background(.black.opacity(0.6), in: Circle()).accessibilityLabel("AirPlay") }
                    if p.engine == .apple, let pip = p.surface.pip, p.phase == .playing { round("pip.enter", "Small window") { pip.startPictureInPicture() } }
                }
                Spacer()
                HStack(alignment: .bottom) {
                    if wide { others }
                    Spacer()
                    round(wide ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", wide ? "Leave full screen" : "Full screen") {
                        Orientation.allow(.allButUpsideDown, turn: wide ? .portrait : .landscapeRight)
                    }
                }
            }
            .padding(wide ? 16 : 8)
        }
    }

    private var jump: [Game] { app.games.filter { $0.state == .live && $0.id != app.player.game?.id && app.hasStream($0) }.prefix(8).map { $0 } }

    private var others: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(jump) { g in
                    Button { watch(g, app) } label: {
                        HStack(spacing: 8) {
                            if let a = g.a, let b = g.b {
                                TeamLogo(team: a, size: 24)
                                Text("\(app.score(g.scoreA))–\(app.score(g.scoreB))").font(.head(18)).foregroundStyle(.white)
                                TeamLogo(team: b, size: 24)
                            } else { Text(g.title).font(.body(14, .semibold)).foregroundStyle(.white) }
                        }
                        .padding(.horizontal, 12).frame(height: 44).background(.black.opacity(0.65), in: Capsule())
                    }.buttonStyle(.press).accessibilityLabel("Switch to \(g.name)")
                }
            }
        }
    }

    private func title(_ t: String) -> some View { Text(t).font(.body(15, .semibold)).foregroundStyle(Color.soft).padding(.top, 10) }

    private var details: some View {
        let p = app.player
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let g = p.game { GameHead(game: g) }
                else if let c = p.channel {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.name).font(.head(28)).foregroundStyle(Color.ink)
                        Text(app.now(c)).font(.body(15)).foregroundStyle(Color.soft)
                    }.padding(16)
                }
                VStack(alignment: .leading, spacing: 8) {
                    if !p.note.isEmpty { Note(p.note) }
                    if p.game != nil {
                        title("Channel")
                        ForEach(p.options) { c in
                            let on = c.id == p.channel?.id
                            Button { p.play(c, game: p.game, options: p.options) } label: {
                                HStack {
                                    Text(c.name).lineLimit(1)
                                    Spacer()
                                    Text(c.quality.label)
                                }
                                .font(.body(16, .semibold)).foregroundStyle(on ? Color.onAccent : Color(hex: 0xE4E8EA))
                                .padding(.horizontal, 14).frame(height: 48).background(on ? Color.accent : Color.chip, in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.press)
                        }
                    }
                    if let g = p.game, let l = TableLeague.of(g), let t = app.tables[l.path] {
                        let rows = t.flatMap(\.rows).filter { $0.team.id == g.a?.id || $0.team.id == g.b?.id }
                        if !rows.isEmpty {
                            title("In the table")
                            ForEach(rows) { TableRow(row: $0, league: l).allowsHitTesting(false) }
                        }
                    }
                    if !jump.isEmpty {
                        title("Jump to another game")
                        ForEach(jump) { g in
                            Button { watch(g, app) } label: {
                                HStack(spacing: 12) {
                                    Text(g.name).font(.body(16, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                                    Spacer()
                                    if g.a != nil { Text("\(app.score(g.scoreA))–\(app.score(g.scoreB))").font(.head(20)).foregroundStyle(Color.ink) }
                                    Text(g.clock).font(.body(13)).foregroundStyle(Color.accent).lineLimit(1).frame(width: 70, alignment: .trailing)
                                }
                                .frame(height: 48).overlay(alignment: .bottom) { Color.rule.frame(height: 1) }
                            }.buttonStyle(.press)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
    }
}
