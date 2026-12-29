import Foundation

public struct Xtream: Sendable, Equatable {
    public var server: String
    public var user: String
    public var password: String

    public init(server: String, user: String, password: String) {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.isEmpty && !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "http://" + s }
        // People often paste a whole address, such as ".../get.php?username=..".
        if var c = URLComponents(string: s) {
            c.query = nil; c.fragment = nil
            if c.path.hasSuffix(".php") { c.path = (c.path as NSString).deletingLastPathComponent }
            s = c.string ?? s
        }
        while s.hasSuffix("/") { s.removeLast() }
        self.server = s
        self.user = user.trimmingCharacters(in: .whitespacesAndNewlines)
        self.password = password.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Reads a login out of an M3U link of the usual "get.php?username=..&password=.." form.
    public init?(m3uLink: String) {
        guard let c = URLComponents(string: m3uLink.trimmingCharacters(in: .whitespacesAndNewlines)), c.path.hasSuffix("get.php"),
              let u = c.queryItems?.first(where: { $0.name == "username" })?.value,
              let p = c.queryItems?.first(where: { $0.name == "password" })?.value, !u.isEmpty, !p.isEmpty else { return nil }
        self.init(server: m3uLink, user: u, password: p)
    }

    public func api(_ action: String? = nil) -> URL? {
        var c = URLComponents(string: server + "/player_api.php")
        c?.queryItems = [.init(name: "username", value: user), .init(name: "password", value: password)]
            + (action.map { [.init(name: "action", value: $0)] } ?? [])
        fixPlus(&c)
        return c?.url
    }

    public var guideURL: URL? {
        var c = URLComponents(string: server + "/xmltv.php")
        c?.queryItems = [.init(name: "username", value: user), .init(name: "password", value: password)]
        fixPlus(&c)
        return c?.url
    }

    private func fixPlus(_ c: inout URLComponents?) {
        let q = c?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        c?.percentEncodedQuery = q
    }

    public enum Format: String, Sendable { case hls = "m3u8", ts }

    public func stream(_ id: Int, _ format: Format) -> URL? {
        let ok = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard let u = user.addingPercentEncoding(withAllowedCharacters: ok),
              let p = password.addingPercentEncoding(withAllowedCharacters: ok) else { return nil }
        return URL(string: "\(server)/live/\(u)/\(p)/\(id).\(format.rawValue)")
    }

    public struct Account: Sendable, Equatable {
        public var ok: Bool
        public var status: String
        public var maxConnections: Int
        public var expires: Date?
    }

    public static func account(_ data: Data) -> Account? {
        guard let j = J(data: data), j["user_info"].isObject else { return nil }
        let u = j["user_info"]
        let exp = u["exp_date"].int
        return Account(ok: u["auth"].int == 1, status: u["status"].string,
                       maxConnections: max(1, u["max_connections"].int),
                       expires: exp > 0 ? Date(timeIntervalSince1970: TimeInterval(exp)) : nil)
    }

    public static func categories(_ data: Data) -> [String: String] {
        var d: [String: String] = [:]
        for c in J(data: data)?.array ?? [] { d[c["category_id"].string] = c["category_name"].string }
        return d
    }

    public static func channels(_ data: Data, categories: [String: String], playlist: String) -> [Channel] {
        (J(data: data)?.array ?? []).compactMap { s in
            let id = s["stream_id"].int
            let name = s["name"].string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard id > 0, !name.isEmpty else { return nil }
            return Channel(id: "\(playlist):\(id)", playlist: playlist, name: name,
                           group: categories[s["category_id"].string] ?? "", logo: s["stream_icon"].string,
                           guideID: s["epg_channel_id"].string, streamID: id)
        }
    }
}
