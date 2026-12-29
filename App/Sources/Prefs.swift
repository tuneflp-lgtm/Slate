import Foundation
import Security
import SlateCore

struct Prefs: Codable, Equatable {
    var sports: [Sport] = [.soccer, .nba, .wnba, .nwsl, .nhl, .nfl, .mlb]
    var filter = ChannelFilter()
    /// Teams, leagues and names, in the order the user wants.
    var following: [Follow] = []
    var seeded = false
    /// WNBA and NWSL were added in 0.3.
    var women = false
    var excludes: [String] = []
    var hiddenLeagues: Set<String> = []
    var otherLeagues = false
    var networks: [String: String] = [:]
    /// Networks the user unticked.
    var networksOff: Set<String> = []
    var reminders: Set<String> = []
    var muted: Set<String> = []

    var hideScores = false
    var delay = 0
    var refreshOnOpen = true
    var everyHours = 12
    var wifiOnly = true
    var fastest = true
    var warm = false
    var guideDays = 3
    var wifiQuality = Cap.best
    var cellQuality = Cap.hd
    var buffer = Buffer.normal
    var swap = true
    var pip = true
    var commentary = "English"
    var autoLink = true
    var useGuide = true
    var remindMine = true
    var remindBefore = 15
    var firstTab = Tab.games
    var teamColors = true
    var faceID = false

    enum Cap: String, Codable, CaseIterable { case best = "Best", fhd = "1080p", hd = "720p"
        var quality: Quality { self == .best ? .uhd : self == .fhd ? .fhd : .hd }
    }
    enum Buffer: String, Codable, CaseIterable { case short = "Short", normal = "Normal", long = "Long"
        /// Seconds of video held before playing.
        var seconds: Double { self == .short ? 1.5 : self == .normal ? 4 : 12 }
    }
    enum Tab: String, Codable, CaseIterable {
        case games = "Games", tables = "Tables", channels = "Channels", teams = "Teams"
        /// Teams moved into the sports screen. The case stays so older settings still load.
        static let shown: [Tab] = [.games, .tables, .channels]
        var title: String { self == .channels ? "Live TV" : self == .tables ? "Tables" : "Sports" }
        var icon: String { self == .channels ? "tv.fill" : self == .tables ? "list.number" : "sportscourt.fill" }
    }

    /// What the user follows, by sport. The sport of the first entry comes first.
    var sections: [(title: String, items: [Follow])] {
        var out: [(title: String, items: [Follow])] = []
        for f in following {
            if let i = out.firstIndex(where: { $0.title == f.section }) { out[i].items.append(f) } else { out.append((f.section, [f])) }
        }
        return out
    }
    var follows: [Team] { following.compactMap(\.team) }
    var leagues: [League] { following.compactMap(\.league) }
    var names: [String] { following.filter { $0.kind == .name }.map(\.id) }

    /// Reads saved settings. Options that an older version did not know keep their default.
    static func read(_ data: Data) -> Prefs? {
        guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let base = try? JSONEncoder().encode(Prefs()), var all = try? JSONSerialization.jsonObject(with: base) as? [String: Any] else { return nil }
        for (k, v) in saved { all[k] = v }
        // The first version only knew teams.
        if saved["following"] == nil, let old = saved["follows"] as? [[String: Any]] {
            all["following"] = old.map { ["kind": "team", "id": $0["id"] ?? "", "team": $0] as [String: Any] }
        }
        guard let d = try? JSONSerialization.data(withJSONObject: all) else { return nil }
        return try? JSONDecoder().decode(Prefs.self, from: d)
    }
}

struct Follow: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case team, league, name }
    var kind: Kind
    var id: String
    var team: Team?
    var league: League?
    init(_ t: Team) { kind = .team; id = t.id; team = t }
    init(_ l: League) { kind = .league; id = "league-" + l.id; league = l }
    init(name: String) { kind = .name; id = name }
    var title: String { team?.short ?? league?.name ?? id }
    /// The heading it goes under.
    var section: String { (team?.kind ?? league?.kind)?.rawValue ?? "Names" }
}

struct Playlist: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case xtream, m3u }
    var id = UUID().uuidString
    var name = ""
    var kind = Kind.xtream
    var server = ""
    var user = ""
    var on = true
    var count = 0
    var synced: Date?
    var maxConnections = 1
    var expires: Date?
    var error = ""

    /// The password, or the whole link for an M3U playlist. Never part of a backup.
    var secret: String {
        get { Secrets.get(id) }
        nonmutating set { Secrets.set(id, newValue) }
    }
    /// The user's own TV guide link.
    var guide: String {
        get { Secrets.get(id + ".myguide") }
        nonmutating set { Secrets.set(id + ".myguide", newValue) }
    }
    /// A playlist that was read from a file keeps a copy of it on the phone.
    static let fileMark = "slate-file://"
    var isFile: Bool { kind == .m3u && secret.hasPrefix(Self.fileMark) }
    var fileName: String { "playlist-\(id).m3u" }
    var login: Xtream? {
        kind == .xtream ? Xtream(server: server, user: user, password: secret) : Xtream(m3uLink: secret)
    }
}

/// Passwords and links go in the Keychain. Some ways of sideloading leave an app without Keychain access,
/// so there is a fallback: a file that iOS encrypts while the phone is locked.
enum Secrets {
    private static func query(_ id: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "slate.playlist", kSecAttrAccount: id]
    }
    private static func file(_ id: String) -> URL { Disk.folder.appendingPathComponent("secret-\(id)") }
    private static let lock = NSLock()
    private static var cache: [String: String] = [:]

    static func get(_ id: String) -> String {
        lock.lock(); defer { lock.unlock() }
        if let c = cache[id] { return c }
        var q = query(id)
        q[kSecReturnData] = true
        var out: CFTypeRef?
        var value = ""
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data { value = String(decoding: d, as: UTF8.self) }
        else if let d = try? Data(contentsOf: file(id)) { value = String(decoding: d, as: UTF8.self) }
        if !value.isEmpty { cache[id] = value }
        return value
    }

    static func set(_ id: String, _ value: String) {
        lock.lock(); defer { lock.unlock() }
        cache[id] = value.isEmpty ? nil : value
        SecItemDelete(query(id) as CFDictionary)
        try? FileManager.default.removeItem(at: file(id))
        guard !value.isEmpty else { return }
        var q = query(id)
        q[kSecValueData] = Data(value.utf8)
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(q as CFDictionary, nil) != errSecSuccess {
            try? Data(value.utf8).write(to: file(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}

enum Disk {
    static let folder: URL = {
        var u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Slate")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return u
    }()
    static func read(_ name: String) -> Data? { try? Data(contentsOf: folder.appendingPathComponent(name)) }
    static func write(_ name: String, _ data: Data?) {
        guard let data else { return }
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }
    static func delete(_ name: String) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
    static func json<T: Decodable>(_ name: String, _ type: T.Type) -> T? { read(name).flatMap { try? JSONDecoder().decode(type, from: $0) } }
    static func save<T: Encodable>(_ name: String, _ value: T) { write(name, try? JSONEncoder().encode(value)) }

    static func size(_ url: URL, prefix: String = "") -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.filter { prefix.isEmpty || $0.lastPathComponent.hasPrefix(prefix) }
            .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}
