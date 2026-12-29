import SwiftUI
import SlateCore

/// Plays the best channel, or lets the user choose when automatic linking is off.
@MainActor func watch(_ g: Game, _ app: AppModel) {
    let s = app.streams(g)
    guard let best = s.first, app.prefs.autoLink else { app.sheet = g; return }
    app.sheet = nil
    app.player.play(best, game: g, options: s)
}

struct FollowMenu: View {
    @Environment(AppModel.self) private var app
    let game: Game
    var body: some View {
        ForEach([game.a, game.b].compactMap { $0 }) { t in
            Button { app.toggle(t) } label: { Label(app.follows(t) ? "Stop following \(t.short)" : "Follow \(t.short)", systemImage: app.follows(t) ? "star.slash" : "star") }
        }
    }
}

struct RemindButton: View {
    @Environment(AppModel.self) private var app
    let game: Game
    var body: some View {
        let on = Reminders.isOn(game, app.prefs)
        Button {
            if on { app.prefs.reminders.remove(game.id); app.prefs.muted.insert(game.id) }
            else { app.prefs.muted.remove(game.id); app.prefs.reminders.insert(game.id); Reminders.ask() }
        } label: {
            Image(systemName: on ? "bell.fill" : "bell").font(.system(size: 16, weight: .semibold)).foregroundStyle(on ? Color.accent : Color(hex: 0xD5DADD))
                .frame(width: 40, height: 40).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.press).accessibilityLabel(on ? "Remove reminder for \(game.name)" : "Remind me about \(game.name)")
        .sensoryFeedback(.selection, trigger: on)
    }
}

struct MatchSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let id: String
    let first: Game
    private var game: Game { app.games.first { $0.id == id } ?? first }

    var body: some View {
        let g = game, s = app.streams(g)
        VStack(spacing: 0) {
            GameHead(game: g)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if s.isEmpty {
                        Text(app.channels.isEmpty ? "Your channels are still loading." :
                             "No channel in your playlist names this game yet. Event channels are often renamed shortly before the start. Your language and country filters can also hide a channel.")
                            .font(.body(16)).foregroundStyle(Color.ink).padding(.vertical, 8)
                    }
                    ForEach(Array(s.enumerated()), id: \.element.id) { i, c in
                        Button { dismiss(); app.player.play(c, game: g, options: s) } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.name).font(.body(17, .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                                    Text(info(c, g, i)).font(.body(14)).opacity(0.85).lineLimit(1)
                                }
                                Spacer()
                                Text(c.quality.label).font(.head(20))
                            }
                            .foregroundStyle(i == 0 ? Color.onAccent : Color(hex: 0xE4E8EA))
                            .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity)
                            .background(i == 0 ? Color.accent : Color.raised, in: RoundedRectangle(cornerRadius: 14))
                        }.buttonStyle(.press)
                    }
                    if g.state != .live && !s.isEmpty && g.state == .before {
                        Text("Starts \(g.start.formatted(date: .abbreviated, time: .shortened)). Channels may show something else until then.").font(.body(14)).foregroundStyle(Color.soft)
                    }
                    ForEach([g.a, g.b].compactMap { $0 }) { t in FollowRow(team: t) }
                }
                .padding(16)
            }
        }
        .background(Color.card.ignoresSafeArea())
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationCornerRadius(24)
    }

    private func info(_ c: Channel, _ g: Game, _ i: Int) -> String {
        var p: [String] = []
        if !c.language.isEmpty { p.append(c.language) }
        if let ms = app.starts[c.id]?.ms { p.append(ms >= 15000 ? "did not start last time" : String(format: "starts in %.1f s", Double(ms) / 1000)) }
        switch app.reason(c, g) {
        case .broadcaster: p.append("listed as a broadcaster")
        case .guide: p.append("from the TV guide")
        case .teamChannel: p.append("team channel")
        default: break
        }
        return p.isEmpty ? c.group : p.joined(separator: ", ")
    }
}

