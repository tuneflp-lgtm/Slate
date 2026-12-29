import Foundation

public enum Kind: String, Codable, CaseIterable, Sendable, Identifiable {
    case soccer = "Soccer", football = "Football", basketball = "Basketball", hockey = "Hockey", baseball = "Baseball",
         fighting = "Fighting", racing = "Racing", tennis = "Tennis"
    public var id: String { rawValue }
    public var emoji: String {
        switch self {
        case .soccer: return "⚽️"
        case .football: return "🏈"
        case .basketball: return "🏀"
        case .hockey: return "🏒"
        case .baseball: return "⚾️"
        case .fighting: return "🥊"
        case .racing: return "🏎️"
        case .tennis: return "🎾"
        }
    }
}

/// A competition the score feed knows. The number is the feed's own.
public struct League: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var path: String
    public var name: String
    public var tag: String
    public var sport: Sport
    public var logo: String

    public init(_ id: String, _ path: String, _ name: String, _ tag: String, _ sport: Sport, _ logo: String) {
        self.id = id; self.path = path; self.name = name; self.tag = tag; self.sport = sport; self.logo = logo
    }

    public var kind: Kind { Self.kind(path) }
    static func kind(_ path: String) -> Kind {
        switch path.prefix(while: { $0 != "/" }) {
        case "football": return .football
        case "basketball": return .basketball
        case "hockey": return .hockey
        case "baseball": return .baseball
        case "mma": return .fighting
        case "racing": return .racing
        case "tennis": return .tennis
        default: return .soccer
        }
    }

    /// Most watched first.
    public static let all: [League] = [
        League("700", "soccer/eng.1", "Premier League", "EPL", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/23.png"),
        League("775", "soccer/uefa.champions", "Champions League", "UCL", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2.png"),
        League("740", "soccer/esp.1", "LaLiga", "LaLiga", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/15.png"),
        League("730", "soccer/ita.1", "Serie A", "Serie A", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/12.png"),
        League("720", "soccer/ger.1", "Bundesliga", "Bundesliga", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/10.png"),
        League("710", "soccer/fra.1", "Ligue 1", "Ligue 1", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/9.png"),
        League("776", "soccer/uefa.europa", "Europa League", "UEL", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2310.png"),
        League("20296", "soccer/uefa.europa.conf", "Conference League", "UECL", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/20296.png"),
        League("2395", "soccer/uefa.nations", "Nations League", "UNL", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2395.png"),
        League("606", "soccer/fifa.world", "World Cup", "World Cup", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/4.png"),
        League("781", "soccer/uefa.euro", "EURO", "EURO", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/74.png"),
        League("770", "soccer/usa.1", "MLS", "MLS", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/19.png"),
        League("3918", "soccer/eng.fa", "FA Cup", "FA Cup", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/40.png"),
        League("3920", "soccer/eng.league_cup", "Carabao Cup", "Carabao Cup", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/41.png"),
        League("3951", "soccer/esp.copa_del_rey", "Copa del Rey", "Copa del Rey", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/80.png"),
        League("3956", "soccer/ita.coppa_italia", "Coppa Italia", "Coppa Italia", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500/2192.png"),
        League("3954", "soccer/ger.dfb_pokal", "German Cup", "German Cup", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2061.png"),
        League("3952", "soccer/fra.coupe_de_france", "Coupe de France", "Coupe de France", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/182.png"),
        League("760", "soccer/mex.1", "Liga MX", "Liga MX", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/22.png"),
        League("715", "soccer/por.1", "Liga Portugal", "Portugal", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/14.png"),
        League("725", "soccer/ned.1", "Eredivisie", "Eredivisie", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/11.png"),
        League("630", "soccer/bra.1", "Brasileirão", "Brazil", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/85.png"),
        League("745", "soccer/arg.1", "Argentine Primera", "Argentina", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/1.png"),
        League("21231", "soccer/ksa.1", "Saudi Pro League", "Saudi", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2488.png"),
        League("3946", "soccer/tur.1", "Süper Lig", "Süper Lig", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/18.png"),
        League("735", "soccer/sco.1", "Scottish Premiership", "Scotland", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/45.png"),
        League("3901", "soccer/bel.1", "Belgian Pro League", "Belgium", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/6.png"),
        League("3914", "soccer/eng.2", "Championship", "EFL Ch.", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/24.png"),
        League("3915", "soccer/eng.3", "League One", "EFL L1", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/25.png"),
        League("3916", "soccer/eng.4", "League Two", "EFL L2", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/26.png"),
        League("3917", "soccer/eng.5", "National League", "National League", .soccer, ""),
        League("3921", "soccer/esp.2", "LALIGA 2", "LALIGA 2", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500/107.png"),
        League("3927", "soccer/ger.2", "2. Bundesliga", "2. Bundesliga", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500/97.png"),
        League("3931", "soccer/ita.2", "Italian Serie B", "Italian Serie B", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500/99.png"),
        League("3906", "soccer/aus.1", "A-League Men", "A-League Men", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/1308.png"),
        League("783", "soccer/conmebol.libertadores", "Libertadores", "Libertad.", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/58.png"),
        League("5454", "soccer/conmebol.sudamericana", "Sudamericana", "Sudamer.", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/1208.png"),
        League("780", "soccer/conmebol.america", "Copa América", "Copa América", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/83.png"),
        League("3908", "soccer/caf.nations", "Africa Cup of Nations", "AFCON", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/76.png"),
        League("5699", "soccer/concacaf.champions", "Concacaf Champions Cup", "Concacaf Champions Cup", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2298.png"),
        League("4004", "soccer/concacaf.gold", "Gold Cup", "Gold Cup", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/59.png"),
        League("19425", "soccer/concacaf.leagues.cup", "Leagues Cup", "Leagues Cup", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2410.png"),
        League("3922", "soccer/fifa.friendly", "International Friendlies", "Friendly", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/53.png"),
        League("19834", "soccer/club.friendly", "Club Friendlies", "Friendly", .soccer, ""),
        League("5501", "soccer/fifa.cwc", "Club World Cup", "Club World Cup", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/1932.png"),
        League("8097", "soccer/eng.w.1", "Women's Super League", "WSL", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2314.png"),
        League("8301", "soccer/usa.nwsl", "NWSL", "NWSL", .nwsl, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2323.png"),
        League("19483", "soccer/uefa.wchampions", "Women's Champions League", "UWCL", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2408.png"),
        League("795", "soccer/fifa.wwc", "Women's World Cup", "WWC", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/60.png"),
        League("750", "soccer/jpn.1", "J1 League", "J1", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2199.png"),
        League("8316", "soccer/ind.1", "Indian Super League", "Indian Super League", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2334.png"),
        League("3955", "soccer/gre.1", "Greek Super League", "Greek Super League", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500/98.png"),
        League("5337", "soccer/usa.open", "U.S. Open Cup", "U.S. Open Cup", .soccer, "https://a.espncdn.com/i/leaguelogos/soccer/500/69.png"),
        League("46", "basketball/nba", "NBA", "NBA", .nba, "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500-dark/nba.png&w=500&h=500&transparent=true"),
        League("28", "football/nfl", "NFL", "NFL", .nfl, "https://a.espncdn.com/i/teamlogos/leagues/500-dark/nfl.png"),
        League("90", "hockey/nhl", "NHL", "NHL", .nhl, "https://a.espncdn.com/i/teamlogos/leagues/500-dark/nhl.png"),
        League("10", "baseball/mlb", "MLB", "MLB", .mlb, "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500-dark/mlb.png&w=500&h=500&transparent=true"),
        League("23", "football/college-football", "College Football", "NCAAF", .college, "https://a.espncdn.com/redesign/assets/img/icons/NCAASports_Football.png"),
        League("41", "basketball/mens-college-basketball", "Men's College Basketball", "NCAAM", .college, "https://a.espncdn.com/redesign/assets/img/icons/NCAASports_MensBasketball.png"),
        League("54", "basketball/womens-college-basketball", "Women's College Basketball", "NCAAW", .college, "https://a.espncdn.com/redesign/assets/img/icons/NCAASports_WomensBasketball.png"),
        League("59", "basketball/wnba", "WNBA", "WNBA", .wnba, "https://a.espncdn.com/i/teamlogos/leagues/500-dark/wnba.png"),
        League("3321", "mma/ufc", "UFC", "UFC", .ufc, "https://a.espncdn.com/i/teamlogos/leagues/500/ufc.png"),
        League("2030", "racing/f1", "Formula 1", "F1", .f1, "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500/f1.png"),
        League("851", "tennis/atp", "ATP Tennis", "ATP", .tennis, "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-tennis.png"),
        League("900", "tennis/wta", "WTA Tennis", "WTA", .tennis, "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-tennis.png"),
    ]
    static let index = Dictionary(uniqueKeysWithValues: all.enumerated().map { ($1.id, $0) })
    public static func of(_ id: String) -> League? { index[id].map { all[$0] } }

    /// What a new user follows, based on the sports they picked.
    public static func starters(_ sports: [Sport]) -> [League] {
        sports.flatMap { s -> [League] in
            switch s {
            case .soccer: return ["700", "775", "740"].compactMap(of)
            case .college: return ["23", "41"].compactMap(of)
            default: return all.filter { $0.sport == s }
            }
        }
    }
}

extension Game {
    /// The league as the app shows it. Leagues outside the list are built from the feed's own text.
    public var info: League {
        League.of(leagueID) ?? League(leagueID.isEmpty ? league : leagueID, sport == .soccer ? "soccer/" : "", league, league, sport, "")
    }
    public var kind: Kind {
        if let l = League.of(leagueID) { return l.kind }
        switch sport {
        case .soccer, .nwsl: return .soccer
        case .nfl: return .football
        case .nba, .wnba, .college: return .basketball
        case .nhl: return .hockey
        case .mlb: return .baseball
        case .ufc: return .fighting
        case .f1: return .racing
        case .tennis: return .tennis
        }
    }
    public func matches(_ words: [String]) -> Bool {
        let t = Words.fold([a?.name, a?.short, b?.name, b?.short, title, league, info.name, info.tag].compactMap { $0 }.joined(separator: " "))
        return !words.isEmpty && words.allSatisfy { t.contains($0) }
    }
}

extension Team {
    /// Team ids look like "s:600~t:382" or "s:40~l:46~t:4".
    var prefix: String { id.range(of: "t:", options: .backwards).map { String(id[..<$0.upperBound]) } ?? "" }
    var number: String { id.range(of: "t:", options: .backwards).map { String(id[$0.upperBound...]) } ?? id }
    public var path: String {
        for p in id.split(separator: "~") where p.hasPrefix("l:") { if let l = League.of(String(p.dropFirst(2))) { return l.path } }
        return id.hasPrefix("s:600") ? "soccer/all" : ""
    }
    public var kind: Kind { League.kind(path) }
    /// All coming and played games. Soccer needs a second request for the coming ones.
    public var schedules: [URL] {
        guard !path.isEmpty else { return [] }
        let u = "\(ESPN.base)/site/v2/sports/\(path)/teams/\(number)/schedule"
        return (path.hasPrefix("soccer") ? [u, u + "?fixture=true"] : [u]).compactMap(URL.init(string:))
    }
}

extension ESPN {
    public static func schedule(_ data: Data, of t: Team) -> [Game] {
        let sport = League.all.first { $0.path == t.path }?.sport ?? .soccer
        let own = t.id.split(separator: "~").first { $0.hasPrefix("l:") }.map { String($0.dropFirst(2)) } ?? ""
        return (J(data: data)?["events"].array ?? []).compactMap { e in
            let c = e["competitions"][0]
            let two = c["competitors"].array
            guard let start = date(e["date"].string), two.count == 2 else { return nil }
            let home = two.first { $0["homeAway"].string == "home" } ?? two[0], away = two.first { $0["homeAway"].string == "away" } ?? two[1]
            let (l, r) = sport == .soccer ? (home, away) : (away, home)
            func side(_ x: J) -> Team {
                var s = team(x["team"])
                if !s.id.hasPrefix("s:") { s.id = t.prefix + s.id }
                return s
            }
            let st = c["status"]
            var g = Game(id: e["id"].string, sport: sport, league: e["league"]["name"].string, start: start,
                         state: Game.State(rawValue: st["type"]["state"].string) ?? .before, a: side(l), b: side(r))
            g.leagueID = e["league"]["id"].string.isEmpty ? own : e["league"]["id"].string
            if g.league.isEmpty { g.league = League.of(g.leagueID)?.name ?? sport.rawValue }
            g.clock = clock(st, sport)
            if g.state != .before { g.scoreA = l["score"]["displayValue"].string; g.scoreB = r["score"]["displayValue"].string }
            g.broadcasts = c["broadcasts"].array.map { $0["media"]["shortName"].string }.filter { !$0.isEmpty }
            return g
        }
    }

    /// Every team of a league, for its colors.
    public static func teams(_ l: TableLeague) -> URL { URL(string: "\(base)/site/v2/sports/\(l.path)/teams?limit=100")! }
    public static func teams(_ data: Data) -> [Team] {
        (J(data: data)?["sports"][0]["leagues"][0]["teams"].array ?? []).map { team($0["team"]) }
    }
}

/// Channels that belong to a league or a big sports broadcaster, found by name.
public struct SportNetwork: Hashable, Sendable, Identifiable {
    public let name: String
    public let section: String
    let phrases: [String]
    let not: Set<String>
    public var id: String { name }
    init(_ section: String, _ name: String, _ phrases: [String] = [], not: Set<String> = []) {
        self.section = section; self.name = name; self.phrases = phrases.isEmpty ? [Words.words(name).joined(separator: " ")] : phrases; self.not = not
    }

    public static let all: [SportNetwork] = [
        .init("Soccer", "Sky Sports Premier League", ["sky sports premier league", "sky sport premier league", "sky sports pl"]),
        .init("Soccer", "Sky Sports Football", ["sky sports football", "sky sport football"]),
        .init("Soccer", "CBS Sports Golazo", ["golazo"]),
        .init("Soccer", "beIN Sports", ["bein sports", "bein sport"]),
        .init("Soccer", "LaLiga TV", ["laliga tv", "la liga tv"]),
        .init("Football", "NFL Network", ["nfl network", "nfl net"]), .init("Football", "NFL RedZone", ["redzone", "red zone"]),
        .init("Football", "SEC Network"), .init("Football", "Big Ten Network", ["big ten network", "btn"]), .init("Football", "ACC Network"),
        .init("Basketball", "NBA TV", not: ["canada"]), .init("Basketball", "NBA TV Canada"),
        .init("Baseball", "MLB Network", ["mlb network", "mlb net"]), .init("Baseball", "MLB Strike Zone", ["strike zone", "strikezone"]),
        .init("Hockey", "NHL Network", ["nhl network", "nhl net"]),
        .init("Fighting", "UFC Fight Pass", ["fight pass"]),
        .init("Racing", "Sky Sports F1", ["sky sports f1", "sky sport f1"]), .init("Racing", "F1 TV"),
        .init("Tennis", "Tennis Channel"),
        .init("All sports", "ESPN", ["espn"], not: ["2", "3", "4", "5", "u", "news", "deportes", "plus", "extra"]), .init("All sports", "ESPN2", ["espn2", "espn 2"]),
        .init("All sports", "FS1", ["fs1", "fox sports 1"]), .init("All sports", "TNT Sports", ["tnt sports", "tnt sport"]),
        .init("All sports", "Sky Sports Main Event", ["sky sports main event"]), .init("All sports", "USA Network", ["usa network"]),
        .init("All sports", "TSN", ["tsn", "tsn 1", "tsn1"]), .init("All sports", "Sportsnet", ["sportsnet"]),
    ]

    /// Channel ids for each network, in playlist order.
    public static func find(_ channels: [Channel]) -> [String: [String]] {
        var first: [String: [(Int, [String])]] = [:]
        for (i, n) in all.enumerated() { for p in n.phrases { let w = p.split(separator: " ").map(String.init); first[w[0], default: []].append((i, w)) } }
        var out: [String: [String]] = [:]
        for c in channels {
            let w = Words.words(c.name)
            var hit = Set<Int>()
            for i in w.indices {
                for (n, p) in first[w[i]] ?? [] where !hit.contains(n) && i + p.count <= w.count && Array(w[i..<(i + p.count)]) == p && all[n].not.isDisjoint(with: w) {
                    hit.insert(n); out[all[n].id, default: []].append(c.id)
                }
            }
        }
        return out
    }
}
