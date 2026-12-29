import SwiftUI
import SlateCore

struct SportsView: View {
    enum Section: String, CaseIterable { case mine = "My Sports", all = "All Events", following = "Following", networks = "Networks" }
    @Environment(AppModel.self) private var app
    @State private var query = ""
    @State private var spin = false

    var body: some View {
        @Bindable var app = app
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 0) {
                    Text("Slate").font(.head(32)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    IconButton("arrow.clockwise", "Refresh") {
                        withAnimation(.easeInOut(duration: 0.7)) { spin.toggle() }
                        Task { await app.refreshGames(force: true) }
                    }
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    IconButton("slider.horizontal.3", "Settings") { app.showSettings = true }
                }
                .padding(.leading, 16).padding(.trailing, 6)

                HStack(spacing: 0) {
                    Chips(items: Section.allCases, label: { $0.rawValue }, pick: $app.section)
                    IconButton(app.prefs.hideScores ? "eye.slash.fill" : "eye.fill", app.prefs.hideScores ? "Show scores" : "Hide scores") { app.prefs.hideScores.toggle() }
                        .padding(.trailing, 6)
                }

                if app.section == .mine || app.section == .all { search }
                if let p = app.playlists.first(where: { $0.on && !$0.error.isEmpty }) { Note("\(p.name): \(p.error) Slate is using the channels it saved before.").padding(.horizontal, 16) }
                if app.syncing && app.channels.isEmpty { Note("\(app.syncStep). The first time can take a minute.").padding(.horizontal, 16) }
                if !app.gamesError.isEmpty { Note(app.gamesError).padding(.horizontal, 16) }

                switch app.section {
                case .mine: if query.isEmpty { MySports() } else { Results(query: query) }
                case .all: AllEvents(query: query)
                case .following: FollowingPage()
                case .networks: NetworksPage()
                }
            }
            .padding(.top, 4).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await app.refreshGames(force: true) }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                if !Task.isCancelled { await app.refreshGames() }
            }
        }
    }

    private var search: some View {
        HStack(spacing: 8) {
            TextField("", text: $query, prompt: Text("Search games, teams, leagues…").foregroundStyle(Color.soft))
                .font(.body(17, .semibold)).foregroundStyle(Color.ink).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
            if query.isEmpty { Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.soft) }
            else { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 19)).foregroundStyle(Color.soft).frame(width: 44, height: 44) }.accessibilityLabel("Clear search") }
        }
        .padding(.leading, 18).padding(.trailing, query.isEmpty ? 18 : 4).frame(height: 54)
        .background(Color.chip, in: Capsule()).overlay(Capsule().strokeBorder(Color(hex: 0x303032), lineWidth: 1))
        .padding(.horizontal, 16)
    }
}

// MARK: - Cards

func when(_ g: Game) -> String {
    let c = Calendar.current
    let t = g.start.formatted(date: .omitted, time: .shortened)
    if c.isDateInToday(g.start) { return "Today \(t)" }
    if c.isDateInTomorrow(g.start) { return "Tomorrow \(t)" }
    if c.isDateInYesterday(g.start) { return "Yesterday" }
    return g.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
}

/// The time, the clock of a live game, or the final result.
struct TimeTag: View {
    let game: Game
    var body: some View {
        HStack(spacing: 5) {
            if game.state == .live { Circle().fill(Color(hex: 0xFF453A)).frame(width: 7, height: 7) }
            Text(game.state == .before ? when(game) : game.clock.isEmpty ? "Live" : game.clock).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.head(16.5)).foregroundStyle(Color.ink)
    }
}

