import Foundation

/// ESPN's public score feed. It is unofficial, so every field is read as optional.
public enum ESPN {
    static let base = "https://site.api.espn.com/apis"

    public struct Feed: Sendable, Hashable {
        public let sport: Sport
        public let path: String
        public let extra: String
    }

    public static let feeds: [Feed] = [
        Feed(sport: .soccer, path: "soccer/all", extra: "&limit=300"),
        Feed(sport: .nba, path: "basketball/nba", extra: ""),
        Feed(sport: .nhl, path: "hockey/nhl", extra: ""),
        Feed(sport: .nfl, path: "football/nfl", extra: ""),
        Feed(sport: .mlb, path: "baseball/mlb", extra: ""),
        Feed(sport: .college, path: "football/college-football", extra: "&groups=80&limit=200"),
        Feed(sport: .college, path: "basketball/mens-college-basketball", extra: "&groups=50&limit=300"),
        Feed(sport: .college, path: "basketball/womens-college-basketball", extra: "&groups=50&limit=300"),
        Feed(sport: .wnba, path: "basketball/wnba", extra: ""),
        Feed(sport: .nwsl, path: "soccer/usa.nwsl", extra: "&limit=100"),
        Feed(sport: .ufc, path: "mma/ufc", extra: ""),
        Feed(sport: .f1, path: "racing/f1", extra: ""),
        Feed(sport: .tennis, path: "tennis/atp", extra: ""),
        Feed(sport: .tennis, path: "tennis/wta", extra: ""),
    ]

    /// Day is "yyyyMMdd".
    public static func scoreboard(_ f: Feed, day: String) -> URL {
        URL(string: "\(base)/site/v2/sports/\(f.path)/scoreboard?dates=\(day)\(f.extra)")!
    }

    static func date(_ s: String) -> Date? {
        // "2026-12-29T19:30Z", sometimes with seconds.
        let n = s.utf8.compactMap { $0 >= 48 && $0 <= 57 ? Int($0) - 48 : nil }
        guard n.count >= 12 else { return nil }
        func num(_ i: Int, _ c: Int) -> Int { n[i..<(i + c)].reduce(0) { $0 * 10 + $1 } }
        return utc(num(0, 4), num(4, 2), num(6, 2), num(8, 2), num(10, 2), n.count >= 14 ? num(12, 2) : 0)
    }

