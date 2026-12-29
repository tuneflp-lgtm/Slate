import Foundation

/// Team colors, adjusted so white text stays readable on a card.
public enum CardColor {
    /// Red, green and blue from 0 to 1.
    public typealias RGB = [Double]
    static let plain: RGB = [0.15, 0.18, 0.2]

    public static func rgb(_ hex: String) -> RGB? {
        let h = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard h.count == 6, let v = Int(h, radix: 16) else { return nil }
        return [Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255]
    }

    static func luminance(_ c: RGB) -> Double {
        let l = c.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
    }

    public static func pick(_ color: String, _ alt: String) -> RGB {
        let first = rgb(color), second = rgb(alt)
        var c = first ?? second ?? plain
        // Near black or near white says little about a team. Use the other color if that one does.
        func dull(_ c: RGB) -> Bool { let l = luminance(c); return l < 0.012 || l > 0.8 }
        if dull(c), let s = second, !dull(s) { c = s }
        if luminance(c) < 0.012 { c = plain }
        while luminance(c) > 0.16 { c = c.map { $0 * 0.92 } }
        return c
    }
}

extension Channel {
    static let sportWords: Set<String> = [
        "sport", "sports", "deportes", "esportes", "espn", "espn2", "espnu", "espnews", "espn+", "fs1", "fs2", "nba", "nfl", "nhl", "mlb", "mls", "ufc", "f1", "formula", "epl", "laliga",
        "bundesliga", "ligue", "ligue1", "serie", "soccer", "football", "futbol", "fussball", "basketball", "hockey", "baseball", "tennis", "golf", "boxing",
        "ppv", "bein", "dazn", "tnt", "eurosport", "tudn", "sportsnet", "tsn", "rds", "tsn1", "ncaa", "ncaaf", "ncaab", "champions", "premier", "motogp",
        "wwe", "redzone", "peacock", "nbcsn", "usa network", "supersport", "arena", "eleven", "viaplay", "bally", "fanduel", "msg", "yes", "nesn", "cricket", "rugby",
    ]
    public var isSport: Bool {
        !Channel.sportWords.isDisjoint(with: Words.words(name)) || !Channel.sportWords.isDisjoint(with: Words.words(group))
    }
}

/// Big competitions come first in the list of games.
public enum LeagueRank {
    public static let other = 99
    /// As the score feed writes them.
    static let order = [
        "fifa world cup", "uefa champions league", "english premier league", "laliga", "serie a", "bundesliga", "ligue 1", "uefa europa league",
        "uefa european championship", "copa america", "africa cup of nations", "uefa nations league", "mls", "english fa cup", "fa cup", "carabao cup",
        "copa del rey", "uefa conference league", "conmebol libertadores", "liga mx", "liga portugal", "eredivisie", "saudi pro league",
        "efl championship", "coppa italia", "german cup", "brazil serie a", "argentine lpf", "turkish super lig", "spfl premiership",
        "mens international friendly",
    ]
    private static let map = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
    public static func of(_ league: String) -> Int { map[Words.words(league).joined(separator: " ")] ?? other }
}