/// The big sliding cards at the top.
struct Hero: View {
    @Environment(AppModel.self) private var app
    let games: [Game]
    @State private var page: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 10) {
                ForEach(games) { g in card(g).containerRelativeFrame(.horizontal).id(g.id) }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $page)
        .frame(height: 196)
    }

    private func card(_ g: Game) -> some View {
        Button { app.sheet = g } label: {
            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    LeagueLogo(league: g.info, size: 24)
                    Text((app.follows(g) ? "Your teams · " : "") + g.info.name).font(.head(17)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 6)
                    TimeTag(game: g).padding(.horizontal, 8).frame(height: 24).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                }
                Spacer(minLength: 4)
                if let a = g.a, let b = g.b {
                    HStack(alignment: .center, spacing: 0) {
                        side(a)
                        Text(g.state == .before ? "v" : "\(app.score(g.scoreA))–\(app.score(g.scoreB))").font(.head(g.state == .before ? 26 : 36)).foregroundStyle(Color.ink)
                            .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText()).frame(width: 96)
                        side(b)
                    }
                } else {
                    Text(g.title).font(.head(28)).foregroundStyle(Color.ink).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    Image(systemName: "play.tv").font(.system(size: 14, weight: .semibold))
                    Text(tv(g)).font(.body(14, .semibold)).lineLimit(1)
                    Spacer(minLength: 6)
                    if g.state == .live && app.hasStream(g) {
                        Button { watch(g, app) } label: {
                            Label("Watch", systemImage: "play.fill").font(.body(14, .semibold)).foregroundStyle(Color.onAccent).padding(.horizontal, 14).frame(height: 34).background(Color.accent, in: Capsule())
                        }.buttonStyle(.press).accessibilityLabel("Watch \(g.name)")
                    } else if games.count > 1 {
                        HStack(spacing: 5) { ForEach(games) { x in Circle().fill(.white.opacity(x.id == g.id ? 1 : 0.4)).frame(width: 6, height: 6) } }.accessibilityHidden(true)
                    }
                }
                .foregroundStyle(Color(hex: 0xE4E6EA))
            }
            .padding(14)
            .frame(height: 196)
            .background(TeamGradient(game: g, big: true))
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.press)
        .contextMenu { FollowMenu(game: g) }
    }

    private func side(_ t: Team) -> some View {
        VStack(spacing: 8) {
            TeamLogo(team: t, size: 58)
            HStack(spacing: 5) {
                Text(t.short).font(.head(19)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.7)
                if app.follows(t) { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Color.accent).accessibilityLabel("Following") }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func tv(_ g: Game) -> String {
        let n = app.links.games[g.id]?.count ?? 0
        if n > 0 { return "\(n) channel\(n == 1 ? "" : "s") ready" }
        return g.broadcasts.isEmpty ? "No channel yet" : g.broadcasts.prefix(3).joined(separator: ", ")
    }
}

/// The smaller cards that slide sideways.
struct GameCard: View {
    @Environment(AppModel.self) private var app
    let game: Game
    var width: CGFloat? = 246

    var body: some View {
        Button { app.sheet = game } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    LeagueLogo(league: game.info, size: 18)
                    Text(width == nil ? game.info.name : game.info.tag).font(.head(15)).foregroundStyle(Color(hex: 0xA6A9AE)).lineLimit(1)
                    Spacer(minLength: 4)
                    TimeTag(game: game)
                }
                if let a = game.a, let b = game.b {
                    row(a, game.scoreA)
                    row(b, game.scoreB)
                } else {
                    Text(game.title).font(.head(20)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading).frame(height: 57, alignment: .topLeading)
                }
                HStack {
                    Text(status).font(.body(14, .semibold)).foregroundStyle(app.hasStream(game) ? Color(hex: 0xDADCE0) : Color(hex: 0x8D9196)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    if game.state == .live && app.hasStream(game) {
                        Button { watch(game, app) } label: { PlayDisc(size: 40) }.buttonStyle(.press).accessibilityLabel("Watch \(game.name)")
                    } else if game.state == .before { RemindButton(game: game) }
                }
                .frame(height: 40)
            }
            .padding(12)
            .frame(width: width).frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .background(TeamGradient(game: game))
            .clipShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.press)
        .contextMenu { FollowMenu(game: game) }
    }

    private var status: String {
        if game.state == .over { return "Finished" }
        let n = app.links.games[game.id]?.count ?? 0
        if n > 0 { return "\(n) channel\(n == 1 ? "" : "s") ready" }
        // Event channels only appear around game day, so say nothing too early.
        return game.start.timeIntervalSinceNow > 86400 ? game.broadcasts.prefix(2).joined(separator: ", ") : "Not on your channels"
    }

    private func row(_ t: Team, _ score: String) -> some View {
        HStack(spacing: 9) {
            TeamLogo(team: t, size: 24)
            Text(t.short).font(.body(17, .semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
            if app.follows(t) { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Color.accent).accessibilityLabel("Following") }
            Spacer(minLength: 4)
            if game.state != .before { Text(app.score(score)).font(.head(22)).foregroundStyle(Color.ink).contentTransition(.numericText()) }
        }
        .frame(height: 24)
    }
}

struct Shelf: View {
    let games: [Game]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 10) { ForEach(games) { GameCard(game: $0) } }.scrollTargetLayout()
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .frame(height: 157)
    }
}

// MARK: - My Sports

