import Foundation

/// English-language channels known to show the sports in the app, found in a playlist by name.
/// The list was put together from the 2026-27 broadcast rights in the US, UK, Canada and Australia.
public struct SportNetwork: Hashable, Sendable, Identifiable {
    enum Fit: Sendable {
        /// The words anywhere in the name.
        case has
        /// Nothing but the words, apart from tags such as "US|" and "FHD".
        case exact
        /// The words first, with no number after them: "TSN Toronto" but not "TSN 2".
        case lead
        /// A national channel or one of its local stations: "FOX" and "FOX 11 Los Angeles", but not "FOX Kids".
        case station
    }

    public let name: String
    public let section: String
    /// Leagues it often shows, by league id.
    public let leagues: Set<String>
    let phrases: [[String]]
    let fit: Fit
    /// The country it belongs to, for names that other countries use too.
    let home: String
    let not: Set<String>
    public var id: String { name }

    init(_ section: String, _ name: String, _ phrases: [String] = [], _ fit: Fit = .has, home: String = "", not: Set<String> = [], shows: String = "") {
        self.section = section; self.name = name; self.fit = fit; self.home = home; self.not = not
        self.phrases = (phrases.isEmpty ? [name] : phrases).map(Words.words)
        self.leagues = Set(shows.split(separator: " ").compactMap { Self.ids[String($0)] })
    }

    private static let ids = ["epl": "700", "ucl": "775", "liga": "740", "seriea": "730", "bund": "720", "ligue1": "710", "mls": "770", "nwsl": "8301",
                              "nba": "46", "wnba": "59", "nfl": "28", "nhl": "90", "mlb": "10", "cfb": "23", "cbb": "41", "wcbb": "54",
                              "ufc": "3321", "f1": "2030", "atp": "851", "wta": "900"]

    /// "TSN 1", "TSN 2" and so on. The first also answers to the name without a number.
    private static func numbered(_ name: String, _ base: [String], _ numbers: ClosedRange<Int>, _ leagues: String) -> [SportNetwork] {
        numbers.map { n in
            SportNetwork("All sports", "\(name) \(n)", base.flatMap { ["\($0) \(n)", "\($0)\(n)"] + (n == 1 ? [$0] : []) }, .lead, not: ["news"], shows: leagues)
        }
    }

