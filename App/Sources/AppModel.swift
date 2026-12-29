import SwiftUI
import UserNotifications
import SlateCore

/// How a channel started last time.
struct Start: Codable { var ms: Int; var engine: Engine }
enum Engine: String, Codable { case apple, vlc }

@MainActor @Observable
final class AppModel {
    // Saved
    var prefs: Prefs { didSet { if prefs != oldValue { prefsChanged(oldValue) } } }
    var playlists: [Playlist] { didSet { Disk.save("playlists.json", playlists) } }
    private(set) var starts: [String: Start] = [:]
    private(set) var hosts: [String: Engine] = [:]

    // Channels
    private(set) var channels: [Channel] = []
    private(set) var allowed: [Channel] = []
    private(set) var sports: [Channel] = []
    private(set) var languages: [(name: String, count: Int)] = []
    private(set) var countries: [(name: String, count: Int)] = []
    @ObservationIgnored private var index: [String: Int] = [:]
    private(set) var loaded = false

    // Games
    private(set) var games: [Game] = []
    private(set) var links = Links()
    private(set) var gamesError = ""
    private(set) var gamesLoaded = false
    @ObservationIgnored private var feeds: [String: [Game]] = [:]
    @ObservationIgnored private var checked: [String: Date] = [:]
    @ObservationIgnored private var history: [(at: Date, games: [Game])] = []
    @ObservationIgnored private var latest: [Game] = []

    @ObservationIgnored var everything = false
    private(set) var ahead: [String: [Game]] = [:]
    private(set) var days: [String: [Game]] = [:]
    private(set) var schedules: [String: [Game]] = [:]
    /// The last five results of followed teams, in every competition.
    private(set) var results: [String: String] = [:]
    private(set) var colors: [String: [String]] = [:]
    private(set) var networks: [String: [String]] = [:]
    @ObservationIgnored private var dayTimes: [String: Date] = [:]
    @ObservationIgnored private var scheduleTimes: [String: Date] = [:]
    @ObservationIgnored private var aheadTime = Date.distantPast
    @ObservationIgnored private var colorsAsked = Set<String>()

    // Guide and tables
    @ObservationIgnored private var programmes: [Programme] = []
    private(set) var onAir: [String: String] = [:]
    private(set) var tables: [String: [TableGroup]] = [:]
    private(set) var form: [String: [String: [Character]]] = [:]
    /// The finished games behind a soccer table, for home, away and form.
    private(set) var seasons: [String: [SeasonGame]] = [:]
    /// The next opponent by team.
    private(set) var upNext: [String: [String: Team]] = [:]
    @ObservationIgnored private var seasonTimes: [String: Date] = [:]
    @ObservationIgnored private var tableTimes: [String: Date] = [:]

    // Screen
    var tab: Prefs.Tab
    var showSettings = false
    var sheet: Game?
    var tablePick = ""
    var section = SportsView.Section.mine
    private(set) var syncing = false
    private(set) var syncStep = ""
    let player = PlayerModel()

    init() {
        #if targetEnvironment(simulator)
        Demo.prepare()
        #endif
        var p = Disk.read("prefs.json").flatMap(Prefs.read) ?? Prefs()
        if !p.women {
            // Phones that had an earlier version get the two new sports once.
            p.women = true
            p.sports += [.wnba, .nwsl].filter { !p.sports.contains($0) }
            if p.seeded { p.following += League.starters([.wnba, .nwsl]).filter { l in !p.leagues.contains { $0.id == l.id } }.map(Follow.init) }
        }
        prefs = p
        playlists = Disk.json("playlists.json", [Playlist].self) ?? []
        tab = p.firstTab == .teams ? .games : p.firstTab
        starts = Disk.json("starts.json", [String: Start].self) ?? [:]
        hosts = Disk.json("hosts.json", [String: Engine].self) ?? [:]
        colors = Disk.json("colors.json", [String: [String]].self) ?? [:]
        if !playlists.isEmpty { seed() }
        player.app = self
        // Yesterday's scores would mislead, so only a recent list is shown.
        if let g = Disk.json("games.json", [Game].self), let m = try? FileManager.default.attributesOfItem(atPath: Disk.folder.appendingPathComponent("games.json").path)[.modificationDate] as? Date,
           m.timeIntervalSinceNow > -6 * 3600 {
            games = g; latest = g
        }
        if let l = Disk.json("links.json", Links.self) { links = l }
    }