private struct MySports: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let pool = app.pool
        let rows = app.prefs.sections.flatMap(\.items).map { ($0, Array(app.games(for: $0, in: pool).prefix(12))) }
        let main = Self.mix(rows.map(\.1), app)
        let hero = Self.hero(main, app)
        LazyVStack(alignment: .leading, spacing: 16) {
            if !hero.isEmpty { Hero(games: hero) }
            if app.prefs.following.isEmpty {
                Note("Follow a team or league and its games show up here.").padding(.horizontal, 16)
                Button { app.section = .following } label: { Text("Pick your teams").font(.body(16, .semibold)).foregroundStyle(Color.ink).outlined(true) }.buttonStyle(.press).padding(.horizontal, 16)
            } else if main.isEmpty {
                Note(app.gamesLoaded ? "No games coming up for what you follow." : "Loading games.").padding(.horizontal, 16)
            } else {
                Title("Live & Upcoming")
                Shelf(games: main)
            }
            ForEach(rows.filter { $0.0.kind == .team || !$0.1.isEmpty }, id: \.0.id) { f, g in
                Strip(follow: f, games: g)
                if !g.isEmpty { Shelf(games: g) }
            }
        }
        .onChange(of: hero.first?.id, initial: true) { _, _ in warm(hero) }
        .onChange(of: app.links.games.count) { _, _ in warm(hero) }
    }

    private func warm(_ l: [Game]) {
        guard app.prefs.warm, !app.player.open, let g = l.first(where: { $0.state == .live && app.follows($0) }), let c = app.streams(g).first else { return }
        app.player.warm(c)
    }

    private static func mix(_ rows: [[Game]], _ app: AppModel) -> [Game] {
        var seen = Set<String>()
        let all = rows.flatMap { $0 }.filter { seen.insert($0.id).inserted && $0.state != .over }
        return Array(all.map { g in ((g.state == .live ? 0 : 1, app.follows(g) ? 0 : 1, app.hasStream(g) ? 0 : 1), g) }
            .sorted { x, y in
                if x.0.0 != y.0.0 { return x.0.0 < y.0.0 }
                // Live games you can watch come first. Coming games go by time.
                if x.0.0 == 0 && (x.0.1, x.0.2) != (y.0.1, y.0.2) { return (x.0.1, x.0.2) < (y.0.1, y.0.2) }
                return (x.1.start, LeagueRank.of(x.1), x.1.id) < (y.1.start, LeagueRank.of(y.1), y.1.id)
            }.map(\.1).prefix(20))
    }

    static func hero(_ l: [Game], _ app: AppModel) -> [Game] {
        let near = l.filter { $0.state == .live || $0.start.timeIntervalSinceNow < 36 * 3600 }
        let mine = near.filter(app.follows)
        return Array((mine + near.filter { g in !mine.contains { $0.id == g.id } }.sorted { ($0.state == .live ? 0 : 1, LeagueRank.of($0), $0.start) < ($1.state == .live ? 0 : 1, LeagueRank.of($1), $1.start) }).prefix(5))
    }
}

struct Title: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.head(21)).foregroundStyle(Color.ink).padding(.horizontal, 16).accessibilityAddTraits(.isHeader) }
}

/// "Man City, 2nd in Premier League, W D D W W" with a way to the table.
private struct Strip: View {
    @Environment(AppModel.self) private var app
    let follow: Follow
    let games: [Game]

    private var table: TableLeague? { follow.team.flatMap(app.table) ?? follow.league.flatMap(TableLeague.of) }
    private var detail: String {
        if let t = follow.team {
            var p: [String] = []
            if let (l, n) = app.place(t) { p.append("\(Self.ordinal(n)) in \(l.name)") }
            if let r = app.results[t.id], !r.isEmpty { p.append(r.map(String.init).joined(separator: " ")) }
            return p.isEmpty ? t.name : p.joined(separator: " · ")
        }
        let live = games.filter { $0.state == .live }.count, today = games.filter { Calendar.current.isDateInToday($0.start) }.count
        if live > 0 { return "\(live) live now" }
        return today > 0 ? "\(today) game\(today == 1 ? "" : "s") today" : "Next games"
    }
    static func ordinal(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .ordinal; f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    var body: some View {
        HStack(spacing: 11) {
            FollowBadge(follow: follow, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(follow.title).font(.head(20)).foregroundStyle(Color.ink).lineLimit(1)
                Text(detail).font(.body(14, .semibold)).foregroundStyle(Color(hex: 0xC9CCD1)).lineLimit(1).minimumScaleFactor(0.75)
            }
            Spacer(minLength: 4)
            if let table {
                Button { app.tablePick = table.path; app.tab = .tables } label: {
                    HStack(spacing: 6) { Text("Table").font(.head(17.5)); Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)) }
                        .foregroundStyle(Color.ink).padding(.horizontal, 14).frame(height: 40).background(.black.opacity(0.3), in: Capsule())
                }.buttonStyle(.press).accessibilityLabel("Table of \(table.name)")
            }
        }
        .padding(.leading, 12).padding(.trailing, 10).frame(height: 60)
        .background(FollowBack(follow: follow))
        .padding(.horizontal, 16)
    }
}

private struct FollowBadge: View {
    let follow: Follow
    let size: CGFloat
    var body: some View {
        if let t = follow.team { TeamLogo(team: t, size: size) }
        else if let l = follow.league { LeagueLogo(league: l, size: size) }
        else { RoundedRectangle(cornerRadius: size * 0.22).fill(Color(hex: 0x303235)).frame(width: size, height: size).overlay(Image(systemName: "text.magnifyingglass").foregroundStyle(Color.ink)) }
    }
}

private struct FollowBack: View {
    @Environment(AppModel.self) private var app
    let follow: Follow
    var body: some View {
        LinearGradient(colors: [follow.team.map(app.color) ?? .card, .card], startPoint: .leading, endPoint: .trailing).clipShape(RoundedRectangle(cornerRadius: 26))
    }
}

// MARK: - All Events