    public static let all: [SportNetwork] = {
        var l: [SportNetwork] = [
            .init("Soccer", "Sky Sports Premier League", ["sky sports premier league", "sky sport premier league", "sky sports pl", "sky sports epl", "sky sp premier league"], shows: "epl"),
            .init("Soccer", "Sky Sports Football", ["sky sports football", "sky sport football", "sky sp football"], shows: "epl"),
            .init("Soccer", "Premier Sports", ["premier sports", "premier sport"], shows: "liga nhl"),
            .init("Soccer", "CBS Sports Golazo", ["golazo"], shows: "ucl seriea nwsl"),
            .init("Soccer", "beIN Sports", ["bein sports", "bein sport", "beinsports"], shows: "liga ligue1 seriea bund"),
            .init("Soccer", "LaLiga TV", ["laliga tv", "la liga tv"], shows: "liga"),
            .init("Soccer", "OneSoccer", ["onesoccer", "one soccer"], shows: "bund"),
            .init("Soccer", "Ligue 1+", ["ligue1 plus", "ligue 1 plus", "ligue1", "ligue 1"], shows: "ligue1"),
            .init("Soccer", "MLS Season Pass", ["mls season pass", "apple tv mls", "mls"], shows: "mls"),
            .init("Soccer", "Stan Sport", ["stan sport", "stan sports"], shows: "epl atp wta"),
            .init("Football", "NFL Network", ["nfl network", "nfl net"], shows: "nfl"),
            .init("Football", "NFL RedZone", ["redzone", "red zone"], shows: "nfl"),
            .init("Football", "SEC Network", ["sec network"], shows: "cfb cbb wcbb"),
            .init("Football", "ACC Network", ["acc network"], shows: "cfb cbb wcbb"),
            .init("Football", "Big Ten Network", ["big ten network", "btn"], shows: "cfb cbb wcbb"),
            .init("Basketball", "NBA TV", ["nba tv"], not: ["canada"], shows: "nba"),
            .init("Basketball", "NBA TV Canada", ["nba tv canada"], shows: "nba"),
            .init("Baseball", "MLB Network", ["mlb network", "mlb net"], shows: "mlb"),
            .init("Baseball", "MLB Strike Zone", ["strike zone", "strikezone"], shows: "mlb"),
            .init("Hockey", "NHL Network", ["nhl network", "nhl net"], shows: "nhl"),
            .init("Fighting", "UFC Fight Pass", ["fight pass"], shows: "ufc"),
            .init("Racing", "Sky Sports F1", ["sky sports f1", "sky sport f1", "sky sp f1"], shows: "f1"),
            .init("Racing", "F1 TV", ["f1 tv"], shows: "f1"),
            .init("Tennis", "Tennis Channel", ["tennis channel"], shows: "atp wta"),
            .init("Tennis", "Sky Sports Tennis", ["sky sports tennis", "sky sport tennis"], shows: "atp wta"),
            .init("All sports", "ESPN", ["espn", "espn 1", "espn1"], .exact, shows: "nfl nba wnba nhl mlb cfb cbb wcbb liga nwsl atp wta"),
            .init("All sports", "ESPN2", ["espn2", "espn 2"], .lead, shows: "nba wnba mlb cfb cbb wcbb liga atp wta"),
            .init("All sports", "ESPNU", ["espnu", "espn u"], .lead, shows: "cfb cbb wcbb"),
            .init("All sports", "FS1", ["fs1", "fox sports 1"], .lead, shows: "mlb cfb cbb mls"),
            .init("All sports", "FS2", ["fs2", "fox sports 2"], .lead),
            .init("All sports", "CBS Sports Network", ["cbs sports network", "cbssn"], shows: "cfb cbb wcbb nwsl"),
            .init("All sports", "USA Network", ["usa network"], home: "USA", shows: "epl bund wnba"),
            .init("All sports", "Sky Sports Main Event", ["sky sports main event", "sky sport main event", "sky sp main event"], shows: "epl nfl nba f1 atp wta"),
            .init("All sports", "Sky Sports Action", ["sky sports action"], shows: "nfl nba"),
            .init("All sports", "Sky Sports Arena", ["sky sports arena"]),
            .init("All sports", "Sky Sports Mix", ["sky sports mix"]),
            .init("All sports", "Sky Sports News", ["sky sports news"]),
        ]
        l += numbered("TNT Sports", ["tnt sports", "tnt sport"], 1...4, "epl ucl seriea mlb nwsl atp wta")
        l += numbered("TSN", ["tsn"], 1...5, "nba nfl nhl ucl liga mls f1 atp wta")
        l += [
            .init("All sports", "Sportsnet", ["sportsnet"], not: ["one", "360", "world", "la", "pittsburgh", "ny", "new"], shows: "nhl nba mlb"),
            .init("All sports", "Sportsnet One", ["sportsnet one", "sn one", "sn1"], shows: "nhl nba mlb"),
            .init("All sports", "Sportsnet 360", ["sportsnet 360", "sn360"], shows: "nhl nba mlb"),
            .init("All sports", "DAZN", ["dazn"], shows: "ucl seriea bund nfl"),
            .init("All sports", "Peacock", ["peacock"], shows: "epl nba nfl"),
            .init("All sports", "Paramount+", ["paramount plus", "paramount sports"], shows: "ucl seriea ufc"),
            .init("All sports", "Prime Video", ["prime video", "amazon prime"], shows: "nfl nba ucl nwsl"),
            .init("All sports", "Fubo Sports", ["fubo"], shows: "epl seriea"),
            .init("All sports", "Kayo Sports", ["kayo"], shows: "nba nfl f1"),
            .init("National TV", "NBC", ["nbc"], .station, home: "USA", shows: "epl nfl nba wnba mlb"),
            .init("National TV", "CBS", ["cbs"], .station, home: "USA", shows: "nfl ucl seriea cfb cbb nwsl wnba ufc"),
            .init("National TV", "ABC", ["abc"], .station, home: "USA", shows: "nba wnba nfl nhl cfb cbb atp wta"),
            .init("National TV", "FOX", ["fox"], .station, home: "USA", shows: "nfl mlb cfb mls"),
            .init("National TV", "TNT", ["tnt"], .exact, home: "USA", shows: "nhl cbb atp wta"),
            .init("National TV", "TBS", ["tbs"], .exact, home: "USA", shows: "mlb nhl cbb"),
            .init("National TV", "ION", ["ion", "ion tv", "ion television"], .exact, home: "USA", shows: "wnba nwsl"),
            .init("National TV", "BBC One", ["bbc one", "bbc 1", "bbc1"], home: "UK", shows: "atp wta"),
            .init("National TV", "BBC Two", ["bbc two", "bbc 2", "bbc2"], home: "UK", shows: "atp wta"),
            .init("National TV", "ITV1", ["itv1", "itv 1", "itv"], .lead, home: "UK", shows: "nhl"),
            .init("National TV", "Channel 4", ["channel 4"], .exact, home: "UK", shows: "f1"),
            .init("National TV", "Channel 5", ["channel 5"], .exact, home: "UK", shows: "nfl"),
            .init("National TV", "CTV", ["ctv"], .station, home: "Canada", not: ["news"], shows: "nfl"),
            .init("National TV", "CBC", ["cbc"], .station, home: "Canada", not: ["news"], shows: "nhl"),
            .init("National TV", "Nine", ["nine", "channel nine", "channel 9"], .exact, home: "Australia", shows: "atp wta"),
        ]
        return l
    }()