    // MARK: Opening

    func open() async {
        await readChannels()
        loaded = true
        async let g: Void = refreshGames(force: true)
        #if targetEnvironment(simulator)
        await g
        await Demo.show(self)
        #endif
        if prefs.refreshOnOpen { await syncIfDue() }
        await g
        Task {
            await loadAllTables()
            await loadSchedules()
            await loadAhead()
            await loadColors()
        }
    }

    private func readChannels() async {
        let ids = playlists.filter(\.on).map(\.id)
        let first = channels.isEmpty
        let r = await Task.detached(priority: .userInitiated) { () -> ([Channel], [Programme]?) in
            let c = ids.flatMap { Disk.read("channels-\($0).tsv").flatMap(ChannelFile.decode) ?? [] }
            return (c, first ? Disk.read("guide.tsv").map(GuideFile.decode) : nil)
        }.value
        channels = r.0
        if let g = r.1 { programmes = g }
        await refilter()
    }

    // MARK: Filters

    @ObservationIgnored private var filterRun = 0
    func refilter() async {
        filterRun += 1
        let run = filterRun
        let all = channels, f = prefs.filter
        let r = await Task.detached(priority: .userInitiated) { () -> ([Channel], [Channel], [String: Int], [(String, Int)], [(String, Int)], [String: [String]]) in
            let ok = all.filter(f.allows)
            var ix: [String: Int] = [:]
            ix.reserveCapacity(ok.count)
            for (i, c) in ok.enumerated() { ix[c.id] = i }
            var l: [String: Int] = [:], n: [String: Int] = [:]
            for c in all {
                if !c.language.isEmpty { l[c.language, default: 0] += 1 }
                if !c.country.isEmpty { n[c.country, default: 0] += 1 }
            }
            func sort(_ d: [String: Int]) -> [(String, Int)] { d.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map { ($0.key, $0.value) } }
            return (ok, ok.filter(\.isSport), ix, sort(l), sort(n), SportNetwork.find(ok))
        }.value
        guard run == filterRun else { return }
        allowed = r.0; sports = r.1; index = r.2; networks = r.5
        languages = r.3.map { (name: $0.0, count: $0.1) }; countries = r.4.map { (name: $0.0, count: $0.1) }
        updateOnAir()
        await relink()
    }

    func channel(_ id: String) -> Channel? { index[id].flatMap { $0 < allowed.count ? allowed[$0] : nil } }

    // MARK: Linking

    @ObservationIgnored private var linkRun = 0
    func relink() async {
        linkRun += 1
        let run = linkRun
        let c = allowed, g = latest, p = prefs.useGuide ? programmes : [], a = prefs.answers
        guard !g.isEmpty else { return }
        let r = await Task.detached(priority: .userInitiated) { Matcher(games: g).link(channels: c, programmes: p, answers: a) }.value
        guard run == linkRun else { return }
        if r != links { links = r }
        Disk.save("links.json", r)
    }

    func answer(_ u: Unclear, game: String?) {
        prefs.answers[Matcher.answerKey(u.name)] = game ?? ""
    }

    /// Channels for a game, best first.
    func streams(_ g: Game) -> [Channel] {
        let cap = (Path.shared.onCellular ? prefs.cellQuality : prefs.wifiQuality).quality
        func rank(_ l: GameLink, _ c: Channel) -> [Int] {
            let reason = l.reason == .answer ? 0 : l.reason.rawValue
            let tongue = c.language == prefs.commentary ? 0 : c.language.isEmpty ? 1 : 2
            let tooBig = c.quality > cap ? 1 : 0
            let ms = prefs.fastest ? (starts[c.id]?.ms ?? 3500) / 500 : 0
            return [reason == LinkReason.broadcaster.rawValue ? 1 : 0, tongue, tooBig, ms, reason, -c.quality.rawValue]
        }
        return (links.games[g.id] ?? []).compactMap { l in channel(l.channel).map { (rank(l, $0), $0) } }
            .sorted { $0.0.lexicographicallyPrecedes($1.0) }.map(\.1)
    }
    func hasStream(_ g: Game) -> Bool { (links.games[g.id] ?? []).contains { index[$0.channel] != nil } }
    func reason(_ c: Channel, _ g: Game) -> LinkReason? { links.games[g.id]?.first { $0.channel == c.id }?.reason }