private struct Results: View {
    @Environment(AppModel.self) private var app
    let query: String
    var body: some View {
        let w = Words.words(query)
        let l = app.pool.filter { $0.matches(w) }.sorted { ($0.state == .live ? 0 : 1, $0.start, $0.id) < ($1.state == .live ? 0 : 1, $1.start, $1.id) }.prefix(60)
        LazyVStack(spacing: 10) {
            if l.isEmpty { Note("No game found for “\(query)”.") }
            ForEach(l) { GameCard(game: $0, width: nil) }
        }
        .padding(.horizontal, 16)
        .task { app.everything = true; await app.refreshGames() }
    }
}

private struct AllEvents: View {
    @Environment(AppModel.self) private var app
    let query: String
    @State private var kind = "All"
    @State private var day = 0
    @State private var open = Set<String>()
    @State private var edit = false
    @State private var page: League?

    private static let offsets = Array(-1...6)
    private static let kinds = ["All"] + Kind.allCases.flatMap { $0 == .soccer ? [$0.rawValue, "NWSL"] : $0 == .basketball ? [$0.rawValue, "WNBA"] : [$0.rawValue] }
    /// The list holds the leagues the user follows. Searching or having none looks at everything.
    private func listed(_ l: League) -> Bool {
        if app.prefs.hiddenLeagues.contains(l.id) { return false }
        return app.follows(l) || app.prefs.otherLeagues || app.prefs.leagues.isEmpty || kind == l.name
    }
    private func date(_ i: Int) -> Date { Calendar.current.date(byAdding: .day, value: i, to: Date())! }
    private func label(_ i: Int) -> String {
        switch i {
        case -1: return "Yesterday"
        case 0: return "Today"
        case 1: return "Tomorrow"
        default: return date(i).formatted(.dateTime.weekday(.abbreviated).day())
        }
    }

    private struct Block: Identifiable { let league: League; let games: [Game]; var id: String { league.id } }

    var body: some View {
        let all = app.day(date(day))
        let words = Words.words(query)
        let list = (all ?? []).filter { (kind == "All" || $0.kind.rawValue == kind || $0.info.name == kind) && (!words.isEmpty || app.follows($0) || listed($0.info)) && (words.isEmpty || $0.matches(words)) }
        let blocks = Self.blocks(list, app)
        let shown = blocks
        LazyVStack(alignment: .leading, spacing: 14) {
            Chips(items: Self.kinds, label: { k in k == "WNBA" ? "🏀 WNBA" : k == "NWSL" ? "⚽️ NWSL" : Kind(rawValue: k).map { "\($0.emoji) \(k)" } ?? k }, pick: $kind)
            Chips(items: Self.offsets, label: label, pick: $day)
            let hero = Self.hero(list, app)
            if !hero.isEmpty && words.isEmpty { Hero(games: hero).id("\(kind)\(day)") }
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Leagues").font(.head(21)).foregroundStyle(Color.ink)
                    Text("Showing \(shown.count) league\(shown.count == 1 ? "" : "s")").font(.body(14, .semibold)).foregroundStyle(Color.soft)
                }
                Spacer()
                Button("Edit list") { edit = true }.frame(minHeight: 44)
                Button(open.isEmpty ? "Open all" : "Close all") { withAnimation(.easeOut(duration: 0.2)) { open = open.isEmpty ? Set(shown.map(\.id)) : [] } }.frame(minHeight: 44)
            }
            .font(.body(16, .semibold)).foregroundStyle(Color.ink).buttonStyle(.press).padding(.horizontal, 16)
            if all == nil { ProgressView().tint(.white).frame(maxWidth: .infinity).padding(30) }
            else if shown.isEmpty { Note(words.isEmpty ? "No games in your leagues on this day. Tap Edit list to see other leagues." : "No game found for “\(query)”.").padding(.horizontal, 16) }
            ForEach(shown) { b in
                let isOpen = open.contains(b.id) || !words.isEmpty
                LeagueRow(league: b.league, count: b.games.count, live: b.games.filter { $0.state == .live }.count, open: isOpen) {
                    withAnimation(.easeOut(duration: 0.2)) { if open.contains(b.id) { open.remove(b.id) } else { open.insert(b.id) } }
                } more: { page = b.league }
                if isOpen { ForEach(b.games) { GameCard(game: $0, width: nil).padding(.horizontal, 16) } }
            }
        }
        .task(id: day) { await app.loadDay(date(day)) }
        .sheet(isPresented: $edit) { EditLeagues() }
        #if targetEnvironment(simulator)
        .onAppear { edit = Demo.wants("Edit list") }
        #endif
        .sheet(item: $page) { l in LeaguePage(league: l, games: blocks.first { $0.id == l.id }?.games ?? []) }
    }

    private static func blocks(_ l: [Game], _ app: AppModel) -> [Block] {
        Dictionary(grouping: l, by: { $0.info.id }).values.map { g in
            Block(league: g[0].info, games: g.sorted { ($0.state == .live ? 0 : $0.state == .before ? 1 : 2, app.hasStream($0) ? 0 : 1, $0.start, $0.id) < ($1.state == .live ? 0 : $1.state == .before ? 1 : 2, app.hasStream($1) ? 0 : 1, $1.start, $1.id) })
        }
        .sorted { x, y in
            let a = (app.follows(x.league) ? 0 : 1, LeagueRank.of(x.games[0]), -x.games.count, x.league.name), b = (app.follows(y.league) ? 0 : 1, LeagueRank.of(y.games[0]), -y.games.count, y.league.name)
            return a < b
        }
    }

    private static func hero(_ l: [Game], _ app: AppModel) -> [Game] {
        func key(_ g: Game) -> (Int, Int, Int, Int) { (g.state == .live ? 0 : g.state == .before ? 1 : 2, app.follows(g) ? 0 : 1, app.follows(g.info) ? 0 : 1, LeagueRank.of(g)) }
        return Array(l.filter { $0.a != nil }.sorted { x, y in key(x) == key(y) ? (x.start, x.id) < (y.start, y.id) : key(x) < key(y) }.prefix(5))
    }
}