    private static let first: [String: [(network: Int, words: [String])]] = {
        var d: [String: [(network: Int, words: [String])]] = [:]
        for (i, n) in all.enumerated() { for p in n.phrases { d[p[0], default: []].append((i, p)) } }
        return d
    }()

    /// The networks a channel's name stands for.
    static func match(_ c: Channel) -> [Int] {
        let w = Words.words(c.name)
        guard w.contains(where: { first[$0] != nil }) else { return [] }
        // Tags at the front go, but "USA Network" must keep its first word.
        let bare = w.filter { !Matcher.noise.contains($0) }
        let core = Matcher.core(w).split(separator: " ").map(String.init)
        var hit: [Int] = []
        for i in w.indices {
            for (n, p) in first[w[i]] ?? [] where !hit.contains(n) {
                let net = all[n]
                if !net.home.isEmpty && !c.country.isEmpty && c.country != net.home { continue }
                if !net.not.isDisjoint(with: w) { continue }
                let fits: Bool
                switch net.fit {
                case .has: fits = w[i...].starts(with: p)
                case .exact: fits = core == p || bare == p
                case .lead: fits = [core, bare].contains { $0.starts(with: p) && ($0.count == p.count || Int($0[p.count]) == nil) }
                case .station: fits = [core, bare].contains { $0.starts(with: p) && ($0.count == p.count || Int($0[p.count]) != nil) }
                }
                if fits { hit.append(n) }
            }
        }
        return hit
    }

    /// Whether the name is on the list.
    public static func knows(_ c: Channel) -> Bool { !match(c).isEmpty }

    /// Channel ids for each network, in playlist order.
    public static func find(_ channels: [Channel]) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for c in channels { for n in match(c) { out[all[n].id, default: []].append(c.id) } }
        return out
    }
}