struct GameHead: View {
    @Environment(AppModel.self) private var app
    let game: Game
    var body: some View {
        HStack(spacing: 10) {
            if let a = game.a { TeamLogo(team: a, size: 52) }
            VStack(spacing: 2) {
                if game.a != nil && game.state != .before {
                    Text("\(app.score(game.scoreA))–\(app.score(game.scoreB))").font(.head(34)).contentTransition(.numericText())
                }
                Text(game.name).font(game.a == nil || game.state == .before ? .head(25) : .body(16, .semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                Text([game.league, game.state == .before ? game.start.formatted(date: .omitted, time: .shortened) : game.clock].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(.body(14)).foregroundStyle(Color(hex: 0xE4E8EA)).lineLimit(1)
            }
            .foregroundStyle(Color.ink).frame(maxWidth: .infinity)
            if let b = game.b { TeamLogo(team: b, size: 52) }
        }
        .padding(.horizontal, 16).padding(.vertical, 18)
        .background(TeamGradient(game: game, big: true))
    }
}

struct FollowRow: View {
    @Environment(AppModel.self) private var app
    let team: Team
    var body: some View {
        let on = app.follows(team)
        HStack(spacing: 12) {
            TeamLogo(team: team, size: 34)
            Text(team.name).font(.body(17, .semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
            Spacer()
            Button {
                app.toggle(team)
                if !on && app.prefs.remindMine { Reminders.ask() }
            } label: {
                Text(on ? "Following" : "Follow").font(.body(14, .semibold)).foregroundStyle(on ? Color.onAccent : Color(hex: 0xD5DADD))
                    .frame(width: 104, height: 44).background(on ? Color.accent : Color.raised, in: Capsule())
            }.buttonStyle(.press).sensoryFeedback(.selection, trigger: on)
        }
        .padding(.vertical, 4)
    }
}

/// Channels that name one team only. The app asks once and remembers.
struct UnclearRow: View {
    @Environment(AppModel.self) private var app
    @State private var show = false
    var body: some View {
        let n = app.links.unclear.count
        if n > 0 {
            Button { show = true } label: {
                HStack {
                    Text(n == 1 ? "1 channel needs your answer" : "\(n) channels need your answer").font(.body(15, .semibold)).foregroundStyle(Color.ink)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.soft)
                }
                .padding(.horizontal, 14).frame(height: 48).background(Color.chip, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.press)
            .sheet(isPresented: $show) { FixMatch() }
        }
    }
}

struct FixMatch: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var done = Set<String>()
    var body: some View {
        let u = app.links.unclear.first { !done.contains($0.channel) }
        VStack(alignment: .leading, spacing: 14) {
            Text("Which game is this?").font(.head(30)).foregroundStyle(Color.ink)
            if let u {
                Text("Pick the game and the app will remember it.").font(.body(16)).foregroundStyle(Color.soft)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Name in your playlist").font(.body(13)).foregroundStyle(Color.soft)
                    Text(u.name).font(.body(17, .semibold)).foregroundStyle(Color.ink)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color.chip, in: RoundedRectangle(cornerRadius: 14))
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(u.games.compactMap { id in app.games.first { $0.id == id } }) { g in
                            choice(g.name, "\(g.league), \(g.state == .live ? "live now" : g.start.formatted(date: .abbreviated, time: .shortened))") { app.answer(u, game: g.id); done.insert(u.channel) }
                        }
                        choice("None of these, leave it out", "") { app.answer(u, game: nil); done.insert(u.channel) }
                    }
                }
            } else {
                Text("All done.").font(.body(17)).foregroundStyle(Color.ink)
                Spacer()
            }
        }
        .padding(20).padding(.top, 10)
        .background(Color.card.ignoresSafeArea())
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        .onChange(of: u == nil) { _, none in if none { dismiss() } }
    }
    private func choice(_ t: String, _ d: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.body(17, .semibold)).foregroundStyle(Color.ink)
                if !d.isEmpty { Text(d).font(.body(14)).foregroundStyle(Color.soft) }
            }
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading).padding(14).background(Color.raised, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.press)
    }
}
