import Foundation

/// Why a channel was linked to a game. Better reasons come first.
public enum LinkReason: Int, Codable, Sendable, Comparable {
    case answer = 0, name, guide, teamChannel, broadcaster
    public static func < (a: LinkReason, b: LinkReason) -> Bool { a.rawValue < b.rawValue }
}

public struct GameLink: Codable, Hashable, Sendable {
    public var channel: String
    public var reason: LinkReason
    public init(channel: String, reason: LinkReason) { self.channel = channel; self.reason = reason }
}

/// A channel that names only one team, so the app asks which game it is.
public struct Unclear: Codable, Hashable, Sendable, Identifiable {
    public var channel: String
    public var name: String
    public var games: [String]
    public var id: String { channel }
}

public struct Links: Codable, Sendable, Equatable {
    public var games: [String: [GameLink]] = [:]
    public var unclear: [Unclear] = []
    public init() {}
}

public struct Matcher {
    struct Alias { let words: [String]; let team: Int; let strong: Bool }

    private let games: [Game]
    private var teams: [String: Int] = [:]
    private var index: [String: [Alias]] = [:]
    /// Games of each team.
    private var plays: [[Int]] = []

    /// Other names channels use for a team, keyed by the folded full name.
    static let nicknames: [String: [String]] = [
        "manchester united": ["man utd", "man united", "man u", "manchester utd"],
        "manchester city": ["man city"],
        "tottenham hotspur": ["spurs", "tottenham"],
        "wolverhampton wanderers": ["wolves"],
        "brighton & hove albion": ["brighton"],
        "nottingham forest": ["nottm forest", "forest"],
        "west ham united": ["west ham"],
        "newcastle united": ["newcastle"],
        "leeds united": ["leeds"],
        "leicester city": ["leicester"],
        "paris saint-germain": ["psg", "paris sg", "paris saint germain"],
        "barcelona": ["barca", "fc barcelona"],
        "real madrid": ["r madrid"],
        "atletico madrid": ["atletico", "atl madrid", "atleti"],
        "athletic club": ["athletic bilbao", "ath bilbao"],
        "real sociedad": ["r sociedad"],
        "bayern munich": ["bayern", "bayern munchen", "fc bayern"],
        "borussia dortmund": ["dortmund", "bvb"],
        "borussia monchengladbach": ["gladbach", "monchengladbach"],
        "bayer leverkusen": ["leverkusen"],
        "eintracht frankfurt": ["frankfurt"],
        "internazionale": ["inter", "inter milan", "inter milano"],
        "ac milan": ["milan"],
        "juventus": ["juve"],
        "marseille": ["om", "olympique marseille"],
        "lyon": ["olympique lyonnais"],
        "sporting cp": ["sporting", "sporting lisbon"],
        "psv eindhoven": ["psv"],
        "ajax amsterdam": ["ajax"],
        "los angeles lakers": ["la lakers"],
        "la clippers": ["los angeles clippers"],
        "golden state warriors": ["gs warriors"],
        "philadelphia 76ers": ["sixers"],
        "portland trail blazers": ["blazers"],
        "minnesota timberwolves": ["wolves"],
        "dallas mavericks": ["mavs"],
        "los angeles kings": ["la kings"],
        "tampa bay buccaneers": ["bucs"],
        "new england patriots": ["pats"],
        "arizona diamondbacks": ["dbacks"],
        "los angeles dodgers": ["la dodgers"],
        "inter miami cf": ["inter miami"],
        "los angeles fc": ["lafc"],
        "la galaxy": ["los angeles galaxy"],
    ]

    /// Places shared by several teams, or ordinary words. On their own they never name a team.
    static let vague: Set<String> = ["los angeles", "la", "new york", "united", "city", "real", "sporting", "athletic", "chicago",
                                     "inter", "forest", "milan", "racing", "union", "national", "nacional", "american", "america", "star",
                                     "stars", "magic", "heat", "jazz", "wild", "kings", "kraken", "sun", "suns", "thunder", "nets",
                                     "giants", "jets", "rangers", "panthers", "cardinals", "spurs", "wolves", "hornets", "tigers",
                                     "lions", "bears", "eagles", "falcons", "om", "independent", "guardians", "reds", "blues", "flames", "stars"]