private struct LeagueRow: View {
    let league: League
    let count: Int
    let live: Int
    let open: Bool
    let flip: () -> Void
    let more: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            Button(action: flip) {
                HStack(spacing: 13) {
                    Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.soft).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 14)
                    LeagueLogo(league: league, size: 30)
                    Text(league.name).font(.head(19)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    if live > 0 { HStack(spacing: 4) { Circle().fill(Color(hex: 0xFF453A)).frame(width: 7, height: 7); Text("\(live) live").font(.body(13, .semibold)).foregroundStyle(Color.ink) } }
                    Text("\(count)").font(.body(15, .semibold)).foregroundStyle(Color.soft)
                }
                .padding(.leading, 18).frame(height: 60).contentShape(Rectangle())
            }.buttonStyle(.press).accessibilityHint(open ? "Closes the games" : "Opens the games")
            Button(action: more) { Image(systemName: "chevron.right").font(.system(size: 16, weight: .bold)).foregroundStyle(Color.soft).frame(width: 52, height: 60) }
                .buttonStyle(.press).accessibilityLabel("More about \(league.name)")
        }
        .background(Color(hex: 0x161617), in: RoundedRectangle(cornerRadius: 26)).padding(.horizontal, 16)
    }
}

/// One league: follow it, its games on the day, and its table.
private struct LeaguePage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let league: League
    let games: [Game]
    var body: some View {
        let table = TableLeague.of(league)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    LeagueLogo(league: league, size: 44)
                    Text(league.name).font(.head(26)).foregroundStyle(Color.ink).lineLimit(2).minimumScaleFactor(0.8)
                    Spacer()
                    Star(on: app.follows(league), name: league.name) { app.toggle(league) }
                }
                .padding(.top, 24)
                ForEach(games) { g in GameLine(game: g) { dismiss(); Task { try? await Task.sleep(for: .milliseconds(450)); app.sheet = g } } }
                if let table {
                    ForEach(app.tables[table.path] ?? []) { g in
                        TableCard(group: g, league: table, titled: true).allowsHitTesting(false).padding(.horizontal, -8)
                    }
                }
            }
            .padding(16)
        }
        .background(Color.ground.ignoresSafeArea()).presentationDragIndicator(.visible)
        .task { if let table { await app.loadTable(table) } }
    }
}

private struct GameLine: View {
    @Environment(AppModel.self) private var app
    let game: Game
    let go: () -> Void
    var body: some View {
        Button(action: go) {
            HStack(spacing: 10) {
                if let a = game.a, let b = game.b { TeamLogo(team: a, size: 26); TeamLogo(team: b, size: 26) }
                Text(game.name).font(.body(16, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                Spacer(minLength: 4)
                if game.state != .before && game.a != nil { Text("\(app.score(game.scoreA))–\(app.score(game.scoreB))").font(.head(18)).foregroundStyle(Color.ink) }
                TimeTag(game: game)
            }
            .padding(.horizontal, 12).frame(height: 50).background(Color.card, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.press)
    }
}

struct Star: View {
    let on: Bool
    let name: String
    let go: () -> Void
    var body: some View {
        Button(action: go) { Image(systemName: on ? "star.fill" : "star").font(.system(size: 20, weight: .semibold)).foregroundStyle(on ? Color.accent : Color.soft).frame(width: 48, height: 48) }
            .buttonStyle(.press).accessibilityLabel(on ? "Stop following \(name)" : "Follow \(name)").sensoryFeedback(.selection, trigger: on)
    }
}

/// The leagues the user follows, by sport, with a switch for each.
private struct EditLeagues: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var pick = false

    var body: some View {
        @Bindable var app = app
        let groups = app.prefs.sections.map { ($0.title, $0.items.compactMap(\.league)) }.filter { !$0.1.isEmpty }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("The leagues you follow. Turn one off to keep it out of All Events.").font(.body(15)).foregroundStyle(Color.soft)
                    ForEach(groups, id: \.0) { title, leagues in
                        SportHeading(title).padding(.top, 22).padding(.bottom, 4)
                        ForEach(leagues) { l in
                            Toggle(isOn: Binding(get: { !app.prefs.hiddenLeagues.contains(l.id) }, set: { on in if on { app.prefs.hiddenLeagues.remove(l.id) } else { app.prefs.hiddenLeagues.insert(l.id) } })) {
                                HStack(spacing: 12) { LeagueLogo(league: l, size: 30); Text(l.name).font(.body(16, .semibold)).foregroundStyle(Color.ink) }
                            }.tint(.switchOn).frame(height: 54)
                        }
                    }
                    Button { pick = true } label: { Text("Follow more leagues").font(.body(16, .semibold)).foregroundStyle(Color.ink).outlined(true) }.buttonStyle(.press).padding(.top, 18)
                    Color.rule.frame(height: 1).padding(.vertical, 18)
                    Toggle(isOn: $app.prefs.otherLeagues) { RowText(title: "Show other leagues too", detail: "Adds every league that has a game that day") }.tint(.switchOn)
                }.padding(16)
            }
            .page("Edit league list")
            .toolbar { Button("Done") { dismiss() }.font(.body(17, .semibold)) }
        }
        .tint(.accent)
        .sheet(isPresented: $pick) { PickTeams() }
    }
}