    /// Seconds since 1970 for a UTC date, without the cost of a DateFormatter.
    static func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int) -> Date? {
        guard (1...12).contains(mo), (1...31).contains(d) else { return nil }
        let yy = mo <= 2 ? y - 1 : y
        let era = yy / 400
        let yoe = yy - era * 400
        let doy = (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146097 + doe - 719468
        return Date(timeIntervalSince1970: TimeInterval(days * 86400 + h * 3600 + mi * 60 + s))
    }

    public static func games(_ data: Data, sport: Sport) -> [Game]? {
        // The league is women's soccer, so its games are read as soccer.
        let sport = sport == .nwsl ? .soccer : sport
        guard let j = J(data: data), j["events"].v is [Any] else { return nil }
        let league = j["leagues"][0]
        return j["events"].array.compactMap { game($0, sport: sport, league: league) }
    }

    static func game(_ e: J, sport: Sport, league: J) -> Game? {
        let c = e["competitions"][0]
        let status = c["status"].isObject && sport != .ufc && sport != .f1 ? c["status"] : e["status"]
        guard let start = date(e["date"].string) else { return nil }
        var g = Game(id: e["id"].string, sport: sport, league: leagueName(e, c, sport, league), start: start,
                     state: Game.State(rawValue: status["type"]["state"].string) ?? .before)
        if let l = e["uid"].string.split(separator: "~").first(where: { $0.hasPrefix("l:") }) { g.leagueID = String(l.dropFirst(2)) }
        if g.leagueID.isEmpty { g.leagueID = league["id"].string }
        if let l = League.of(g.leagueID) { g.league = l.name }
        g.clock = clock(status, sport)
        var names: [String] = []
        for b in c["broadcasts"].array { for n in b["names"].array where !names.contains(n.string) { names.append(n.string) } }
        for b in c["geoBroadcasts"].array {
            let n = b["media"]["shortName"].string
            if !n.isEmpty && !names.contains(n) { names.append(n) }
        }
        g.broadcasts = names
        switch sport {
        case .ufc, .tennis:
            g.title = e["name"].string
        case .f1:
            g.title = e["name"].string
            // A race weekend has several sessions. Show the one on now, or the next one.
            let sessions = e["competitions"].array
            let now = sessions.first { $0["status"]["type"]["state"].string == "in" }
                ?? sessions.first { $0["status"]["type"]["state"].string == "pre" }
            if let s = now {
                g.start = date(s["date"].string) ?? g.start
                g.state = Game.State(rawValue: s["status"]["type"]["state"].string) ?? g.state
                let kind = s["type"]["abbreviation"].string
                if !kind.isEmpty { g.clock = kind }
            }
        default:
            let two = c["competitors"].array
            guard two.count == 2 else { return nil }
            let home = two.first { $0["homeAway"].string == "home" } ?? two[0]
            let away = two.first { $0["homeAway"].string == "away" } ?? two[1]
            // Soccer lists the home team first. American sports list the visitors first.
            let (l, r) = sport == .soccer ? (home, away) : (away, home)
            g.a = team(l["team"]); g.b = team(r["team"])
            if g.state != .before { g.scoreA = l["score"].string; g.scoreB = r["score"].string }
        }
        if sport == .tennis {
            // Tournaments carry no status of their own.
            let end = date(e["endDate"].string) ?? start
            let matches = e["groupings"].array.flatMap { $0["competitions"].array }
            let live = matches.contains { $0["status"]["type"]["state"].string == "in" }
            g.state = live ? .live : (end < Date() ? .over : .before)
            g.clock = live ? "Live" : ""
            if !live, let next = matches.compactMap({ m in m["status"]["type"]["state"].string == "pre" ? date(m["date"].string) : nil }).min() {
                g.start = next
            }
        }
        return g
    }

    static func leagueName(_ e: J, _ c: J, _ sport: Sport, _ league: J) -> String {
        if sport == .soccer {
            let note = c["altGameNote"].string
            if !note.isEmpty { return note.split(separator: ",").first.map(String.init) ?? note }
            // "2026-27-english-premier-league"
            let slug = e["season"]["slug"].string
            let words = slug.split(separator: "-").drop { Int($0) != nil }
            if slug == "regular-season" || words.isEmpty { return "Soccer" }
            return words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        }
        if sport == .college { return league["abbreviation"].string.isEmpty ? "College" : league["abbreviation"].string }
        return sport.rawValue
    }

    static func clock(_ s: J, _ sport: Sport) -> String {
        let t = s["type"]
        if t["state"].string == "pre" { return "" }
        if t["state"].string == "post" { return t["shortDetail"].string }
        if sport == .soccer && t["name"].string != "STATUS_HALFTIME" {
            let d = s["displayClock"].string
            return d.isEmpty ? t["shortDetail"].string : d
        }
        let d = t["shortDetail"].string
        return d.isEmpty ? "Live" : d
    }

    static func team(_ t: J) -> Team {
        let name = t["displayName"].string
        var logo = t["logo"].string
        var dark = t["logoDark"].string
        for l in t["logos"].array {
            let rel = l["rel"].array.map(\.string)
            if rel.contains("dark") { if dark.isEmpty { dark = l["href"].string } } else if logo.isEmpty { logo = l["href"].string }
        }
        let short = t["shortDisplayName"].string
        return Team(id: t["uid"].string.isEmpty ? t["id"].string : t["uid"].string, name: name, short: short.isEmpty ? name : short,
                    nick: t["name"].string, place: t["location"].string, abbr: t["abbreviation"].string,
                    color: t["color"].string, alt: t["alternateColor"].string, logo: logo, logoDark: dark)
    }
}

// MARK: - Tables