    /// Broadcasters that are apps, not channels.
    static let apps: Set<String> = ["espn+", "peacock", "nba league pass", "paramount+", "apple tv", "apple tv+", "mlb.tv", "prime video", "netflix", "youtube", "max", "hulu", "fubo", "dazn", "espn unlmtd"]
    static let broadcasterNames: [String: String] = ["usa net": "usa network", "nbcsn": "nbc sports network", "nfl net": "nfl network",
                                                     "nhl net": "nhl network", "mlbn": "mlb network", "nba tv": "nba tv", "cbssn": "cbs sports network",
                                                     "btn": "big ten network", "secn": "sec network", "accn": "acc network"]

    static let leagueWords: [Sport: Set<String>] = [.nba: ["nba"], .wnba: ["wnba"], .nhl: ["nhl"], .nfl: ["nfl"], .mlb: ["mlb"], .soccer: ["mls", "epl"], .college: ["ncaa", "ncaaf", "ncaab"]]
    static let eventWords: Set<String> = ["event", "live", "ppv", "vs", "match", "matchday", "game", "kickoff", "epl", "laliga", "liga", "ucl", "uel",
                                          "premier", "champions", "bundesliga", "serie", "ligue", "nba", "nhl", "nfl", "mlb", "mls", "ncaaf", "ncaab"]
    static let womenWords: Set<String> = ["women", "womens", "woman", "wsl", "femenino", "femenil", "feminine", "feminin", "frauen", "ladies", "nwsl", "wnba", "uwcl"]
    static let youthWords: Set<String> = ["u17", "u18", "u19", "u20", "u21", "u23", "youth", "primavera"]
    static let replayWords: Set<String> = ["replay", "highlights", "classics", "classic", "rerun", "repeat"]

    public init(games: [Game]) {
        self.games = games
        for (gi, g) in games.enumerated() {
            guard let a = g.a, let b = g.b else { continue }
            for t in [a, b] {
                let ti: Int
                if let known = teams[t.id] { ti = known } else {
                    ti = plays.count
                    teams[t.id] = ti
                    plays.append([])
                    add(t, ti, sport: g.sport)
                }
                plays[ti].append(gi)
            }
        }
    }

    private mutating func add(_ t: Team, _ ti: Int, sport: Sport) {
        var seen = Set<[String]>()
        func put(_ s: String, strong: Bool) {
            var w = Words.words(s)
            // "FC Barcelona" and "Arsenal FC" are written both ways.
            let core = w.filter { !["fc", "cf", "afc", "sc", "ac", "cd", "club", "the"].contains($0) }
            if !core.isEmpty && core.count < w.count { insert(core, strong) }
            if w.count > 6 { w = Array(w.prefix(6)) }
            insert(w, strong)
        }
        func insert(_ w: [String], _ strong: Bool) {
            guard !w.isEmpty, w.count > 1 || w[0].utf8.count > 2, seen.insert(w).inserted else { return }
            let ok = strong && !Self.vague.contains(w.joined(separator: " "))
            index[w[0], default: []].append(Alias(words: w, team: ti, strong: ok))
        }
        put(t.name, strong: true)
        for n in Self.nicknames[Words.fold(t.name)] ?? [] { put(n, strong: true) }
        put(t.short, strong: true)
        if !t.nick.isEmpty { put(t.nick, strong: true) }
        // "Boston v Miami" is only trusted when both sides fit the same game.
        if !t.place.isEmpty { put(t.place, strong: sport == .soccer) }
    }

    /// Teams named in a text, and whether the name can stand by itself.
    func teams(in words: [String]) -> [Int: Bool] {
        var found: [Int: Bool] = [:]
        for i in words.indices {
            guard let list = index[words[i]] else { continue }
            for a in list where i + a.words.count <= words.count {
                var same = true
                for k in 1..<max(1, a.words.count) where words[i + k] != a.words[k] { same = false; break }
                if same { found[a.team] = (found[a.team] ?? false) || a.strong }
            }
        }
        return found
    }