struct SportHeading: View {
    let title: String
    init(_ t: String) { title = t }
    var body: some View {
        HStack(spacing: 8) {
            Text(Kind(rawValue: title)?.emoji ?? "🔎").font(.system(size: 17)).accessibilityHidden(true)
            Text(title).font(.head(21)).foregroundStyle(Color.ink)
        }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Following

private struct FollowingPage: View {
    @Environment(AppModel.self) private var app
    @State private var pick = false
    @State private var naming = false
    @State private var excluding = false
    @State private var text = ""

    var body: some View {
        let list = app.prefs.following
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Pick your teams") { pick = true }
                    chip("Follow a name") { text = ""; naming = true }
                    chip("Exclude a title…") { text = ""; excluding = true }
                }.padding(.horizontal, 16)
            }
            .padding(.bottom, 4)
            if list.isEmpty { Note("You don't follow anything yet. Pick your teams and leagues to fill My Sports.").padding(.horizontal, 16) }
            ForEach(app.prefs.sections, id: \.title) { section in
                SportHeading(section.title).padding(.horizontal, 16).padding(.top, 10)
                ForEach(section.items) { row($0) }
            }
            if !app.prefs.excludes.isEmpty {
                Title("Excluded").padding(.top, 10)
                Flow(items: app.prefs.excludes, on: { _ in false }, detail: { _ in "✕" }) { x in app.prefs.excludes.removeAll { $0 == x } }.padding(.horizontal, 16)
            }
        }
        .sheet(isPresented: $pick) { PickTeams() }
        #if targetEnvironment(simulator)
        .onAppear { pick = Demo.wants("Pick teams") }
        #endif
        .alert("Follow a name", isPresented: $naming) {
            TextField("Copa America, Verstappen, …", text: $text)
            Button("Follow") { let t = text.trimmingCharacters(in: .whitespaces); if !t.isEmpty && !list.contains(where: { $0.id == t }) { app.prefs.following.append(Follow(name: t)) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Every game with this name goes into My Sports.") }
        .alert("Exclude a title", isPresented: $excluding) {
            TextField("Women, U21, friendly, …", text: $text)
            Button("Exclude") { let t = text.trimmingCharacters(in: .whitespaces); if !t.isEmpty && !app.prefs.excludes.contains(t) { app.prefs.excludes.append(t) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Games with these words are left out everywhere.") }
    }

    private func row(_ f: Follow) -> some View {
        HStack(spacing: 12) {
            FollowBadge(follow: f, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.title).font(.head(20)).foregroundStyle(Color.ink).lineLimit(1)
                Text(f.team.map { app.table($0)?.name ?? "Team" } ?? (f.league == nil ? "Any game with this name" : "League")).font(.body(14, .semibold)).foregroundStyle(Color(hex: 0xB4B7BC)).lineLimit(1)
            }
            Spacer()
            Menu {
                Button { move(f, by: -999) } label: { Label("Move to the top", systemImage: "arrow.up.to.line") }
                Button { move(f, by: -1) } label: { Label("Move up", systemImage: "arrow.up") }
                Button { move(f, by: 1) } label: { Label("Move down", systemImage: "arrow.down") }
            } label: { Image(systemName: "equal").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.soft).frame(width: 44, height: 48) }
                .accessibilityLabel("Move \(f.title)")
            Star(on: true, name: f.title) { withAnimation(.easeOut(duration: 0.2)) { app.toggle(f) } }
        }
        .padding(.leading, 13).padding(.trailing, 6).frame(height: 68)
        .background(FollowBack(follow: f))
        .draggable(f.id)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first, let from = app.prefs.following.first(where: { $0.id == id }), let to = app.prefs.following.firstIndex(where: { $0.id == f.id }) else { return false }
            move(from, to: to)
            return true
        }
        .padding(.horizontal, 16)
    }

    private func chip(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(.body(16, .semibold)).foregroundStyle(Color.soft).outlined(false) }.buttonStyle(.press)
    }
    private func move(_ f: Follow, to i: Int) {
        withAnimation(.easeOut(duration: 0.2)) {
            guard let from = app.prefs.following.firstIndex(where: { $0.id == f.id }) else { return }
            var l = app.prefs.following
            l.remove(at: from); l.insert(f, at: min(max(0, i), l.count))
            app.prefs.following = l
        }
    }
    /// Moves inside its own sport.
    private func move(_ f: Follow, by d: Int) {
        let group = app.prefs.following.filter { $0.section == f.section }
        guard let i = group.firstIndex(where: { $0.id == f.id }) else { return }
        let other = group[min(max(0, i + d), group.count - 1)]
        if other.id != f.id, let to = app.prefs.following.firstIndex(where: { $0.id == other.id }) { move(f, to: to) }
    }
}

private struct PickTeams: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var open = ""
    @State private var sport = "All"

