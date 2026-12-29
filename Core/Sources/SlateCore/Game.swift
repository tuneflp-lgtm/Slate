import Foundation

public enum Sport: String, Codable, CaseIterable, Sendable, Identifiable {
    case soccer = "Soccer", nba = "NBA", wnba = "WNBA", nwsl = "NWSL", nhl = "NHL", nfl = "NFL", mlb = "MLB", college = "College",
         ufc = "UFC", f1 = "F1", tennis = "Tennis"
    public var id: String { rawValue }
}

public struct Team: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var short: String
    public var nick: String
    public var place: String
    public var abbr: String
    /// Hex colors, without "#". Can be empty.
    public var color: String
    public var alt: String
    public var logo: String
    public var logoDark: String

    public init(id: String, name: String, short: String, nick: String = "", place: String = "", abbr: String = "",
                color: String = "", alt: String = "", logo: String = "", logoDark: String = "") {
        self.id = id; self.name = name; self.short = short; self.nick = nick; self.place = place; self.abbr = abbr
        self.color = color; self.alt = alt; self.logo = logo; self.logoDark = logoDark
    }
}

public struct Game: Codable, Hashable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable { case before = "pre", live = "in", over = "post" }
    public var id: String
    public var sport: Sport
    public var league: String
    /// The feed's number for the league.
    public var leagueID = ""
    public var start: Date
    public var state: State
    /// "63'", "8:39 - 3rd", "Final".
    public var clock: String
    /// Shown on the left. Empty for events without two teams, such as a race.
    public var a: Team?
    public var b: Team?
    public var scoreA: String
    public var scoreB: String
    /// Name of the event when there are no two teams.
    public var title: String
    /// Channels that carry it, as named by the score feed.
    public var broadcasts: [String]

    public init(id: String, sport: Sport, league: String, start: Date, state: State, clock: String = "", a: Team? = nil,
                b: Team? = nil, scoreA: String = "", scoreB: String = "", title: String = "", broadcasts: [String] = []) {
        self.id = id; self.sport = sport; self.league = league; self.start = start; self.state = state; self.clock = clock
        self.a = a; self.b = b; self.scoreA = scoreA; self.scoreB = scoreB; self.title = title; self.broadcasts = broadcasts
    }

    public var name: String {
        if let a, let b { return "\(a.short) v \(b.short)" }
        return title
    }
}