    /// The game whose two teams are both named.
    private func pair(_ found: [Int: Bool], words: Set<String>, group: String = "", text: String) -> [Int] {
        guard found.count > 1 else { return [] }
        var sure = Set<Int>(), maybe = Set<Int>()
        for t in found.keys {
            for g in plays[t] {
                guard let a = games[g].a, let b = games[g].b, let x = teams[a.id], let y = teams[b.id],
                      let p = found[x], let q = found[y], sameKind(games[g], words) else { continue }
                if p || q { sure.insert(g) } else { maybe.insert(g) }
            }
        }
        if !sure.isEmpty { return latest(sure) }
        // Only shared names, such as two cities. Fine when a single game fits, or the league is named.
        guard !maybe.isEmpty, Self.saysVersus(text, words) else { return [] }
        if maybe.count > 1 {
            let around = words.union(Words.words(group))
            maybe = maybe.filter { !(Self.leagueWords[games[$0].sport] ?? []).isDisjoint(with: around) }
        }
        return maybe.count == 1 ? Array(maybe) : []
    }

    static func saysVersus(_ text: String, _ words: Set<String>) -> Bool {
        !words.isDisjoint(with: ["v", "vs", "at", "x", "versus"]) || text.utf8.contains(64) || text.contains(" - ")
    }

    /// Two teams can meet twice in the days loaded. The channel is for the game on now, or the next one.
    private func latest(_ s: Set<Int>) -> [Int] {
        guard s.count > 1 else { return Array(s) }
        var pick: [Set<String>: Int] = [:]
        func rank(_ g: Int) -> (Int, Date) {
            switch games[g].state {
            case .live: return (0, games[g].start)
            case .before: return (1, games[g].start)
            case .over: return (2, games[g].start)
            }
        }
        for g in s {
            let k: Set<String> = [games[g].a?.id ?? "", games[g].b?.id ?? ""]
            if let old = pick[k], rank(old) <= rank(g) { continue }
            pick[k] = g
        }
        return Array(pick.values)
    }

    /// Keeps a women's or youth channel away from the men's game of the same clubs, and the other way round.
    private func sameKind(_ g: Game, _ words: Set<String>) -> Bool {
        let own = Set(Words.words(g.league + " " + (g.a?.name ?? "") + " " + (g.b?.name ?? "")))
        // Nobody else shares the names of WNBA and NWSL teams, so their channels need no extra word.
        let alone = (g.sport == .wnba || g.leagueID == "8301") && words.isDisjoint(with: Self.womenWords)
        return (alone || own.isDisjoint(with: Self.womenWords) == words.isDisjoint(with: Self.womenWords))
            && own.isDisjoint(with: Self.youthWords) == words.isDisjoint(with: Self.youthWords)
    }

    /// Settings key for an answer. The channel's text is used, because event channels are renamed for every game.
    public static func answerKey(_ channelName: String) -> String { Words.words(channelName).joined(separator: " ") }

    static let noise: Set<String> = ["hd", "fhd", "uhd", "4k", "8k", "sd", "hevc", "h265", "h264", "raw", "1080p", "720p", "1080", "720", "50fps", "60fps", "vip", "backup", "east", "west", "feed"]

    /// A channel's own name, without country, quality and other tags: "US| ESPN 2 FHD" gives "espn 2".
    static func core(_ words: [String]) -> String {
        var w = words.filter { !noise.contains($0) }
        if let f = w.first, w.count > 1, ChannelLabel.codes[f] != nil { w.removeFirst() }
        return w.joined(separator: " ")
    }