    var body: some View {
        let q = Words.fold(query).trimmingCharacters(in: .whitespaces)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    TextField("", text: $query, prompt: Text("Find a team or league").foregroundStyle(Color.soft)).font(.body(16, .semibold)).foregroundStyle(Color.ink).autocorrectionDisabled()
                        .padding(.horizontal, 16).frame(height: 48).background(Color.chip, in: Capsule()).padding(.bottom, 6)
                    Chips(items: ["All"] + Kind.allCases.map(\.rawValue), label: { k in Kind(rawValue: k).map { "\($0.emoji) \(k)" } ?? k }, pick: $sport).padding(.horizontal, -16)
                    if !q.isEmpty {
                        ForEach(found(q)) { FollowRow(team: $0) }
                    }
                    ForEach(Kind.allCases.filter { sport == "All" || sport == $0.rawValue }) { k in
                        let leagues = League.all.filter { $0.kind == k && (q.isEmpty || Words.fold($0.name).contains(q)) }
                        if !leagues.isEmpty {
                            SportHeading(k.rawValue).padding(.top, 14)
                            ForEach(leagues) { row($0) }
                        }
                    }
                }.padding(16)
            }
            .scrollDismissesKeyboard(.immediately)
            .page("Pick your teams")
            .toolbar { Button("Done") { dismiss() }.font(.body(17, .semibold)) }
        }.tint(.accent)
        .task { for l in TableLeague.all { await app.loadTable(l) } }
    }

    @ViewBuilder private func row(_ l: League) -> some View {
        let table = TableLeague.of(l)
        HStack(spacing: 12) {
            Button {
                open = open == l.id ? "" : l.id
                if let table { Task { await app.loadTable(table) } }
            } label: {
                HStack(spacing: 12) {
                    LeagueLogo(league: l, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l.name).font(.body(17, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                        if table != nil { Text(open == l.id ? "Hide teams" : "Show teams").font(.body(13)).foregroundStyle(Color.soft) }
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.press).disabled(table == nil)
            Star(on: app.follows(l), name: l.name) { app.toggle(l) }
        }
        .padding(.leading, 12).frame(height: 58).background(Color.card, in: RoundedRectangle(cornerRadius: 20))
        if open == l.id, let table {
            ForEach((app.tables[table.path] ?? []).flatMap(\.rows).map(\.team).sorted { $0.name < $1.name }) { FollowRow(team: $0).padding(.leading, 12) }
        }
    }

    private func found(_ q: String) -> [Team] {
        var seen = Set<String>()
        return Array(app.tables.values.flatMap { $0.flatMap(\.rows).map(\.team) }.filter { Words.fold($0.name).contains(q) && seen.insert($0.id).inserted }.sorted { $0.name < $1.name }.prefix(30))
    }
}

// MARK: - Networks

private struct NetworksPage: View {
    @Environment(AppModel.self) private var app
    @State private var choose: SportNetwork?
    @State private var edit = false

    var body: some View {
        let mine = app.myNetworks
        let sections = mine.map(\.network.section).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        LazyVStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(mine.count) sports channels from your playlists").font(.body(15, .semibold)).foregroundStyle(Color.soft)
                Spacer()
                Button("Edit") { edit = true }.font(.body(15, .semibold)).foregroundStyle(Color.accent).frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            }
            if mine.isEmpty { Note("None of the sports channels Slate knows are in your playlists. Check your filters in Settings, or tap Edit to choose channels yourself.") }
            ForEach(sections, id: \.self) { s in
                Text(s).font(.body(17, .semibold)).foregroundStyle(Color(hex: 0xC4C7CC)).padding(.top, 8).accessibilityAddTraits(.isHeader)
                ForEach(mine.filter { $0.network.section == s }, id: \.network.id) { n, c in row(n, c) }
            }
        }
        .padding(.horizontal, 16)
        .sheet(item: $choose) { n in ChooseChannel(network: n) }
        .sheet(isPresented: $edit) { NetworkPicker() }
    }

    private func row(_ n: SportNetwork, _ c: [Channel]) -> some View {
        HStack(spacing: 0) {
            Button { if let first = c.first { app.player.play(first, game: nil, options: Array(c.prefix(12))) } } label: {
                HStack(spacing: 14) {
                    Picture(url: c.first?.logo ?? "", size: 44) {
                        RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0x303235)).overlay(Text(n.name.split(separator: " ").first.map(String.init) ?? "").font(.head(14)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.5).padding(3))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(n.name).font(.head(19)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
                        Text(c.first.flatMap(app.onNow)?.title ?? "No guide info").font(.body(14, .semibold)).foregroundStyle(Color.soft).lineLimit(1)
                        if let next = c.first.flatMap(app.next) {
                            Text("\(next.start.formatted(date: .omitted, time: .shortened))  \(next.title)").font(.body(13)).foregroundStyle(Color.soft).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }.buttonStyle(.press)
            if c.count > 1 {
                Button { choose = n } label: { Text("+\(c.count - 1) more").font(.body(14, .semibold)).foregroundStyle(Color.soft).padding(.horizontal, 10).frame(height: 48) }
                    .buttonStyle(.press).accessibilityLabel("\(c.count - 1) more channels for \(n.name)")
            }
        }
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 10).frame(minHeight: 68).background(Color.chip, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// The networks found in the playlists, all ticked at first.
struct NetworkPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var choose: SportNetwork?

    var body: some View {
        let all = SportNetwork.all.map { (network: $0, best: app.channels($0).first) }
        let found = all.filter { $0.best != nil }, missing = all.filter { $0.best == nil }
        let sections = found.map(\.network.section).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if app.syncing || !app.loaded { Note(app.syncStep.isEmpty ? "Loading your channels." : app.syncStep + ".") }
                    Text("Found \(found.count) of \(all.count)").font(.head(34)).foregroundStyle(Color.ink)
                    Text("These are the English channels known to show your sports. Untick any you don't want in Networks.").font(.body(15)).foregroundStyle(Color.soft)
                    ForEach(sections, id: \.self) { s in
                        title(s)
                        ForEach(found.filter { $0.network.section == s }, id: \.network.id) { n, c in
                            let on = !app.prefs.networksOff.contains(n.id)
                            Button { if on { app.prefs.networksOff.insert(n.id) } else { app.prefs.networksOff.remove(n.id) } } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(on ? Color.accent : Color.soft)
                                    text(n.name, c?.name ?? "")
                                    Text(c?.quality.label ?? "").font(.body(13)).foregroundStyle(Color.soft)
                                }
                                .padding(.horizontal, 14).frame(minHeight: 58).background(Color.card, in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.press).accessibilityAddTraits(on ? .isSelected : []).sensoryFeedback(.selection, trigger: on)
                        }
                    }
                    if !missing.isEmpty {
                        title("Not found")
                        ForEach(missing, id: \.network.id) { n, _ in
                            Button { choose = n } label: {
                                HStack { text(n.name, ""); Text("Choose").font(.body(14, .semibold)).foregroundStyle(Color.accent) }
                                    .padding(.horizontal, 14).frame(minHeight: 50).background(Color.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
                            }.buttonStyle(.press)
                        }
                    }
                }.padding(16)
            }
            .page("Your networks")
            .toolbar { Button("Done") { dismiss() }.font(.body(17, .semibold)) }
            .sheet(item: $choose) { n in ChooseChannel(network: n) }
        }.tint(.accent)
    }
    private func title(_ s: String) -> some View { Text(s).font(.body(17, .semibold)).foregroundStyle(Color(hex: 0xC4C7CC)).padding(.top, 12).accessibilityAddTraits(.isHeader) }
    private func text(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(a).font(.body(16, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
            if !b.isEmpty { Text(b).font(.body(13)).foregroundStyle(Color.soft).lineLimit(1) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// All channels that fit a network, or a search when none was found.
private struct ChooseChannel: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let network: SportNetwork
    @State private var query = ""

    var body: some View {
        let w = Words.words(query)
        let fit = app.channels(network)
        let list = w.isEmpty ? fit : Array(app.allowed.lazy.filter { c in let n = Words.fold(c.name); return w.allSatisfy { n.contains($0) } }.prefix(100))
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    TextField("", text: $query, prompt: Text("Search all your channels").foregroundStyle(Color.soft)).font(.body(16, .semibold)).foregroundStyle(Color.ink).autocorrectionDisabled()
                        .padding(.horizontal, 16).frame(height: 48).background(Color.chip, in: Capsule()).padding(.bottom, 6)
                    Text("Tap to watch. The star makes a channel the first choice for \(network.name).").font(.body(14)).foregroundStyle(Color.soft)
                    ForEach(list) { c in
                        HStack(spacing: 4) {
                            Button { dismiss(); app.player.play(c, game: nil, options: fit.contains(c) ? Array(fit.prefix(12)) : [c]) } label: {
                                HStack {
                                    Text(c.name).font(.body(16, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                                    Spacer()
                                    Text(c.quality.label).font(.body(13)).foregroundStyle(Color.soft)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.press)
                            Star(on: app.prefs.networks[network.id] == c.id, name: c.name) { app.prefs.networks[network.id] = app.prefs.networks[network.id] == c.id ? nil : c.id }
                        }
                        .padding(.leading, 14).frame(height: 54).background(Color.card, in: RoundedRectangle(cornerRadius: 16))
                    }
                }.padding(16)
            }
            .page(network.name)
            .toolbar { Button("Done") { dismiss() }.font(.body(17, .semibold)) }
        }.tint(.accent)
    }
}
