import Foundation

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
    /// Soccer tables follow FotMob's layout, the other sports Sofascore's.
    public var isSoccer: Bool { sport == .soccer || sport == .nwsl }
    /// How the rows can be put together.
    public var groupings: [TableGrouping] {
        switch sport {
        case .nba, .nhl, .nfl, .mlb: return [.conference, .division, .league]
        case .wnba: return [.conference, .league]
        default: return []
        }
    }
    public func columns(_ side: TableSide) -> [TableColumn] {
        typealias C = TableColumn
        let start = [C("P", "P", 25), C("W", "W", 25), C("L", "L", 25)]
        if isSoccer {
            return side == .form ? [] : [C("PL", "P", 25), C("W", "W", 23), C("D", "D", 23), C("L", "L", 23), C("+/-", "GOALS", 42), C("GD", "DIFF", 31), C("PTS", "PTS", 30, true)]
        }
        if side == .form { return sport == .nfl ? [C("STR", "STR", 40)] : [C("L10", "L10", sport == .nhl ? 48 : 40), C("STR", "STR", 36)] }
        let short = side != .all
        switch sport {
        case .nhl: return start + [C("OTL", "OTL", 28)] + (short ? [] : [C("GOALS", "GOALS", 56)]) + [C("PTS", "PTS", 34, true)]
        case .nfl: return start + [C("T", "T", 20)] + (short ? [] : [C("DIFF", "DIFF", 38)]) + [C("PCT", "PCT", 40, true)]
        case .mlb: return [C("P", "P", 30), C("W", "W", 30), C("L", "L", 30)] + (short ? [] : [C("DIFF", "DIFF", 38), C("GB", "GB", 32)]) + [C("PCT", "PCT", 40, true)]
        default: return start + (short ? [] : [C("DIFF", "DIFF", 38), C("GB", "GB", 32)]) + [C("PCT", "PCT", 40, true)]
        }
    }
    public var url: URL { URL(string: "\(ESPN.base)/v2/sports/\(path)/standings" + (groupings.contains(.division) ? "?level=3" : ""))! }
    /// All games of a year. A soccer season is put together from the years it touches.
    public func year(_ y: Int) -> URL { URL(string: "\(ESPN.base)/site/v2/sports/\(path)/scoreboard?dates=\(y)&limit=1000")! }
    /// All games of a month, used to work out recent form.
    public func month(_ yyyymm: String) -> URL { URL(string: "\(ESPN.base)/site/v2/sports/\(path)/scoreboard?dates=\(yyyymm)&limit=500")! }
}

public enum TableSide: String, CaseIterable, Sendable { case all = "All", home = "Home", away = "Away", form = "Form" }
public enum TableGrouping: String, CaseIterable, Sendable { case conference = "Conference", division = "Division", league = "League" }

public struct TableColumn: Hashable, Sendable {
    public let title, key: String
    public let width: Double
    public let strong: Bool
    init(_ title: String, _ key: String, _ width: Double, _ strong: Bool = false) { self.title = title; self.key = key; self.width = width; self.strong = strong }
}

public struct TableGroup: Codable, Hashable, Sendable, Identifiable {
    public struct Row: Codable, Hashable, Sendable, Identifiable {
        public var team: Team
        public var rank: Int
        /// The numbers by column key. HOME and ROAD hold records such as "15-7".
        public var stats: [String: String]
        /// What the position earns, such as "Champions League".
        public var note: String
        public var noteColor: String
        public var conference = ""
        public var division = ""
        public var id: String { team.id }
        public subscript(k: String) -> String { stats[k] ?? "–" }
        func number(_ k: String) -> Double { Double(stats[k] ?? "") ?? 0 }
    }
    public var name: String
    public var rows: [Row]
    public var id: String { name }

