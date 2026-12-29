import SwiftUI
import SlateCore

struct GamesView: View {
    @Environment(AppModel.self) private var app
    @State private var pick = "All"
    @State private var showRest = false

    private var sports: [String] { ["All"] + (app.prefs.sports.isEmpty ? Sport.allCases : app.prefs.sports).map(\.rawValue) }

    var body: some View {
        let list = Lists(app, pick)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                Header(title: "On now", extra: AnyView(
                    Button { app.prefs.hideScores.toggle() } label: {
                        Text(app.prefs.hideScores ? "Show scores" : "Hide scores").font(.body(14, .semibold)).foregroundStyle(Color(hex: 0xD5DADD))
                            .padding(.horizontal, 14).frame(height: 44).background(Color.chip, in: Capsule())
                    }.buttonStyle(.press)))
                    .padding(.top, 8)
                Chips(items: sports, label: { $0 }, pick: $pick).padding(.vertical, 8)
                Group {
                    if let p = app.playlists.first(where: { $0.on && !$0.error.isEmpty }) { Note("\(p.name): \(p.error) Slate is using the channels it saved before.") }
                    if app.syncing && app.channels.isEmpty { Note("\(app.syncStep). The first time can take a minute.") }
                    if !app.gamesError.isEmpty { Note(app.gamesError) }
                    UnclearRow()
                    ForEach(list.live) { GameCard(game: $0) }
                    if list.live.isEmpty && app.gamesError.isEmpty {
                        Note(!app.gamesLoaded && app.games.isEmpty ? "Loading games." : pick == "All" ? "Nothing live right now." : "Nothing live in this sport right now.")
                    }
                    if !list.rest.isEmpty {
                        Button { withAnimation { showRest.toggle() } } label: {
                            HStack {
                                Text(showRest ? "Hide games without a channel" : "\(list.rest.count) more live without a channel").font(.body(15, .semibold))
                                Spacer()
                                Image(systemName: "chevron.down").rotationEffect(.degrees(showRest ? 180 : 0)).font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(Color.soft).frame(height: 44)
                        }.buttonStyle(.press)
                        if showRest { ForEach(list.rest) { GameCard(game: $0) } }
                    }
                    ForEach(list.sections, id: \.title) { s in
                        Text(s.title).font(.head(26)).foregroundStyle(Color.ink).padding(.top, 16).accessibilityAddTraits(.isHeader)
                        ForEach(s.games) { LaterRow(game: $0) }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
        .refreshable { await app.refreshGames(force: true) }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                if !Task.isCancelled { await app.refreshGames() }
            }
        }
        .onChange(of: list.live.first?.id, initial: true) { _, _ in warm(list.live) }
        .onChange(of: app.links.games.count) { _, _ in warm(list.live) }
    }

    private func warm(_ live: [Game]) {
        guard app.prefs.warm, !app.player.open, let g = live.first(where: app.follows), let c = app.streams(g).first else { return }
        app.player.warm(c)
    }

    /// Splits and sorts the games for the screen.
    @MainActor private struct Lists {
        var live: [Game] = [], rest: [Game] = []
        var sections: [(title: String, games: [Game])] = []

        init(_ app: AppModel, _ pick: String) {
            let all = pick == "All" ? app.games : app.games.filter { $0.sport.rawValue == pick }
            var order: [Sport: Int] = [:]
            for (i, s) in app.prefs.sports.enumerated() { order[s] = i }
            func key(_ g: Game) -> [Int] {
                [app.follows(g) ? 0 : 1, app.hasStream(g) ? 0 : 1, g.sport == .soccer ? LeagueRank.of(g.league) : g.sport == .college ? 60 : 8, order[g.sport] ?? 20]
            }
            func sorted(_ l: [Game]) -> [Game] {
                l.map { (key($0), $0) }.sorted { $0.0 == $1.0 ? ($0.1.start, $0.1.id) < ($1.1.start, $1.1.id) : $0.0.lexicographicallyPrecedes($1.0) }.map(\.1)
            }
            // Smaller leagues without a channel wait behind a button, so the list stays short.
            func matters(_ g: Game) -> Bool { app.hasStream(g) || app.follows(g) || (g.sport != .college && g.sport != .soccer) || LeagueRank.of(g.league) < 14 }
            let on = sorted(all.filter { $0.state == .live })
            live = on.filter(matters); rest = on.filter { !matters($0) }
            let cal = Calendar.current
            let next = all.filter { $0.state == .before && $0.start.timeIntervalSinceNow > -4 * 3600 && (pick != "All" || matters($0)) }
                .sorted { ($0.start, key($0)[2], $0.id) < ($1.start, key($1)[2], $1.id) }
            let today = next.filter { cal.isDateInToday($0.start) || $0.start < Date() }
            let tomorrow = next.filter { cal.isDateInTomorrow($0.start) }
            let far = pick == "All" ? [] : next.filter { $0.start > Date() && !cal.isDateInToday($0.start) && !cal.isDateInTomorrow($0.start) }
            let done = sorted(all.filter { $0.state == .over && matters($0) })
            if !today.isEmpty { sections.append(("Later today", today)) }
            if !tomorrow.isEmpty { sections.append(("Tomorrow", tomorrow)) }
            if !far.isEmpty { sections.append(("Coming up", far)) }
            if !done.isEmpty { sections.append(("Finished", done)) }
        }
    }
}

struct GameCard: View {
    @Environment(AppModel.self) private var app
    let game: Game