    func started(_ c: Channel, ms: Int, engine: Engine) {
        let old = starts[c.id]
        // A running average, so one slow evening does not push a good channel down.
        starts[c.id] = Start(ms: old.map { ($0.ms + ms) / 2 } ?? ms, engine: engine)
        // One odd channel should not take a whole playlist away from Apple's player.
        if engine == .apple || hosts[c.playlist] == nil { hosts[c.playlist] = engine }
        Disk.save("starts.json", starts); Disk.save("hosts.json", hosts)
    }

    func failed(_ c: Channel) {
        starts[c.id] = Start(ms: 15000, engine: starts[c.id]?.engine ?? .apple)
        Disk.save("starts.json", starts)
    }

    // MARK: Games

    nonisolated private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "America/New_York"); f.dateFormat = "yyyyMMdd"
        return f
    }()

    @ObservationIgnored private var refreshing = false
    /// Loads scores. A feed with nothing on is only checked now and then.
    func refreshGames(force: Bool = false) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let now = Date()
        let end = Calendar.current.startOfDay(for: now).addingTimeInterval(86400 - 1)
        // The feed's days follow New York time.
        var days: [String] = []
        for d in [now.addingTimeInterval(-5 * 3600), now, end, now.addingTimeInterval(86400)] {
            let s = Self.dayFormat.string(from: d)
            if !days.contains(s) { days.append(s) }
        }
        // Following a league or team outside the chosen sports still brings in its games.
        var wanted = Set(prefs.sports).union(prefs.leagues.map(\.sport))
        if everything || wanted.isEmpty || !prefs.names.isEmpty { wanted = Set(Sport.allCases) }
        var jobs: [(String, ESPN.Feed, URL)] = []
        for f in ESPN.feeds where wanted.contains(f.sport) {
            for d in days {
                let key = f.path + d
                let known = feeds[key]
                let busy = known?.contains { $0.state == .live || ($0.state == .before && $0.start < now.addingTimeInterval(600)) } ?? true
                if force || (checked[key] ?? .distantPast) < now.addingTimeInterval(busy ? -15 : -600) { jobs.append((key, f, ESPN.scoreboard(f, day: d))) }
            }
        }
        let live = Set(ESPN.feeds.filter { wanted.contains($0.sport) }.flatMap { f in days.map { f.path + $0 } })
        feeds = feeds.filter { live.contains($0.key) }
        guard !jobs.isEmpty else { apply(); return }
        var ok = 0
        await withTaskGroup(of: (String, [Game]?).self) { group in
            for (k, f, u) in jobs {
                group.addTask { (k, (try? await Net.get(u)).flatMap { ESPN.games($0, sport: f.sport) }) }
            }
            for await (k, g) in group {
                guard let g else { continue }
                feeds[k] = g; checked[k] = now; ok += 1
            }
        }
        gamesError = ok == 0 ? "Scores could not be loaded. Pull down to try again." : ""
        if ok > 0 { gamesLoaded = true; merge() }
    }

    private func merge() {
        var seen = Set<String>()
        var out: [Game] = []
        let now = Date()
        for g in feeds.sorted(by: { $0.key < $1.key }).flatMap(\.value) where seen.insert(g.id).inserted {
            if g.state == .over && g.start < Calendar.current.startOfDay(for: now) { continue }
            if g.state == .over && g.a == nil && !Calendar.current.isDateInToday(g.start) { continue }
            if g.a == nil && g.start > now.addingTimeInterval(30 * 86400) { continue }
            out.append(g)
        }
        let before = Set(latest.map(\.id))
        latest = out
        learn(out.flatMap { [$0.a, $0.b].compactMap { $0 } })
        history.append((now, out))
        history.removeAll { $0.at < now.addingTimeInterval(-180) }
        apply()
        Disk.save("games.json", out)
        if Set(out.map(\.id)) != before || links.games.isEmpty { Task { await relink(); updateOnAir() } }
        Reminders.plan(out, prefs)
    }

    /// Shows the newest scores, or older ones when the user asked for a delay.
    private func apply() {
        var next = latest
        if prefs.delay > 0 {
            let limit = Date().addingTimeInterval(-TimeInterval(prefs.delay))
            if let h = history.last(where: { $0.at <= limit }) ?? history.first { next = h.games }
        }
        if next != games { games = next }
    }

    func follows(_ g: Game) -> Bool { prefs.following.contains { $0.team != nil && ($0.id == g.a?.id || $0.id == g.b?.id) } }
    func follows(_ t: Team) -> Bool { prefs.following.contains { $0.id == t.id } }
    func follows(_ l: League) -> Bool { prefs.following.contains { $0.league?.id == l.id } }
    func toggle(_ t: Team) { toggle(Follow(t)) }
    func toggle(_ l: League) { toggle(Follow(l)) }
    func toggle(_ f: Follow) {
        if let i = prefs.following.firstIndex(where: { $0.id == f.id }) { prefs.following.remove(at: i); return }
        // Teams go above leagues.
        if f.kind == .team { prefs.following.insert(f, at: prefs.following.firstIndex { $0.kind != .team } ?? prefs.following.count) } else { prefs.following.append(f) }
    }

    /// Gives a new user the main leagues of their sports, so the first screen is not empty.
    func seed() {
        guard !prefs.seeded else { return }
        prefs.seeded = true
        if prefs.leagues.isEmpty { prefs.following += League.starters(prefs.sports).map(Follow.init) }
    }

    // MARK: More games

    /// Everything known, used by the rows of teams and leagues. Fresh scores win over schedules.
    var pool: [Game] {
        var seen = Set<String>()
        return (games + ahead.sorted { $0.key < $1.key }.flatMap(\.value) + schedules.values.flatMap { $0 }).filter { seen.insert($0.id).inserted && !excluded($0) }
    }
    func excluded(_ g: Game) -> Bool { prefs.excludes.contains { g.matches(Words.words($0)) } }

    func games(for f: Follow, in pool: [Game]) -> [Game] {
        let words = f.kind == .name ? Words.words(f.id) : []
        return pool.filter { g in
            guard g.state != .over || Calendar.current.isDateInToday(g.start) else { return false }
            guard g.state != .before || g.start.timeIntervalSinceNow > -4 * 3600 else { return false }
            switch f.kind {
            case .team: return g.a?.id == f.id || g.b?.id == f.id
            case .league: return g.leagueID == f.league?.id
            case .name: return g.matches(words)
            }
        }
        .sorted { a, b in
            let x = a.state == .live ? 0 : a.state == .before ? 1 : 2, y = b.state == .live ? 0 : b.state == .before ? 1 : 2
            return (x, hasStream(a) || a.start.timeIntervalSinceNow > 86400 ? 0 : x == 0 ? 1 : 0, a.start, a.id) < (y, hasStream(b) || b.start.timeIntervalSinceNow > 86400 ? 0 : y == 0 ? 1 : 0, b.start, b.id)
        }
    }

    /// Games on a local day. The feed's days follow New York, so a day elsewhere can span two of them.
    func day(_ d: Date) -> [Game]? {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return games.filter { cal.isDateInToday($0.start) || $0.state == .live }.filter { !excluded($0) } }
        return days[Self.dayFormat.string(from: cal.startOfDay(for: d).addingTimeInterval(43200))]?.filter { !excluded($0) }
    }

    func loadDay(_ d: Date) async {
        let cal = Calendar.current
        if cal.isDateInToday(d) { everything = true; await refreshGames(); return }
        let noon = cal.startOfDay(for: d).addingTimeInterval(43200)
        let key = Self.dayFormat.string(from: noon)
        if let t = dayTimes[key], t.timeIntervalSinceNow > -1800 { return }
        let g = await Self.fetch(ESPN.feeds, [cal.startOfDay(for: d), cal.startOfDay(for: d).addingTimeInterval(86399)])
        guard !g.isEmpty || days[key] == nil else { return }
        days[key] = g.filter { cal.isDate($0.start, inSameDayAs: d) }
        dayTimes[key] = Date()
    }

    nonisolated private static func fetch(_ feeds: [ESPN.Feed], _ dates: [Date]) async -> [Game] {
        let names = Set(dates.map { dayFormat.string(from: $0) })
        return await withTaskGroup(of: [Game].self) { group in
            for f in feeds { for n in names { group.addTask { (try? await Net.get(ESPN.scoreboard(f, day: n))).flatMap { ESPN.games($0, sport: f.sport) } ?? [] } } }
            var seen = Set<String>(), out: [Game] = []
            for await g in group { out += g.filter { seen.insert($0.id).inserted } }
            return out
        }
    }

    /// The next days, for the leagues the user follows.
    func loadAhead() async {
        guard aheadTime.timeIntervalSinceNow < -3 * 3600 else { return }
        aheadTime = Date()
        let sports = Set(prefs.leagues.map(\.path))
        let feeds = ESPN.feeds.filter { f in f.sport == .soccer ? sports.contains { $0.hasPrefix("soccer") } : sports.contains(f.path) && f.sport != .college }
        guard !feeds.isEmpty else { return }
        for i in 2...6 {
            let d = Date().addingTimeInterval(TimeInterval(i) * 86400)
            let g = await Self.fetch(feeds, [d])
            if !g.isEmpty { ahead[Self.dayFormat.string(from: d)] = g }
        }
        ahead = ahead.filter { $0.key >= Self.dayFormat.string(from: Date()) }
    }

    func loadSchedules() async {
        for t in prefs.follows where (scheduleTimes[t.id] ?? .distantPast).timeIntervalSinceNow < -3600 {
            scheduleTimes[t.id] = Date()
            var all: [Game] = []
            for u in t.schedules { if let d = try? await Net.get(u) { all += ESPN.schedule(d, of: t) } }
            if all.isEmpty { scheduleTimes[t.id] = nil; continue }
            results[t.id] = String(all.filter { $0.state == .over }.sorted { $0.start < $1.start }.suffix(5).compactMap { ESPN.form([$0])[t.id]?.first })
            schedules[t.id] = Array(all.filter { $0.state != .over && $0.start.timeIntervalSinceNow > -4 * 3600 }.sorted { $0.start < $1.start }.prefix(8))
        }
        schedules = schedules.filter { k, _ in prefs.follows.contains { $0.id == k } }
    }

    /// Schedules and tables come without colors, so they are looked up once per league.
    func loadColors() async {
        for l in prefs.leagues.compactMap(TableLeague.of) + prefs.follows.compactMap(table) where !colorsAsked.contains(l.path) {
            colorsAsked.insert(l.path)
            if let d = try? await Net.get(ESPN.teams(l)) { learn(ESPN.teams(d)) }
        }
    }
    private func learn(_ t: [Team]) {
        var c = colors
        for x in t where !x.color.isEmpty { c[x.id] = [x.color, x.alt] }
        if c != colors { colors = c; Disk.save("colors.json", c) }
    }
    func color(_ t: Team) -> Color {
        let c = t.color.isEmpty ? colors[t.id] ?? ["", ""] : [t.color, t.alt]
        return Color(rgb: CardColor.pick(c[0], c.count > 1 ? c[1] : ""))
    }

    /// The table a team is in.
    func table(_ t: Team) -> TableLeague? {
        if !t.path.hasPrefix("soccer") { return League.all.first { $0.path == t.path }.flatMap(TableLeague.of) }
        return (TableLeague.all + TableLeague.more).filter { $0.path != "soccer/uefa.champions" }.first { l in tables[l.path]?.contains { $0.rows.contains { $0.team.id == t.id } } ?? false }
    }
    func place(_ t: Team) -> (TableLeague, Int)? {
        guard let l = table(t), let r = tables[l.path]?.flatMap(\.rows).first(where: { $0.team.id == t.id }) else { return nil }
        return (l, r.rank)
    }

    // MARK: Networks

    func channels(_ n: SportNetwork) -> [Channel] {
        let picked = prefs.networks[n.id].flatMap(channel)
        let rest = (networks[n.id] ?? []).compactMap(channel).filter { $0.id != picked?.id }
        func rank(_ c: Channel) -> [Int] { [c.language == prefs.commentary ? 0 : c.language.isEmpty ? 1 : 2, prefs.fastest ? (starts[c.id]?.ms ?? 3500) / 500 : 0, -c.quality.rawValue] }
        return [picked].compactMap { $0 } + rest.map { (rank($0), $0) }.sorted { $0.0.lexicographicallyPrecedes($1.0) }.map(\.1)
    }

    func score(_ s: String) -> String { prefs.hideScores ? "–" : s }

    // MARK: Guide

    private func updateOnAir() {
        let p = programmes
        guard !p.isEmpty else { return }
        Task {
            let d = await Task.detached(priority: .utility) { () -> [String: String] in
                let now = Date()
                var d: [String: String] = [:]
                for x in p where x.start <= now && x.end > now { d[x.channel] = x.title }
                return d
            }.value
            if d != onAir { onAir = d }
        }
    }

    /// What the channel is showing: a linked game, or the TV guide.
    func now(_ c: Channel) -> String {
        c.guideID.isEmpty ? c.group : (onAir[Words.fold(c.guideID)] ?? c.group)
    }

    // MARK: Sync

    func syncIfDue(limit: TimeInterval? = nil) async {
        let age = limit ?? TimeInterval(prefs.everyHours * 3600)
        guard playlists.contains(where: { $0.on && ($0.synced ?? .distantPast).timeIntervalSinceNow < -age }) else { return }
        if prefs.wifiOnly && Path.shared.onCellular && !channels.isEmpty { return }
        await sync()
    }

    var lastSync: Date? { playlists.filter(\.on).compactMap(\.synced).min() }

    @discardableResult
    func sync(only: String? = nil) async -> Bool {
        guard !syncing else { return false }
        syncing = true
        defer { syncing = false; syncStep = "" }
        var good = true
        for p in playlists where p.on && (only == nil || p.id == only) {
            syncStep = "Loading \(p.name.isEmpty ? "playlist" : p.name)"
            do {
                let l = try await Net.load(p)
                await Task.detached { Disk.write("channels-\(p.id).tsv", ChannelFile.encode(l.channels)) }.value
                Secrets.set(p.id + ".guide", l.guide)
                change(p.id) { $0.count = l.channels.count; $0.synced = Date(); $0.maxConnections = l.connections; $0.expires = l.expires; $0.error = "" }
            } catch {
                good = false
                change(p.id) { $0.error = Net.plain(error) }
            }
        }
        await readChannels()
        if prefs.useGuide { await syncGuide() }
        return good
    }

    private func change(_ id: String, _ f: (inout Playlist) -> Void) {
        if let i = playlists.firstIndex(where: { $0.id == id }) { f(&playlists[i]) }
    }

    private func syncGuide() async {
        let now = Date()
        let near = now.addingTimeInterval(8 * 3600), far = now.addingTimeInterval(TimeInterval(prefs.guideDays) * 86400)
        // The full guide is only kept for sport channels. The others only need "on now".
        var keep: [String: Date] = [:]
        for c in allowed where !c.guideID.isEmpty { keep[Words.fold(c.guideID)] = near }
        for c in sports where !c.guideID.isEmpty { keep[Words.fold(c.guideID)] = far }
        guard !keep.isEmpty else { return }
        var all: [Programme] = []
        var ok = false
        for p in playlists where p.on {
            let link = Secrets.get(p.id + ".guide")
            if link.isEmpty { continue }
            syncStep = "Loading the TV guide"
            let k = keep
            if let g = try? await Task.detached(priority: .utility, operation: { try await Net.guide(link, keep: k, from: now.addingTimeInterval(-6 * 3600)) }).value {
                all += g; ok = true
            }
        }
        guard ok else { return }
        programmes = all
        await Task.detached { [all] in Disk.write("guide.tsv", GuideFile.encode(all)) }.value
        updateOnAir()
        await relink()
    }

    func clearGuide() { programmes = []; onAir = [:]; Disk.delete("guide.tsv"); Task { await relink() } }

    func save(_ p: Playlist, secret: String) async -> String? {
        var p = p
        p.error = ""
        if p.name.isEmpty { p.name = playlists.isEmpty ? "Main" : "Playlist \(playlists.count + 1)" }
        // Try it before keeping it.
        let old = p.secret
        p.secret = secret
        do {
            let l = try await Net.load(p)
            await Task.detached { [p] in Disk.write("channels-\(p.id).tsv", ChannelFile.encode(l.channels)) }.value
            Secrets.set(p.id + ".guide", l.guide)
            p.count = l.channels.count; p.synced = Date(); p.maxConnections = l.connections; p.expires = l.expires
        } catch {
            p.secret = old
            return Net.plain(error)
        }
        if let i = playlists.firstIndex(where: { $0.id == p.id }) { playlists[i] = p } else { playlists.append(p) }
        seed()
        await readChannels()
        if prefs.useGuide { Task { await syncGuide() } }
        return nil
    }

    func delete(_ p: Playlist) {
        playlists.removeAll { $0.id == p.id }
        Secrets.set(p.id, ""); Secrets.set(p.id + ".guide", "")
        Disk.delete("channels-\(p.id).tsv")
        Task { await readChannels() }
    }

    func toggle(_ p: Playlist) {
        change(p.id) { $0.on.toggle() }
        Task {
            await readChannels()
            if let q = playlists.first(where: { $0.id == p.id }), q.on, q.synced == nil { await sync(only: q.id) }
        }
    }

    // MARK: Tables

    func loadTable(_ l: TableLeague) async {
        if tables[l.path] == nil, let t = Disk.json("table-\(l.path.replacingOccurrences(of: "/", with: "-")).json", [TableGroup].self) { tables[l.path] = t }
        guard (tableTimes[l.path] ?? .distantPast).timeIntervalSinceNow < -600 else { return }
        tableTimes[l.path] = Date()
        guard let d = try? await Net.get(l.url), let t = await Task.detached(operation: { ESPN.table(d, league: l) }).value else {
            tableTimes[l.path] = nil
            return
        }
        tables[l.path] = t
        Disk.save("table-\(l.path.replacingOccurrences(of: "/", with: "-")).json", t)
    }

    /// Recent results come from the games of this month and the one before.
    func loadForm(_ l: TableLeague) async {
        guard form[l.path] == nil else { return }
        let cal = Calendar(identifier: .gregorian)
        let months = [cal.date(byAdding: .month, value: -1, to: Date())!, Date()].map { String(Self.dayFormat.string(from: $0).prefix(6)) }
        async let a = try? Net.get(l.month(months[0]))
        async let b = try? Net.get(l.month(months[1]))
        let data = await [a, b].compactMap { $0 }
        guard !data.isEmpty else { return }
        form[l.path] = await Task.detached { ESPN.form(data.flatMap { ESPN.games($0, sport: l.sport) ?? [] }) }.value
    }

    /// Every game of the season, for the home, away and form tables of soccer.
    func loadSeason(_ l: TableLeague) async {
        await loadTable(l)
        guard l.isSoccer, let table = tables[l.path], (seasonTimes[l.path] ?? .distantPast).timeIntervalSinceNow < -900 else { return }
        seasonTimes[l.path] = Date()
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        guard let y = c.year, let m = c.month else { return }
        // Most seasons start in summer. From November the next games reach into the new year.
        var years = [y]
        if m < 8 { years.append(y - 1) }
        if m > 10 { years.append(y + 1) }
        // Its own task, so leaving the screen or changing the tab does not cut the download short.
        let games = await Task.detached(priority: .userInitiated) { [years] in
            await withTaskGroup(of: [SeasonGame].self) { g in
                for y in years { g.addTask { (try? await Net.get(l.year(y))).map(ESPN.season) ?? [] } }
                return await g.reduce(into: [SeasonGame]()) { $0 += $1 }
            }
        }.value
        guard !games.isEmpty else { seasonTimes[l.path] = nil; return }
        let r = await Task.detached { () -> ([SeasonGame], [String: Team], [String: [Character]]) in
            let s = ESPN.counted(games, in: table)
            return (s, ESPN.next(games, after: Date()), ESPN.form(season: s))
        }.value
        seasons[l.path] = r.0; upNext[l.path] = r.1; form[l.path] = r.2
    }
    func seasonLoaded(_ l: TableLeague) -> Bool { seasons[l.path] != nil }

    func loadAllTables() async {
        let mine = prefs.leagues.compactMap(TableLeague.of)
        for l in TableLeague.all where prefs.sports.contains(l.sport) || mine.contains(l) { await loadTable(l) }
        for l in mine where !TableLeague.all.contains(l) { await loadTable(l) }
    }

    // MARK: Settings

    private func prefsChanged(_ old: Prefs) {
        Disk.save("prefs.json", prefs)
        if prefs.filter != old.filter { Task { await refilter() } }
        else if prefs.answers != old.answers || prefs.useGuide != old.useGuide { Task { await relink() } }
        // A newly picked sport brings its main leagues.
        let new = League.starters(prefs.sports.filter { !old.sports.contains($0) }).filter { !follows($0) }
        if prefs.seeded && old.seeded && !new.isEmpty { prefs.following += new.map(Follow.init) }
        if prefs.sports != old.sports { Task { await refreshGames(force: true); await loadAllTables() } }
        if prefs.delay != old.delay { apply() }
        if prefs.following != old.following { Task { aheadTime = .distantPast; await loadSchedules(); await loadAllTables(); await loadAhead(); await loadColors() } }
        if prefs.follows != old.follows || prefs.reminders != old.reminders || prefs.muted != old.muted
            || prefs.remindMine != old.remindMine || prefs.remindBefore != old.remindBefore { Reminders.plan(latest, prefs) }
    }
}