    /// Numbers the rows again and works out how many games each team is behind the first.
    static func ranked(_ name: String, _ rows: [Row]) -> TableGroup {
        var rows = rows
        let top = rows.first
        for i in rows.indices {
            rows[i].rank = i + 1
            guard let top, rows[i].stats["GB"] != nil else { continue }
            let n = (top.number("W") - rows[i].number("W") + rows[i].number("L") - top.number("L")) / 2
            rows[i].stats["GB"] = n == 0 ? "-" : n == n.rounded() ? String(Int(n)) : String(n)
        }
        return TableGroup(name: name, rows: rows)
    }
}

/// One game of a league season, with only what a table needs.
public struct SeasonGame: Hashable, Sendable {
    public let stage: String
    public let start: Date
    public let home, away: Team
    public let homeGoals, awayGoals: Int
    public let over: Bool
}

extension ESPN {
    /// The table by conference, or whole when the league has none.
    public static func table(_ data: Data, league: TableLeague) -> [TableGroup]? {
        guard let j = J(data: data) else { return nil }
        var groups: [(name: String, rows: [TableGroup.Row])] = []
        func walk(_ g: J, _ above: [String]) {
            let name = g["name"].string
            let entries = g["standings"]["entries"].array
            if !entries.isEmpty {
                // Divisions sit inside a conference.
                let deep = above.count > 1
                let top = deep ? above[1] : name
                let rows = entries.map { e -> TableGroup.Row in
                    var r = row(e, league)
                    r.conference = top
                    r.division = deep ? name : ""
                    return r
                }
                if let i = groups.firstIndex(where: { $0.name == top }) { groups[i].rows += rows } else { groups.append((top, rows)) }
            }
            for c in g["children"].array { walk(c, above + [name]) }
        }
        walk(j, [])
        guard !groups.isEmpty else { return nil }
        // Ranks can be missing early in a season. Those rows keep the feed's order at the end.
        for i in groups.indices {
            groups[i].rows = groups[i].rows.enumerated().sorted { x, y in
                let (p, q) = (x.element.rank == 0 ? Int.max : x.element.rank, y.element.rank == 0 ? Int.max : y.element.rank)
                return p == q ? x.offset < y.offset : p < q
            }.map(\.element)
        }
        let out = groups.map { TableGroup.ranked($0.name, $0.rows) }
        return league.isSoccer ? out : playoffs(out, league)
    }

    private static func row(_ e: J, _ league: TableLeague) -> TableGroup.Row {
        var s: [String: String] = [:]
        // College feeds repeat names for home and away. The first one is the whole season.
        for x in e["stats"].array where s[x["name"].string] == nil { s[x["name"].string] = x["displayValue"].string }
        let n = { (k: String) -> Int in Int(s[k] ?? "") ?? 0 }
        var d: [String: String] = [:]
        d["W"] = s["wins"]; d["L"] = s["losses"]; d["D"] = s["ties"]; d["T"] = s["ties"] ?? "0"
        d["OTL"] = league.sport == .nhl ? s["otLosses"] ?? s["overtimeLosses"] : nil
        d["P"] = s["gamesPlayed"] ?? (s["wins"] == nil ? nil : String(n("wins") + n("losses") + n("ties") + (league.sport == .nhl ? n("otLosses") : 0)))
        d["DIFF"] = s["pointDifferential"]; d["PTS"] = s["points"]; d["PCT"] = s["winPercent"]
        if let f = s["pointsFor"], let a = s["pointsAgainst"] { d["GOALS"] = "\(f)-\(a)" }
        d["GB"] = [.nba, .wnba, .mlb].contains(league.sport) ? "-" : nil
        d["STR"] = s["streak"]; d["HOME"] = s["Home"]; d["ROAD"] = s["Road"]
        d["L10"] = s["Last Ten Games"]?.split(separator: ",").first.map(String.init)
        d["SEED"] = s["playoffSeed"]
        return .init(team: team(e["team"]), rank: Int(s["rank"] ?? s["playoffSeed"] ?? "") ?? 0, stats: d.filter { !$0.value.isEmpty },
                     note: e["note"]["description"].string, noteColor: e["note"]["color"].string.replacingOccurrences(of: "#", with: ""))
    }

