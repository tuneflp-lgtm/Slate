import XCTest
@testable import SlateCore

func fixture(_ n: String) throws -> Data {
    try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: n, withExtension: "json", subdirectory: "Fixtures")))
}

final class PlaylistTests: XCTestCase {
    func testM3U() {
        let text = """
        #EXTM3U url-tvg="http://a.test/guide.xml"
        #EXTINF:-1 tvg-id="sky.uk" tvg-name="x" tvg-logo="http://a.test/l.png" group-title="UK | Sports, live",UK| SKY SPORTS MAIN FHD
        http://a.test/live/u/p/1.ts
        #EXTINF:-1 group-title="Movies",Some film
        http://a.test/movie/u/p/2.mp4
        #EXTINF:-1,Plain
        #EXTGRP:Other
        http://a.test/3.m3u8
        """
        let r = M3U.parse(Data(text.utf8), playlist: "p")
        XCTAssertEqual(r.guideURL, "http://a.test/guide.xml")
        XCTAssertEqual(r.channels.map(\.name), ["UK| SKY SPORTS MAIN FHD", "Plain"])
        XCTAssertEqual(r.channels[0].group, "UK | Sports, live")
        XCTAssertEqual(r.channels[0].country, "UK")
        XCTAssertEqual(r.channels[0].quality, .fhd)
    }