    /// - Parameters:
    ///   - programmes: guide entries around today's games
    ///   - answers: answerKey to game id, or "" for "leave it out"
    public func link(channels: [Channel], programmes: [Programme] = [], answers: [String: String] = [:]) -> Links {
        var best: [Int: [String: LinkReason]] = [:]
        var unclear: [Unclear] = []
        var ids: [String: Int] = [:]
        for (i, g) in games.enumerated() { ids[g.id] = i }
        func add(_ g: Int, _ c: String, _ r: LinkReason) {
            if let old = best[g]?[c], old <= r { return }
            best[g, default: [:]][c] = r
        }

        // Broadcasters named by the score feed.
        var stations: [String: [Int]] = [:]
        for (i, g) in games.enumerated() {
            for b in g.broadcasts {
                let f = Words.fold(b)
                if Self.apps.contains(f) || f.contains("league pass") || f.contains(".com") { continue }
                stations[Words.words(Self.broadcasterNames[f] ?? f).joined(separator: " "), default: []].append(i)
            }
        }
        // Events without two teams go by their own name.
        let solo = games.enumerated().filter { $0.element.a == nil }.map { i, g in (i, soloWords(g)) }

        // A guide id can belong to several channels (HD, FHD and so on).
        var byGuide: [String: [String]] = [:]

        for c in channels {
            if !c.guideID.isEmpty { byGuide[Words.fold(c.guideID), default: []].append(c.id) }
            let words = Words.words(c.name)
            if words.isEmpty { continue }
            if !answers.isEmpty, let a = answers[words.joined(separator: " ")] {
                if let g = ids[a] { add(g, c.id, .answer); continue }
                if a.isEmpty { continue }
            }
            let set = Set(words)
            if !set.isDisjoint(with: Self.replayWords) { continue }
            if !stations.isEmpty, let on = stations[Self.core(words)] {
                for g in on { add(g, c.id, .broadcaster) }
            }
            for (g, need) in solo where need.contains(where: { $0.isSubset(of: set) }) { add(g, c.id, .name) }
            let found = teams(in: words)
            if found.isEmpty { continue }
            let both = pair(found, words: set, group: c.group, text: c.name)
            if !both.isEmpty {
                for g in both { add(g, c.id, .name) }
                continue
            }
            // One team only.
            let strong = found.filter(\.value).keys
            guard !strong.isEmpty else { continue }
            let around = set.union(Words.words(c.group))
            var options: [Int] = []
            for t in strong {
                for g in plays[t] where games[g].state != .over && sameKind(games[g], set) && !options.contains(g) { options.append(g) }
            }
            if options.isEmpty { continue }
            let home = options.filter { !(Self.leagueWords[games[$0].sport] ?? []).isDisjoint(with: around) }
            if home.count == 1 && strong.count == 1 && games[home[0]].sport != .soccer {
                // "NBA: LAKERS" is the Lakers' own channel.
                add(home[0], c.id, .teamChannel)
            } else if !around.isDisjoint(with: Self.eventWords) {
                unclear.append(Unclear(channel: c.id, name: c.name, games: options.sorted().map { games[$0].id }))
            }
        }

        // The TV guide: a programme that names both teams, on air around the start.
        for p in programmes {
            guard let owners = byGuide[p.channel] else { continue }
            let words = Words.words(p.title)
            let set = Set(words)
            if !set.isDisjoint(with: Self.replayWords) { continue }
            var hits = pair(teams(in: words), words: set, text: p.title)
            for (g, need) in solo where need.contains(where: { $0.isSubset(of: set) }) { hits.append(g) }
            for g in hits where p.start < games[g].start.addingTimeInterval(45 * 60) && p.end > games[g].start.addingTimeInterval(20 * 60) {
                for c in owners { add(g, c, .guide) }
            }
        }

        var out = Links()
        let linked = Set(best.values.flatMap(\.keys))
        for (g, list) in best {
            out.games[games[g].id] = list.map { GameLink(channel: $0.key, reason: $0.value) }
                .sorted { ($0.reason, $0.channel) < ($1.reason, $1.channel) }
        }
        out.unclear = unclear.filter { !linked.contains($0.channel) }
        return out
    }

    /// Word sets that name an event. Any one of them is enough.
    private func soloWords(_ g: Game) -> [Set<String>] {
        let w = Words.words(g.title)
        switch g.sport {
        case .ufc:
            // "UFC 310" is certain. For "UFC Fight Night: Rodriguez vs. Garcia" use both names.
            if let i = w.firstIndex(of: "ufc"), i + 1 < w.count, Int(w[i + 1]) != nil { return [["ufc", w[i + 1]]] }
            if let v = w.firstIndex(where: { $0 == "vs" || $0 == "v" }), v > 0, v + 1 < w.count { return [[w[v - 1], w[v + 1]]] }
            return [["ufc", "fight", "night"]]
        case .f1:
            return [["f1", "tv"], ["formula", "1"], ["sky", "sports", "f1"]]
        default:
            return [Set(w.filter { $0.count > 2 && !["the", "open"].contains($0) }).union(w.contains("open") ? ["open"] : [])]
        }
    }
}