    /// The feed marks no playoff places outside soccer, so they follow from each league's rules.
    private static func playoffs(_ groups: [TableGroup], _ league: TableLeague) -> [TableGroup] {
        var places: [String: String] = [:]
        let all = groups.flatMap(\.rows)
        let first = "Playoffs"
        switch league.sport {
        case .wnba: for r in sorted(all, league).prefix(8) { places[r.id] = first }
        case .nhl:
            // Three from each division, then the next two of the conference.
            for g in groups {
                let rows = sorted(g.rows, league)
                guard rows.contains(where: { !$0.division.isEmpty }) else { continue }
                for d in Dictionary(grouping: rows, by: \.division).values { for r in d.prefix(3) { places[r.id] = first } }
                for r in rows.filter({ places[$0.id] == nil }).prefix(2) { places[r.id] = "Wild card" }
            }
        default:
            for r in all {
                let s = Int(r["SEED"]) ?? 99
                switch league.sport {
                case .nba: places[r.id] = s <= 6 ? first : s <= 10 ? "Play-in" : nil
                case .nfl: places[r.id] = s <= 4 ? "Division winner" : s <= 7 ? "Wild card" : nil
                case .mlb: places[r.id] = s <= 3 ? "Division winner" : s <= 6 ? "Wild card" : nil
                default: break
                }
            }
        }
        return groups.map { g in
            var g = g
            for i in g.rows.indices { if let p = places[g.rows[i].id] { g.rows[i].note = p; g.rows[i].noteColor = p == "Play-in" || p == "Wild card" ? "F2C14E" : "57C785" } }
            return g
        }
    }

    private static func sorted(_ rows: [TableGroup.Row], _ league: TableLeague) -> [TableGroup.Row] {
        let keys = league.isSoccer ? ["PTS", "DIFF", "GF"] : league.sport == .nhl ? ["PTS", "W"] : ["PCT", "W"]
        return rows.enumerated().sorted { x, y in
            for k in keys { let (a, b) = (x.element.number(k), y.element.number(k)); if a != b { return a > b } }
            return x.offset < y.offset
        }.map(\.element)
    }

    public static func group(_ groups: [TableGroup], by: TableGrouping, league: TableLeague) -> [TableGroup] {
        switch by {
        case .conference: return groups
        case .league: return [.ranked(league.name, sorted(groups.flatMap(\.rows), league))]
        case .division:
            var names: [String] = []
            let rows = groups.flatMap(\.rows)
            for r in rows where !names.contains(r.division) { names.append(r.division) }
            return names.sorted().map { n in .ranked(n, sorted(rows.filter { $0.division == n }, league)) }
        }
    }

    // MARK: Home and away

    /// The table of home or away games. Soccer needs the season's games for it, the other sports have the records in the table.
    /// Nil while the numbers are missing.
    public static func side(_ groups: [TableGroup], home: Bool, league: TableLeague, season: [SeasonGame]) -> [TableGroup]? {
        var stats: [String: [String: String]] = [:]
        if league.isSoccer {
            guard !season.isEmpty else { return nil }
            var n: [String: [Int]] = [:]                     // won, drawn, lost, for, against
            for g in season {
                let id = (home ? g.home : g.away).id, f = home ? g.homeGoals : g.awayGoals, a = home ? g.awayGoals : g.homeGoals
                var x = n[id] ?? [0, 0, 0, 0, 0]
                x[f > a ? 0 : f == a ? 1 : 2] += 1; x[3] += f; x[4] += a
                n[id] = x
            }
            for r in groups.flatMap(\.rows) {
                let x = n[r.id] ?? [0, 0, 0, 0, 0], d = x[3] - x[4]
                stats[r.id] = ["P": "\(x[0] + x[1] + x[2])", "W": "\(x[0])", "D": "\(x[1])", "L": "\(x[2])", "GOALS": "\(x[3])-\(x[4])", "GF": "\(x[3])",
                               "DIFF": d > 0 ? "+\(d)" : "\(d)", "PTS": "\(x[0] * 3 + x[1])"]
            }
        } else {
            for r in groups.flatMap(\.rows) {
                let x = (r.stats[home ? "HOME" : "ROAD"] ?? "").split(separator: "-").compactMap { Int($0) }
                guard x.count > 1 else { continue }
                let last = x.count > 2 ? x[2] : 0, p = x[0] + x[1] + last
                let share = p == 0 ? 0 : (Double(x[0]) + (league.sport == .nfl ? Double(last) / 2 : 0)) / Double(p)
                let pct = String(Int((share * 1000).rounded()))
                stats[r.id] = ["P": "\(p)", "W": "\(x[0])", "L": "\(x[1])", "T": "\(last)", "OTL": "\(last)", "PTS": "\(x[0] * 2 + last)",
                               "PCT": share == 1 ? "1.000" : "." + String(repeating: "0", count: 3 - pct.count) + pct]
            }
            guard !stats.isEmpty else { return nil }
        }
        return groups.map { g in
            let rows = g.rows.map { r -> TableGroup.Row in var r = r; r.stats = stats[r.id] ?? [:]; r.note = ""; r.noteColor = ""; return r }
            return .ranked(g.name, sorted(rows, league))
        }
    }