    var body: some View {
        let can = app.hasStream(game)
        Button { app.sheet = game } label: {
            Group {
                if let a = game.a, let b = game.b {
                    HStack(spacing: 0) {
                        side(a)
                        points(app.score(game.scoreA))
                        middle(can)
                        points(app.score(game.scoreB))
                        side(b)
                    }
                    .padding(.horizontal, 8)
                } else {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(game.league).font(.body(13)).foregroundStyle(Color(hex: 0xD5DADD))
                            Text(game.title).font(.head(24)).foregroundStyle(Color.ink).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                            Text(game.clock).font(.body(13, .semibold)).foregroundStyle(Color.accent)
                        }
                        Spacer()
                        button(can)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 112)
            .background(TeamGradient(game: game))
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.press)
        .contextMenu { FollowMenu(game: game) }
    }

    private func side(_ t: Team) -> some View {
        VStack(spacing: 5) {
            TeamLogo(team: t, size: 46)
            HStack(spacing: 3) {
                if app.follows(t) { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Color.accent).accessibilityLabel("Following") }
                Text(t.short).font(.body(14, .semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(width: 92)
    }

    private func points(_ s: String) -> some View {
        Text(s.isEmpty ? "–" : s).font(.head(34)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
            .contentTransition(.numericText())
    }

    private func middle(_ can: Bool) -> some View {
        VStack(spacing: 4) {
            Text(game.league).font(.body(12)).foregroundStyle(Color(hex: 0xD5DADD)).lineLimit(1).minimumScaleFactor(0.7)
            button(can)
            Text(game.clock).font(.body(13, .semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(width: 88)
    }

    @ViewBuilder private func button(_ can: Bool) -> some View {
        if can {
            Button { watch(game, app) } label: { PlayDisc() }.buttonStyle(.press).accessibilityLabel("Watch \(game.name)")
        } else {
            Text("No channel\nfound").font(.body(13, .semibold)).foregroundStyle(Color(hex: 0xD5DADD)).multilineTextAlignment(.center).frame(height: 48)
        }
    }
}

/// Plays the best channel, or lets the user choose when automatic linking is off.
@MainActor func watch(_ g: Game, _ app: AppModel) {
    let s = app.streams(g)
    guard let best = s.first, app.prefs.autoLink else { app.sheet = g; return }
    app.sheet = nil
    app.player.play(best, game: g, options: s)
}

private struct FollowMenu: View {
    @Environment(AppModel.self) private var app
    let game: Game
    var body: some View {
        ForEach([game.a, game.b].compactMap { $0 }) { t in
            Button { app.toggle(t) } label: { Label(app.follows(t) ? "Stop following \(t.short)" : "Follow \(t.short)", systemImage: app.follows(t) ? "star.slash" : "star") }
        }
    }
}

struct LaterRow: View {
    @Environment(AppModel.self) private var app
    let game: Game

    private var time: String {
        if game.state == .over { return "\(app.score(game.scoreA))–\(app.score(game.scoreB))" }
        let c = Calendar.current
        if !c.isDateInToday(game.start) && !c.isDateInTomorrow(game.start) { return game.start.formatted(.dateTime.month(.abbreviated).day()) }
        return game.start.formatted(date: .omitted, time: .shortened)
    }

    var body: some View {
        let n = app.links.games[game.id]?.count ?? 0
        HStack(spacing: 10) {
            Button { app.sheet = game } label: {
                HStack(spacing: 10) {
                    Text(time).font(.head(20, .semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.7).frame(width: 66, alignment: .leading)
                    if let a = game.a, let b = game.b {
                        HStack(spacing: 4) { TeamLogo(team: a, size: 26); TeamLogo(team: b, size: 26) }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(game.name).font(.body(16, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                        Text(game.state == .over ? game.league : n > 0 ? "\(game.league), \(n) channel\(n == 1 ? "" : "s") ready" : game.league)
                            .font(.body(13)).foregroundStyle(Color.soft).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .contextMenu { FollowMenu(game: game) }
            if game.state == .before { RemindButton(game: game) }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Color.rule.frame(height: 1) }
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
                .frame(width: 44, height: 44).background(Color.chip, in: Circle())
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
        .background(TeamGradient(game: game))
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