public struct TableLeague: Hashable, Sendable, Identifiable {
    public let name: String
    public let path: String
    public let sport: Sport
    public var id: String { path }
    public static let all: [TableLeague] = [
        .init(name: "Premier League", path: "soccer/eng.1", sport: .soccer),
        .init(name: "LaLiga", path: "soccer/esp.1", sport: .soccer),
        .init(name: "Champions League", path: "soccer/uefa.champions", sport: .soccer),
        .init(name: "Serie A", path: "soccer/ita.1", sport: .soccer),
        .init(name: "Bundesliga", path: "soccer/ger.1", sport: .soccer),
        .init(name: "Ligue 1", path: "soccer/fra.1", sport: .soccer),
        .init(name: "MLS", path: "soccer/usa.1", sport: .soccer),
        .init(name: "NBA", path: "basketball/nba", sport: .nba),
        .init(name: "WNBA", path: "basketball/wnba", sport: .wnba),
        .init(name: "NWSL", path: "soccer/usa.nwsl", sport: .nwsl),
        .init(name: "NHL", path: "hockey/nhl", sport: .nhl),
        .init(name: "NFL", path: "football/nfl", sport: .nfl),
        .init(name: "MLB", path: "baseball/mlb", sport: .mlb),
    ]
    /// Leagues with a table that are not on the main list.
    public static let more: [TableLeague] = ["3914", "3915", "3916", "776", "20296", "725", "715", "735", "3946", "3901", "21231", "760", "630", "745", "3921", "3927", "3931", "3906", "750", "8097"]
        .compactMap(League.of).map { TableLeague(name: $0.name, path: $0.path, sport: $0.sport) }
    /// The table a game belongs to.
    public static func of(_ g: Game) -> TableLeague? { of(g.info) }
    public static func of(_ l: League) -> TableLeague? { all.first { $0.path == l.path } ?? more.first { $0.path == l.path } }
    public var columns: [String] {
        switch sport {
        case .soccer, .nwsl: return ["P", "GD", "Pts"]
        case .nhl: return ["W", "L", "Pts"]
        default: return ["W", "L", "Pct"]
        }
    }
    public var url: URL { URL(string: "\(ESPN.base)/v2/sports/\(path)/standings")! }
    /// All games of a month, used to work out recent form.
    public func month(_ yyyymm: String) -> URL { URL(string: "\(ESPN.base)/site/v2/sports/\(path)/scoreboard?dates=\(yyyymm)&limit=500")! }
}

public struct TableGroup: Codable, Hashable, Sendable, Identifiable {
    public struct Row: Codable, Hashable, Sendable, Identifiable {
        public var team: Team
        public var rank: Int
        public var cells: [String]
        /// What the position earns, such as "Champions League".
        public var note: String
        public var noteColor: String
        public var id: String { team.id }
    }
    public var name: String
    public var rows: [Row]
    public var id: String { name }
}

extension ESPN {
    public static func table(_ data: Data, league: TableLeague) -> [TableGroup]? {
        guard let j = J(data: data) else { return nil }
        var groups: [TableGroup] = []
        func walk(_ g: J) {
            let entries = g["standings"]["entries"].array
            if !entries.isEmpty { groups.append(TableGroup(name: g["name"].string, rows: rows(entries, league))) }
            g["children"].array.forEach(walk)
        }
        walk(j)
        return groups.isEmpty ? nil : groups
    }

    private static func rows(_ entries: [J], _ league: TableLeague) -> [TableGroup.Row] {
        let parsed = entries.map { e -> (Int, TableGroup.Row) in
            var s: [String: String] = [:]
            for x in e["stats"].array { s[x["name"].string] = x["displayValue"].string }
            let cells: [String]
            switch league.sport {
            case .soccer, .nwsl: cells = [s["gamesPlayed"], s["pointDifferential"], s["points"]].map { $0 ?? "–" }
            case .nhl: cells = [s["wins"], s["losses"], s["points"]].map { $0 ?? "–" }
            default: cells = [s["wins"], s["losses"], s["winPercent"]].map { $0 ?? "–" }
            }
            let rank = Int(s["rank"] ?? s["playoffSeed"] ?? "") ?? 0
            return (rank, .init(team: team(e["team"]), rank: rank, cells: cells, note: e["note"]["description"].string,
                                noteColor: e["note"]["color"].string.replacingOccurrences(of: "#", with: "")))
        }
        // Ranks can be missing early in a season. Those rows keep the feed's order at the end.
        return parsed.enumerated().sorted { x, y in
            let (p, q) = (x.element.0 == 0 ? Int.max : x.element.0, y.element.0 == 0 ? Int.max : y.element.0)
            return p == q ? x.offset < y.offset : p < q
        }.enumerated().map { i, r in
            var row = r.element.1
            row.rank = i + 1
            return row
        }
    }

    /// Last five results per team, oldest first, from finished games.
    public static func form(_ games: [Game]) -> [String: [Character]] {
        var d: [String: [Character]] = [:]
        for g in games.filter({ $0.state == .over }).sorted(by: { $0.start < $1.start }) {
            guard let a = g.a, let b = g.b, let x = Int(g.scoreA), let y = Int(g.scoreB) else { continue }
            d[a.id, default: []].append(x > y ? "W" : x < y ? "L" : "D")
            d[b.id, default: []].append(y > x ? "W" : y < x ? "L" : "D")
        }
        return d.mapValues { Array($0.suffix(5)) }
    }
}