    public static func season(_ data: Data) -> [SeasonGame] {
        (J(data: data)?["events"].array ?? []).compactMap { e in
            let c = e["competitions"][0]["competitors"].array
            guard let start = date(e["date"].string), let h = c.first(where: { $0["homeAway"].string == "home" }), let a = c.first(where: { $0["homeAway"].string == "away" }) else { return nil }
            return SeasonGame(stage: e["season"]["slug"].string, start: start, home: team(h["team"]), away: team(a["team"]),
                              homeGoals: h["score"].int, awayGoals: a["score"].int, over: e["status"]["type"]["completed"].bool)
        }
    }

    /// The finished games that make up this table. A year of games also holds playoffs and the end of the season before,
    /// so the part is taken that gives the same number of games as the table. Empty when none does.
    public static func counted(_ games: [SeasonGame], in groups: [TableGroup]) -> [SeasonGame] {
        let rows = groups.flatMap(\.rows)
        var best: [SeasonGame] = [], score = 0
        for g in Dictionary(grouping: games.filter(\.over), by: \.stage).values {
            let all = g.sorted { $0.start > $1.start }
            // Two seasons can share a name. A summer lies between them.
            var part: [SeasonGame] = []
            for x in all {
                if let l = part.last, l.start.timeIntervalSince(x.start) > 60 * 86400 { break }
                part.append(x)
            }
            var n: [String: Int] = [:]
            for x in part { n[x.home.id, default: 0] += 1; n[x.away.id, default: 0] += 1 }
            let fit = rows.filter { Int($0["P"]) == n[$0.id] ?? 0 && n[$0.id] != nil }.count
            if fit > score { score = fit; best = part }
        }
        return Double(score) >= Double(rows.count) * 0.8 ? best : []
    }

    /// Last five league results per team, oldest first.
    public static func form(season: [SeasonGame]) -> [String: [Character]] {
        var d: [String: [Character]] = [:]
        for g in season.sorted(by: { $0.start < $1.start }) {
            let x = g.homeGoals - g.awayGoals
            d[g.home.id, default: []].append(x > 0 ? "W" : x < 0 ? "L" : "D")
            d[g.away.id, default: []].append(x < 0 ? "W" : x > 0 ? "L" : "D")
        }
        return d.mapValues { Array($0.suffix(5)) }
    }

    /// The next opponent of every team.
    public static func next(_ games: [SeasonGame], after now: Date) -> [String: Team] {
        var d: [String: Team] = [:]
        for g in games.filter({ !$0.over && $0.start > now }).sorted(by: { $0.start < $1.start }) {
            if d[g.home.id] == nil { d[g.home.id] = g.away }
            if d[g.away.id] == nil { d[g.away.id] = g.home }
        }
        return d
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
