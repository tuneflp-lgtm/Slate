import SwiftUI
import SlateCore

struct PlayerView: View {
    @Environment(AppModel.self) private var app
    @State private var controls = true
    @State private var hide: Task<Void, Never>?
    @State private var drag: CGFloat = 0
    @State private var move = CGSize.zero
    @State private var left = false
    @State private var top = false
    @State private var tvs = false

    var body: some View {
        // One view for both sizes, so the video never restarts when it shrinks or grows.
        let mini = app.player.mini
        GeometryReader { geo in
            let wide = !mini && geo.size.width > geo.size.height
            let small = CGSize(width: 232, height: 130.5)
            ZStack(alignment: .topLeading) {
                if !mini { (wide ? Color.black : Color.ground).ignoresSafeArea().transition(.opacity) }
                VStack(spacing: 0) {
                    video(wide, mini)
                        .frame(width: mini ? small.width : geo.size.width, height: mini ? small.height : wide ? geo.size.height : geo.size.width * 9 / 16)
                        .clipShape(RoundedRectangle(cornerRadius: mini ? 18 : 0, style: .continuous))
                        .overlay { if mini { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.18)) } }
                        .shadow(color: .black.opacity(mini ? 0.5 : 0), radius: 14, y: 6)
                        .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                            .onChanged { move = $0.translation }
                            .onEnded { v in
                                let x = place(geo.size, small).x + v.predictedEndTranslation.width, y = place(geo.size, small).y + v.predictedEndTranslation.height
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                                    left = x + small.width / 2 < geo.size.width / 2
                                    top = y + small.height / 2 < geo.size.height / 2
                                    move = .zero
                                }
                            }, including: mini ? .all : .none)
                    if !wide && !mini { details.transition(.opacity) }
                }
                .offset(x: mini ? place(geo.size, small).x + move.width : 0, y: mini ? place(geo.size, small).y + move.height : 0)
            }
            .statusBarHidden(wide)
            .persistentSystemOverlays(wide ? .hidden : .automatic)
        }
        .offset(y: drag)
        // The iPhone's own small window has the picture, so ours steps aside.
        .opacity(mini && app.player.floating ? 0 : 1)
        .allowsHitTesting(!(mini && app.player.floating))
        .animation(.spring(response: 0.36, dampingFraction: 0.88), value: mini)
        .sheet(isPresented: $tvs) { CastSheet() }
        .onAppear { if !mini { Orientation.allow(.allButUpsideDown) }; reveal() }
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

    /// The corner the small window sits in, above the bar at the bottom.
    private func place(_ area: CGSize, _ s: CGSize) -> CGPoint {
        CGPoint(x: left ? 12 : area.width - s.width - 12, y: top ? 56 : area.height - s.height - 84)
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

    private func video(_ wide: Bool, _ mini: Bool) -> some View {
        let p = app.player
        return ZStack {
            Color.black
            VideoView(surface: p.surface)
            if p.casting, let tv = p.cast.tv {
                VStack(spacing: 8) {
                    CastIcon(on: true, size: mini ? 26 : 38).foregroundStyle(Color.accent)
                    Text(p.phase == .playing || p.phase == .paused ? "On \(tv.name)" : "Connecting to \(tv.name)").font(.body(mini ? 13 : 16, .semibold)).foregroundStyle(.white).lineLimit(1)
                }.padding(.horizontal, 20).offset(y: mini ? 10 : -4 - (controls && p.phase != .loading ? 52 : 0))
            }
            Color.clear.contentShape(Rectangle())
                .onTapGesture { if mini { p.mini = false; reveal() } else if controls && p.phase == .playing { hide?.cancel(); withAnimation(.easeOut(duration: 0.2)) { controls = false } } else { reveal() } }
                .gesture(DragGesture(minimumDistance: 20).onChanged { if !wide && !mini { drag = max(0, $0.translation.height) } }
                    .onEnded { v in
                        guard !mini else { return }
                        if !wide && v.translation.height > 90 { withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) { p.mini = true; drag = 0 } } else { withAnimation(.spring(response: 0.3)) { drag = 0 } }
                    })
                .accessibilityLabel(mini ? "Video, small window. Opens the full player" : "Video").accessibilityAction { if mini { p.mini = false }; reveal() }
            if p.phase == .loading { ProgressView().controlSize(mini ? .regular : .large).tint(.white).offset(y: p.casting ? 48 : 0).allowsHitTesting(false) }
            if mini { miniButtons } else if case .failed(let why) = p.phase {
                VStack(spacing: 12) {
                    Text(why).font(.body(15)).foregroundStyle(.white).multilineTextAlignment(.center)
                    Button { p.toggle() } label: {
                        Text("Try again").font(.body(15, .semibold)).foregroundStyle(Color.onAccent).padding(.horizontal, 20).frame(height: 44).background(Color.accent, in: Capsule())
                    }.buttonStyle(.press)
                }.padding(.horizontal, 60)
            }
            if controls && !mini { buttons(wide).transition(.opacity) }
        }
        .ignoresSafeArea(edges: wide ? .all : [])
    }

    private var miniButtons: some View {
        let p = app.player
        return VStack {
            HStack {
                dot(p.phase == .playing ? "pause.fill" : p.phase == .loading ? "hourglass" : "play.fill", p.phase == .playing ? "Pause" : "Play") { p.toggle() }.opacity(p.phase == .loading ? 0 : 1)
                Spacer()
                dot("xmark", "Stop") { p.stop() }
            }
            Spacer()
            if case .failed = p.phase { Text("Did not start. Tap to see why.").font(.body(12, .semibold)).foregroundStyle(.white).padding(.bottom, 10) }
        }
    }
    private func dot(_ icon: String, _ label: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Image(systemName: icon).font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(width: 32, height: 32).background(.black.opacity(0.65), in: Circle()).frame(width: 46, height: 46).contentShape(Rectangle())
        }.buttonStyle(.press).accessibilityLabel(label)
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
                    round("chevron.down", wide ? "Leave full screen" : "Small window in Slate") { if wide { Orientation.allow(.allButUpsideDown, turn: .portrait) } else { p.mini = true } }
                    if wide, let g = p.game {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(g.a == nil || g.state == .before ? g.name : "\(g.a!.short) \(app.score(g.scoreA))–\(app.score(g.scoreB)) \(g.b!.short)").font(.head(24)).foregroundStyle(.white)
                            Text(g.clock).font(.body(13)).foregroundStyle(.white.opacity(0.85))
                        }.shadow(radius: 4)
                    }
                    Spacer()
                    Button { tvs = true } label: { CastIcon(on: p.casting).foregroundStyle(p.casting ? Color.accent : .white).frame(width: 44, height: 44).background(.black.opacity(0.6), in: Circle()) }
                        .buttonStyle(.press).accessibilityLabel(p.casting ? "Chromecast, connected" : "Chromecast")
                    if p.engine == .apple && !p.casting { AirPlayButton().frame(width: 44, height: 44).background(.black.opacity(0.6), in: Circle()).accessibilityLabel("AirPlay") }
                    if p.canFloat, p.phase == .playing { round("pip.enter", "Small window over other apps") { p.float() } }
                    if !wide { round("xmark", "Stop") { p.stop() } }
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
                        if app.onNow(c) == nil { Text(c.group).font(.body(15)).foregroundStyle(Color.soft) }
                    }.padding(16)
                }
                if let c = p.channel, app.onNow(c) != nil || app.next(c) != nil { NowNext(now: app.onNow(c), next: app.next(c)).padding(.horizontal, 16) }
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
                            TableHead(league: l)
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