    func testXtream() throws {
        let x = try XCTUnwrap(Xtream(m3uLink: "http://h.test:8080/get.php?username=a%2Bb&password=c%2Fd&type=m3u_plus"))
        XCTAssertEqual(x.server, "http://h.test:8080")
        XCTAssertEqual(x.user, "a+b")
        XCTAssertEqual(x.api("get_live_streams")?.absoluteString, "http://h.test:8080/player_api.php?username=a%2Bb&password=c/d&action=get_live_streams")
        XCTAssertEqual(x.stream(7, .hls)?.absoluteString, "http://h.test:8080/live/a+b/c%2Fd/7.m3u8")
        let cats = Xtream.categories(Data(#"[{"category_id":"4","category_name":"USA SPORTS"}]"#.utf8))
        let c = Xtream.channels(Data(#"[{"stream_id":"12","name":"ESPN HD","category_id":4,"stream_icon":null,"epg_channel_id":"espn.us"},{"stream_id":0,"name":"x"}]"#.utf8), categories: cats, playlist: "p")
        XCTAssertEqual(c.count, 1)
        XCTAssertEqual(c[0].country, "USA")
        let a = Xtream.account(Data(#"{"user_info":{"auth":1,"status":"Active","max_connections":"2","exp_date":"1800000000"}}"#.utf8))
        XCTAssertEqual(a?.maxConnections, 2)
        XCTAssertEqual(a?.ok, true)
    }

    func testLabels() {
        func t(_ n: String, _ g: String = "") -> String { let d = ChannelLabel.detect(name: n, group: g); return d.language + "/" + d.country }
        XCTAssertEqual(t("US: ESPN"), "English/USA")
        XCTAssertEqual(t("[DE] Sky Sport"), "German/Germany")
        XCTAssertEqual(t("CA| FR: RDS"), "French/Canada")
        XCTAssertEqual(t("US| TUDN"), "Spanish/USA")
        XCTAssertEqual(t("beIN Sports 1", "AR | SPORTS"), "Arabic/")
        XCTAssertEqual(t("No Limits TV"), "/")
        XCTAssertEqual(t("NBA 1: Lakers v Celtics"), "/")
    }

    func testFilter() {
        var f = ChannelFilter()
        f.languages = ["English"]; f.countries = ["UK"]
        func ok(_ n: String, _ g: String = "") -> Bool { f.allows(Channel(id: n, playlist: "p", name: n, group: g)) }
        XCTAssertTrue(ok("UK| Sky")); XCTAssertFalse(ok("US| ESPN")); XCTAssertFalse(ok("FR| Canal"))
        // Nothing to go by: out, unless the name is on the list.
        XCTAssertFalse(ok("Event 1")); XCTAssertFalse(ok("EN| Movies 1"))
        XCTAssertTrue(ok("Sky Sports Main Event HD")); XCTAssertTrue(ok("EN| TNT Sports 1")); XCTAssertFalse(ok("CBS Reality"))
        f.hiddenGroups = ["24/7"]
        XCTAssertFalse(ok("UK| Sky", "24/7"))
        XCTAssertEqual(ChannelFilter().hides(Channel(id: "", playlist: "", name: "Event 1", group: "")), nil)
        f.languages = ["Spanish"]; f.countries = []
        XCTAssertFalse(ok("Sky Sports Main Event HD"))
        // Settings from an older version still load.
        XCTAssertEqual(try? JSONDecoder().decode(ChannelFilter.self, from: Data(#"{"languages":["English"],"countries":[],"keepUnlabelled":true,"hideAdult":true}"#.utf8)).languages, ["English"])
        f = ChannelFilter()
        XCTAssertFalse(ok("UK| x", "XXX"))
    }

    func testSavedList() {
        let list = [Channel(id: "p:1", playlist: "p", name: "UK| A\tB", group: "é", logo: "l", guideID: "g", url: "http://a", streamID: 3)]
        let back = ChannelFile.decode(ChannelFile.encode(list))
        XCTAssertEqual(back?.first?.name, "UK| A B")
        XCTAssertEqual(back?.first?.country, "UK")
        XCTAssertEqual(back?.first?.group, "é")
        XCTAssertNil(ChannelFile.decode(Data("junk".utf8)))
    }
}

final class FeedTests: XCTestCase {
    func testScoreboards() throws {
        let s = try XCTUnwrap(ESPN.games(fixture("soccer"), sport: .soccer))
        XCTAssertEqual(s.count, 6)
        for g in s { XCTAssertNotNil(g.a); XCTAssertFalse(g.league.isEmpty); XCTAssertFalse(g.a!.logo.isEmpty) }
        let n = try XCTUnwrap(ESPN.games(fixture("nba"), sport: .nba))
        XCTAssertEqual(n.count, 4)
        XCTAssertFalse(n[0].a!.color.isEmpty)
        for (f, sp) in [("ufc", Sport.ufc), ("f1", .f1), ("tennis", .tennis)] {
            let g = try XCTUnwrap(ESPN.games(fixture(f), sport: sp))
            XCTAssertEqual(g.count, 1, f); XCTAssertNil(g[0].a); XCTAssertFalse(g[0].title.isEmpty)
            print(f, g[0])
        }
        print(s.map { "\($0.name) | \($0.league) | \($0.clock) \($0.scoreA)-\($0.scoreB) \($0.broadcasts)" })
        XCTAssertNil(ESPN.games(Data("<html>".utf8), sport: .nba))
        XCTAssertEqual(ESPN.date("2026-12-29T19:30Z")?.timeIntervalSince1970, 1798572600)
    }

    func testTables() throws {
        let l = TableLeague.all
        let e = try XCTUnwrap(ESPN.table(fixture("eplt"), league: l[0]))
        XCTAssertEqual(e.count, 1); XCTAssertEqual(e[0].rows.count, 20); XCTAssertEqual(Set(l[0].columns(.all).map { e[0].rows[0][$0.key] }).contains("–"), false)
        let pts = e[0].rows.map { Int($0["PTS"]) ?? -1 }
        XCTAssertEqual(pts, pts.sorted(by: >))
        let n = try XCTUnwrap(ESPN.table(fixture("nbat"), league: l.first { $0.name == "NBA" }!))
        XCTAssertEqual(n.map(\.rows.count), [15, 15])
        let h = try XCTUnwrap(ESPN.table(fixture("nhlt"), league: l.first { $0.name == "NHL" }!))
        XCTAssertEqual(h.map(\.rows.count), [16, 16])
        for (t, g) in [(l[0], e), (l.first { $0.name == "NBA" }!, n), (l.first { $0.name == "NHL" }!, h)] {
            for r in g.flatMap(\.rows) { for c in t.columns(.all) { XCTAssertNotEqual(r[c.key], "–", "\(r.team.name) \(c.title)") } }
        }
        let form = ESPN.form(try XCTUnwrap(ESPN.games(fixture("eplmonth"), sport: .soccer)))
        XCTAssertGreaterThan(e[0].rows.filter { form[$0.id] != nil }.count, 15)
    }

    /// Runs on saved feeds when SLATE_FEEDS names a folder.
    func testSavedFeeds() throws {
        guard let f = ProcessInfo.processInfo.environment["SLATE_FEEDS"] else { return }
        for l in TableLeague.all {
            let n = l.path.replacingOccurrences(of: "/", with: "_")
            guard let d = try? Data(contentsOf: URL(fileURLWithPath: "\(f)/\(l.isSoccer ? "" : "d_")\(n).json")) else { continue }
            let t = try XCTUnwrap(ESPN.table(d, league: l))
            var games: [SeasonGame] = []
            if l.isSoccer, let y = try? Data(contentsOf: URL(fileURLWithPath: "\(f)/y_\(n).json")) { let a = Date(); games = ESPN.counted(ESPN.season(y), in: t); print("season", -a.timeIntervalSinceNow) }
            for (s, x) in [(TableSide.all, t), (.home, ESPN.side(t, home: true, league: l, season: games) ?? []), (.form, t)] {
                print("==", l.name, s.rawValue, l.columns(s).map(\.title), games.count)
                for g in x { for r in g.rows.prefix(s == .all ? 9 : 3) { print(g.name.prefix(8), r.rank, r.team.short, l.columns(s).map { r[$0.key] }, r.note, r.division) } }
            }
        }
    }

    func testTableSides() throws {
        let nba = TableLeague.all.first { $0.name == "NBA" }!, epl = TableLeague.all[0]
        // Divisions inside conferences, as the feed sends them with level=3.
        func e(_ n: String, _ w: Int, _ l: Int, _ seed: Int, _ home: String) -> String {
            #"{"team":{"id":"\#(n)","displayName":"\#(n)"},"stats":[{"name":"wins","displayValue":"\#(w)"},{"name":"losses","displayValue":"\#(l)"},{"name":"winPercent","displayValue":"\#(Double(w) / Double(w + l))"},{"name":"playoffSeed","displayValue":"\#(seed)"},{"name":"Home","displayValue":"\#(home)"}]}"#
        }
        func d(_ n: String, _ x: [String]) -> String { #"{"name":"\#(n)","standings":{"entries":[\#(x.joined(separator: ","))]}}"# }
        let j = #"{"name":"NBA","children":[{"name":"East","children":["# + d("Atlantic", [e("a", 10, 10, 7, "9-1"), e("b", 15, 5, 1, "5-5")]) + "," + d("Central", [e("c", 13, 8, 2, "0-0")]) + #"]},{"name":"West","children":["# + d("Pacific", [e("x", 16, 4, 1, "8-2")]) + "]}]}"
        let t = try XCTUnwrap(ESPN.table(Data(j.utf8), league: nba))
        XCTAssertEqual(t.map(\.name), ["East", "West"])
        XCTAssertEqual(t[0].rows.map(\.id), ["b", "c", "a"])
        XCTAssertEqual(t[0].rows.map { $0["GB"] }, ["-", "2.5", "5"])
        XCTAssertEqual(t[0].rows.map(\.note), ["Playoffs", "Playoffs", "Play-in"])
        XCTAssertEqual(ESPN.group(t, by: .division, league: nba).map(\.name), ["Atlantic", "Central", "Pacific"])
        XCTAssertEqual(ESPN.group(t, by: .league, league: nba)[0].rows.map(\.id), ["x", "b", "c", "a"])
        let h = try XCTUnwrap(ESPN.side(t, home: true, league: nba, season: []))
        XCTAssertEqual(h[0].rows.map { "\($0.id) \($0["P"]) \($0["PCT"])" }, ["a 10 .900", "b 10 .500", "c 0 .000"])

        // Soccer: the end of last season and a cup stage stay out.
        func g(_ s: String, _ day: Double, _ a: String, _ b: String, _ x: Int, _ y: Int, _ over: Bool = true) -> SeasonGame {
            SeasonGame(stage: s, start: Date(timeIntervalSince1970: day * 86400), home: Team(id: a, name: a, short: a), away: Team(id: b, name: b, short: b), homeGoals: x, awayGoals: y, over: over)
        }
        let games = [g("league", 10, "a", "b", 5, 0), g("league", 200, "a", "b", 2, 1), g("league", 207, "b", "a", 0, 0), g("final", 210, "a", "b", 9, 0), g("league", 220, "b", "a", 0, 0, false)]
        func r(_ n: String) -> TableGroup.Row { .init(team: Team(id: n, name: n, short: n), rank: 1, stats: ["P": "2"], note: "", noteColor: "") }
        let table = [TableGroup(name: "T", rows: [r("b"), r("a")])]
        let s = ESPN.counted(games, in: table)
        XCTAssertEqual(s.count, 2)
        let away = try XCTUnwrap(ESPN.side(table, home: false, league: epl, season: s))
        XCTAssertEqual(away[0].rows.map { "\($0.id) \($0["GOALS"]) \($0["PTS"])" }, ["a 0-0 1", "b 1-2 0"])
        XCTAssertEqual(ESPN.form(season: s)["a"], ["W", "D"])
        XCTAssertEqual(ESPN.next(games, after: Date(timeIntervalSince1970: 211 * 86400))["a"]?.id, "b")
        XCTAssertTrue(ESPN.counted(games, in: [TableGroup(name: "T", rows: [r("z")])]).isEmpty)
    }

    func testGuide() {
        let x = """
        <tv><channel id="a"/><programme start="20261229193000 +0100" stop="20261229213000 +0100" channel="Sky.UK"><title>Football &amp; more</title><sub-title>Arsenal v Chelsea</sub-title></programme>
        <programme start="20261229193000 +0000" stop="20261229213000 +0000" channel="other"><title>X</title></programme>
        <programme start="20261201193000 +0000" stop="20261201213000 +0000" channel="sky.uk"><title>Old</title></programme></tv>
        """
        let t = ESPN.date("2026-12-29T12:00Z")!
        let p = GuideParser(channels: ["sky.uk": t.addingTimeInterval(86400)], from: t).parse(Data(x.utf8))
        XCTAssertEqual(p.count, 1)
        XCTAssertEqual(p[0].title, "Football & more: Arsenal v Chelsea")
        XCTAssertEqual(p[0].start, ESPN.date("2026-12-29T18:30Z"))
        XCTAssertEqual(GuideFile.decode(GuideFile.encode(p)), p)
    }
}

final class MatcherTests: XCTestCase {
    let t0 = ESPN.date("2026-12-29T19:30Z")!
    func team(_ n: String, _ s: String, _ nick: String = "", _ place: String = "") -> Team { Team(id: n, name: n, short: s, nick: nick, place: place) }
    func game(_ id: String, _ sp: Sport, _ lg: String, _ a: Team, _ b: Team, _ tv: [String] = [], _ st: Game.State = .before, _ dt: Double = 0) -> Game {
        Game(id: id, sport: sp, league: lg, start: t0.addingTimeInterval(dt), state: st, a: a, b: b, broadcasts: tv)
    }
    lazy var games: [Game] = [
        game("mu", .soccer, "English Premier League", team("Manchester United", "Man United"), team("Newcastle United", "Newcastle"), ["USA Net", "Peacock"]),
        game("ww", .soccer, "English Premier League", team("Wolverhampton Wanderers", "Wolves"), team("Tottenham Hotspur", "Spurs")),
        game("ps", .soccer, "French Ligue 1", team("Paris Saint-Germain", "PSG"), team("Marseille", "Marseille")),
        game("lk", .nba, "NBA", team("Boston Celtics", "Celtics", "Celtics", "Boston"), team("Los Angeles Lakers", "Lakers", "Lakers", "Los Angeles"), ["ESPN"]),
        game("sm", .nba, "NBA", team("San Antonio Spurs", "Spurs", "Spurs", "San Antonio"), team("Minnesota Timberwolves", "Timberwolves", "Timberwolves", "Minnesota")),
        game("ny", .nhl, "NHL", team("New York Rangers", "Rangers", "Rangers", "New York"), team("Los Angeles Kings", "Kings", "Kings", "Los Angeles"), ["NHL Net"]),
        Game(id: "uf", sport: .ufc, league: "UFC", start: t0, state: .before, title: "UFC 324: Gaethje vs. Pimblett"),
    ]
    func run(_ names: [(String, String)], guide: [Programme] = []) -> [String: String] {
        let ch = names.map { Channel(id: $0.0, playlist: "p", name: $0.0, group: $0.1, guideID: $0.0 == "UK| TNT 1" ? "TNT.uk" : "") }
        let l = Matcher(games: games).link(channels: ch, programmes: guide)
        var d: [String: String] = [:]
        for (g, list) in l.games { for c in list { d[c.channel] = (d[c.channel].map { $0 + "," } ?? "") + "\(g):\(c.reason)" } }
        return d
    }

    func testLinks() {
        let guide = [Programme(channel: "tnt.uk", start: t0.addingTimeInterval(-1800), end: t0.addingTimeInterval(7200), title: "Live: Man Utd v Newcastle")]
        let d = run([
            ("EPL 03: Manchester United vs Newcastle United 19:30", ""), ("UK| MAN UTD V NEWCASTLE FHD", ""),
            ("Wolves v Spurs", "EPL"), ("NBA 05 | Spurs @ Timberwolves", "NBA"), ("LIGUE1+ | PSG - Olympique Marseille", ""),
            ("NBA: LOS ANGELES LAKERS", "NBA TEAMS"), ("US| ESPN FHD", ""), ("US: USA NETWORK HD", ""), ("US| NHL NETWORK", ""),
            ("UK| TNT 1", ""), ("PPV 1: UFC 324", ""), ("Man United v Newcastle U21", ""), ("WSL: Manchester United v Newcastle", ""),
            ("Replay: Man Utd v Newcastle", ""), ("UK| MUTV Manchester United", "UK SPORTS"), ("EVENT 7: Newcastle", "Live events"),
            ("US| FOX 11 Los Angeles", "US LOCALS"), ("Magic FM", ""), ("CNN", ""), ("US| ESPN 2", ""), ("New York Kings of Comedy", ""),
        ], guide: guide)
        XCTAssertEqual(d, [
            "EPL 03: Manchester United vs Newcastle United 19:30": "mu:name", "UK| MAN UTD V NEWCASTLE FHD": "mu:name",
            "Wolves v Spurs": "ww:name", "NBA 05 | Spurs @ Timberwolves": "sm:name", "LIGUE1+ | PSG - Olympique Marseille": "ps:name",
            "NBA: LOS ANGELES LAKERS": "lk:teamChannel", "US| ESPN FHD": "lk:broadcaster", "US: USA NETWORK HD": "mu:broadcaster",
            "US| NHL NETWORK": "ny:broadcaster", "UK| TNT 1": "mu:guide", "PPV 1: UFC 324": "uf:name",
        ])
    }

    func testRealFeedGames() throws {
        let g = try XCTUnwrap(ESPN.games(fixture("soccer"), sport: .soccer)) + XCTUnwrap(ESPN.games(fixture("nba"), sport: .nba))
        let ch = g.map { Channel(id: $0.id, playlist: "p", name: "Event | \($0.a!.name) vs \($0.b!.name) FHD", group: "") }
        let women = g.map { $0.league + $0.a!.name }
        let l = Matcher(games: g).link(channels: ch)
        for (i, x) in g.enumerated() where !women[i].lowercased().contains("women") {
            XCTAssertEqual(l.games[x.id]?.map(\.channel), [x.id], x.name)
        }
    }

    /// A large playlist has to be ready in moments.
    func testSpeed() {
        let base = ["US| ESPN FHD", "UK| SKY SPORTS MAIN EVENT HD", "NBA 03: Boston Celtics @ Los Angeles Lakers", "FR| CANAL+ SPORT", "24/7 The Simpsons"]
        var ch: [Channel] = []
        let a = Date()
        for i in 0..<60_000 { ch.append(Channel(id: "p:\(i)", playlist: "p", name: base[i % 5] + " \(i)", group: "GROUP \(i % 200)")) }
        let b = Date()
        let data = ChannelFile.encode(ch)
        let c = Date()
        _ = ChannelFile.decode(data)
        let d = Date()
        _ = Matcher(games: games).link(channels: ch)
        let e = Date()
        print("60k: make \(b.timeIntervalSince(a)) save \(c.timeIntervalSince(b)) load \(d.timeIntervalSince(c)) match \(e.timeIntervalSince(d))")
    }
}

final class LookTests: XCTestCase {
    func testCastMessage() throws {
        let a = CastMessage(source: "slate", target: "receiver-0", space: "urn:x", text: String(repeating: "é{}", count: 100)), b = CastMessage(source: "x", target: "*", space: "y", text: "{}")
        XCTAssertEqual([UInt8](b.packed), [0, 0, 0, 17, 8, 0, 18, 1, 120, 26, 1, 42, 34, 1, 121, 40, 0, 50, 2, 123, 125])
        var d = a.packed + b.packed.dropLast(3)
        XCTAssertEqual(try CastMessage.next(&d), a)
        XCTAssertNil(try CastMessage.next(&d))
        d.append(b.packed.suffix(3))
        XCTAssertEqual(try CastMessage.next(&d), b)
        XCTAssertTrue(d.isEmpty)
        var bad = Data([0, 0, 0, 3, 18, 200, 1])
        XCTAssertThrowsError(try CastMessage.next(&bad))
        var huge = Data([255, 0, 0, 0])
        XCTAssertThrowsError(try CastMessage.next(&huge))
    }

    func testRewrite() {
        let t = "#EXTM3U\r\n#EXT-X-KEY:METHOD=AES-128,URI=\"k.key\",IV=0x1\n#EXTINF:6,\nseg/1.ts?a=b\n/abs/2.ts\nhttp://o.test/3.ts\n"
        XCTAssertEqual(HLS.rewrite(t, base: URL(string: "http://h.test/live/x/i.m3u8")!) { "P(\($0.absoluteString))" },
                       "#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI=\"P(http://h.test/live/x/k.key)\",IV=0x1\n#EXTINF:6,\nP(http://h.test/live/x/seg/1.ts?a=b)\nP(http://h.test/abs/2.ts)\nP(http://o.test/3.ts)\n")
    }

    func testWomensLeagues() {
        XCTAssertEqual(League.starters([.wnba, .nwsl]).map(\.name), ["NWSL", "WNBA"].sorted { a, _ in a == "WNBA" })
        XCTAssertFalse(League.starters([.nba]).contains { $0.name == "WNBA" })
        var g = Game(id: "w", sport: .wnba, league: "WNBA", start: Date(), state: .live, a: Team(id: "a", name: "Las Vegas Aces", short: "Aces"), b: Team(id: "b", name: "New York Liberty", short: "Liberty"))
        g.leagueID = "59"
        let l = Matcher(games: [g]).link(channels: [Channel(id: "c", playlist: "p", name: "US| EVENT 3: Aces v Liberty", group: "")])
        XCTAssertEqual(l.games["w"]?.count, 1)
    }

    func testCardColors() {
        XCTAssertEqual(CardColor.pick("C8102E", "FFFFFF"), CardColor.pick("c8102e", ""))
        XCTAssertEqual(CardColor.pick("000000", "C8102E"), CardColor.pick("C8102E", ""))
        // White text has to stay readable on every card.
        for c in ["FFFFFF", "FFD23F", "00FF00", "C8102E", "000000", "", "zz"] {
            XCTAssertLessThan(CardColor.luminance(CardColor.pick(c, "")), 0.19, c)
        }
    }

    func testSportChannels() {
        func s(_ n: String, _ g: String) -> Bool { Channel(id: n, playlist: "p", name: n, group: g).isSport }
        XCTAssertTrue(s("US| ESPN 2", "USA")); XCTAssertTrue(s("Channel 5", "UK | SPORTS")); XCTAssertTrue(s("NBA 01", ""))
        XCTAssertFalse(s("CNN", "US NEWS"))
    }

    func testLeagues() throws {
        let g = try XCTUnwrap(ESPN.games(fixture("soccer"), sport: .soccer))
        XCTAssertEqual(g[0].info.name, "Premier League"); XCTAssertEqual(g[0].info.path, "soccer/eng.1")
        XCTAssertEqual(LeagueRank.of(g[0]), 0)
        XCTAssertEqual(TableLeague.of(g[0])?.path, "soccer/eng.1")
        XCTAssertEqual(g[0].kind, .soccer)
        XCTAssertTrue(g[0].matches(["premier"]))
        XCTAssertEqual(League.starters([.soccer, .nba]).first?.tag, "EPL")
        XCTAssertEqual(TableLeague.more.count, 20)
    }

    func testSchedule() throws {
        let city = Team(id: "s:600~t:382", name: "Manchester City", short: "Man City")
        XCTAssertEqual(city.schedules.count, 2)
        let g = ESPN.schedule(try fixture("city"), of: city)
        XCTAssertEqual(g.count, 3)
        XCTAssertTrue(g.allSatisfy { $0.a?.id == city.id || $0.b?.id == city.id })
        XCTAssertEqual(g[0].info.tag, "EPL"); XCTAssertEqual(g[0].state, .before)
        XCTAssertEqual(Team(id: "s:40~l:46~t:4", name: "", short: "").path, "basketball/nba")
    }

    func testNetworks() {
        func f(_ n: String...) -> [String: [String]] { SportNetwork.find(n.map { Channel(id: $0, playlist: "p", name: $0, group: "") }) }
        let r = f("US| NFL NETWORK FHD", "US: NFL REDZONE", "CA| NBA TV CANADA", "US| NBA TV", "US| ESPN HD", "US| ESPN 2", "US| ESPN DEPORTES", "FR| BEIN SPORTS 1", "CNN")
        XCTAssertEqual(r, ["NFL Network": ["US| NFL NETWORK FHD"], "NFL RedZone": ["US: NFL REDZONE"], "NBA TV Canada": ["CA| NBA TV CANADA"], "NBA TV": ["US| NBA TV"],
                           "ESPN": ["US| ESPN HD"], "ESPN2": ["US| ESPN 2"], "beIN Sports": ["FR| BEIN SPORTS 1"]])
    }

    func testNetworkNames() {
        func f(_ n: String) -> [String] { SportNetwork.find([Channel(id: "x", playlist: "p", name: n, group: "")]).keys.sorted() }
        XCTAssertEqual(f("UK| TNT SPORTS 2 FHD"), ["TNT Sports 2"]); XCTAssertEqual(f("TNT SPORTS 4K"), ["TNT Sports 1"])
        XCTAssertEqual(f("CA: TSN 4"), ["TSN 4"]); XCTAssertEqual(f("CA| TSN5 HD"), ["TSN 5"]); XCTAssertEqual(f("CA| TSN"), ["TSN 1"])
        XCTAssertEqual(f("US| TNT HD"), ["TNT"]); XCTAssertEqual(f("RO| TNT"), []); XCTAssertEqual(f("USA NETWORK"), ["USA Network"])
        XCTAssertEqual(f("US| FOX 11 LOS ANGELES"), ["FOX"]); XCTAssertEqual(f("US| FOX NEWS"), []); XCTAssertEqual(f("US| CBS SPORTS NETWORK HD"), ["CBS Sports Network"])
        XCTAssertEqual(f("US| ESPN+ 12"), []); XCTAssertEqual(f("AU| ABC"), []); XCTAssertEqual(f("CA| SPORTSNET ONE"), ["Sportsnet One"])
        XCTAssertEqual(Set(SportNetwork.all.map(\.id)).count, SportNetwork.all.count)
        XCTAssertGreaterThan(SportNetwork.all.count, 60)
    }

    func testGuideByName() {
        let t = ESPN.utc(2026, 12, 29, 20, 0, 0)!
        func c(_ n: String, _ g: String = "") -> Channel { Channel(id: n, playlist: "p", name: n, group: "", guideID: g) }
        let list = [c("US| ESPN FHD"), c("UK| FOX", "fox.uk"), c("US| FOX", "wrong"), c("CA| TSN 1", "tsn1.ca")]
        let w = GuideParser.wanted(list) { _ in t.addingTimeInterval(86400) }
        func p(_ c: String, _ s: String) -> String { "<programme start=\"20261229200000 +0000\" stop=\"20261229210000 +0000\" channel=\"\(c)\"><title>\(s)</title></programme>" }
        let x = "<tv><channel id=\"ESPN.us\"><display-name>ESPN HD</display-name></channel><channel id=\"Fox.us\"><display-name>FOX</display-name></channel><channel id=\"tsn1.ca\"><display-name>TSN 1</display-name></channel>"
            + p("ESPN.us", "Lakers") + p("Fox.us", "NFL") + p("tsn1.ca", "Leafs") + p("other", "x") + "</tv>"
        let s = Schedule(GuideParser(channels: w.keep, names: w.names, from: t).parse(Data(x.utf8)))
        XCTAssertEqual(list.map { s.now($0, at: t)?.title }, ["Lakers", nil, "NFL", "Leafs"])
        XCTAssertNil(s.next(list[0], at: t))
    }

    func testImport() {
        let text = "My TV: http://a.tv:8080/get.php?username=joe&password=p%401&type=m3u_plus\r\nhttp://a.tv:8080/xmltv.php?username=joe&password=x\n# note\nhttps://b.tv/list.m3u8\nhttps://b.tv/list.m3u8"
        guard case .found(let t) = ImportFile.read(Data(text.utf8)) else { return XCTFail() }
        XCTAssertEqual(t.playlists.count, 2)
        XCTAssertEqual(t.playlists[0].name, "My TV"); XCTAssertEqual(t.playlists[0].server, "http://a.tv:8080")
        XCTAssertEqual(t.playlists[0].user, "joe"); XCTAssertEqual(t.playlists[0].password, "p@1")
        XCTAssertTrue(t.playlists[0].guide.contains("xmltv.php")); XCTAssertEqual(t.playlists[1].link, "https://b.tv/list.m3u8")
        guard case .found(let f) = ImportFile.read(Data("#EXTM3U\n#EXTINF:-1,ESPN\nhttp://x/1".utf8), name: "Home.m3u") else { return XCTFail() }
        XCTAssertEqual(f.playlists.first?.name, "Home"); XCTAssertNotNil(f.playlists.first?.file)
        XCTAssertEqual(ImportFile.read(Data(#"{"slate":1,"box":"x"}"#.utf8)), .locked)
        XCTAssertEqual(ImportFile.read(Data("hello".utf8)), .nothing)
        // A Word document.
        let word = Data(base64Encoded: "UEsDBBQAAAAAAO+gnV2DFtyMAQAAAAEAAAAFAAAAYS50eHR4UEsDBBQAAAAAAO+gnV2QdIg5egAAAHoAAAARAAAAd29yZC9kb2N1bWVudC54bWw8dzpwPjx3OnQ+VFY6IGh0dHA6Ly9hLnR2L2dldC5waHA/dXNlcm5hbWU9aiZhbXA7cGFzczwvdzp0Pjx3OnQ+d29yZD1rPC93OnQ+PC93OnA+PHc6cD48dzp0Pmh0dHBzOi8vYi50di94Lm0zdTwvdzp0PjwvdzpwPlBLAQIUAxQAAAAAAO+gnV2DFtyMAQAAAAEAAAAFAAAAAAAAAAAAAACAAQAAAABhLnR4dFBLAQIUAxQAAAAAAO+gnV2QdIg5egAAAHoAAAARAAAAAAAAAAAAAACAASQAAAB3b3JkL2RvY3VtZW50LnhtbFBLBQYAAAAAAgACAHIAAADNAAAAAAA=")!
        let part = ZipPart.find("word/document.xml", in: word)
        XCTAssertEqual(part?.deflated, false)
        let w = ImportFile.links(ImportFile.wordText(part?.data ?? Data())).playlists
        XCTAssertEqual(w.map(\.link), ["", "https://b.tv/x.m3u"]); XCTAssertEqual(w.first?.password, "k"); XCTAssertEqual(w.first?.name, "TV")
        XCTAssertNil(ZipPart.find("word/document.xml", in: Data("PK nothing at all in here, honest".utf8)))
        guard case .found = ImportFile.read("https://b.tv/x.m3u".data(using: .utf16)!) else { return XCTFail() }
    }

    func testImportLogins() {
        func f(_ s: String) -> [String] { ImportFile.links(s).playlists.map { "\($0.name)|\($0.server)|\($0.user)|\($0.password)|\($0.link)" } }
        XCTAssertEqual(f("One 4K\nServer: https://live.example.com\nUsername: joe.one\nPassword: p:1=x\n\nTwo TV\r\nServer: https://live.example.com\r\nUsername: joe.two\r\nPassword: p2\r\n"),
                       ["One 4K|https://live.example.com|joe.one|p:1=x|", "Two TV|https://live.example.com|joe.two|p2|"])
        XCTAssertEqual(f("Host = a.tv:80\n\nHome\nuser: a\npass: b\nWork\nuser: c\npass: d\nEPG: http://g.tv/x.xml"), ["Home|http://a.tv:80|a|b|", "Work|http://a.tv:80|c|d|"])
        XCTAssertEqual(f("**URL:** http://a.tv/get.php?username=u&password=v\nMine\nhttp://b.tv/l.m3u"), ["|http://a.tv|u|v|", "Mine||||http://b.tv/l.m3u"])
        XCTAssertEqual(f("Shopping\nmilk: 2\nPassword: x"), [])
    }
}