enum Reminders {
    static func ask() { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }

    static func isOn(_ g: Game, _ p: Prefs) -> Bool {
        if p.reminders.contains(g.id) { return true }
        return p.remindMine && !p.muted.contains(g.id) && p.follows.contains { $0.id == g.a?.id || $0.id == g.b?.id }
    }

    static func plan(_ games: [Game], _ p: Prefs) {
        let c = UNUserNotificationCenter.current()
        let due = games.filter { $0.state == .before && isOn($0, p) }.sorted { $0.start < $1.start }.prefix(50)
        c.getPendingNotificationRequests { old in
            let ids = Set(due.map { "game-" + $0.id })
            c.removePendingNotificationRequests(withIdentifiers: old.map(\.identifier).filter { $0.hasPrefix("game-") && !ids.contains($0) })
            for g in due {
                let wait = g.start.addingTimeInterval(-TimeInterval(p.remindBefore * 60)).timeIntervalSinceNow
                guard wait > 1 else { continue }
                let n = UNMutableNotificationContent()
                n.title = g.name
                n.body = "\(g.league) starts in \(p.remindBefore) minutes."
                n.sound = .default
                c.add(UNNotificationRequest(identifier: "game-" + g.id, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            }
        }
    }
}

#if targetEnvironment(simulator)
/// Fills the app with a sample playlist for the screenshots made on GitHub. Not part of the app on a phone.
enum Demo {
    private static let env = ProcessInfo.processInfo.environment
    static func prepare() {
        guard let file = env["SLATE_DEMO"], let d = FileManager.default.contents(atPath: file) else { return }
        let r = M3U.parse(d, playlist: "demo")
        Disk.write("channels-demo.tsv", ChannelFile.encode(r.channels))
        var p = Playlist(id: "demo", name: "Demo", kind: .m3u)
        p.count = r.channels.count; p.synced = Date()
        Disk.save("playlists.json", [p])
    }
    static func wants(_ s: String) -> Bool { env["SLATE_SHOW"] == s }
    @MainActor static func show(_ app: AppModel) async {
        let what = env["SLATE_SHOW"] ?? ""
        if app.prefs.follows.isEmpty, let t = app.games.first(where: { $0.sport == .soccer && $0.b != nil })?.b { app.toggle(t) }
        if let s = SportsView.Section(rawValue: what) { app.section = s }
        if what == "Edit list" { app.section = .all }
        if ["Tables form", "Tables NBA"].contains(what) { app.tab = .tables; if what == "Tables NBA" { app.tablePick = "basketball/nba" } }
        if what == "Pick teams" { app.section = .following }
        if let t = Prefs.Tab(rawValue: what) { app.tab = t }
        if what == "Settings" { app.showSettings = true }
        try? await Task.sleep(for: .seconds(2))
        let g = app.games.first { app.hasStream($0) }
        if what == "Sheet" { app.sheet = g }
        if what == "Play" || what == "Mini", let g { watch(g, app) }
        if what == "Mini" { try? await Task.sleep(for: .seconds(4)); app.player.mini = true }
    }
}
#endif
