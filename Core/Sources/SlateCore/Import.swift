import Foundation

/// Everything that goes into an export: playlists with their logins, and the settings.
public struct Transfer: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var id = ""
        public var name = ""
        public var server = ""
        public var user = ""
        public var password = ""
        /// The M3U link. Empty for a login.
        public var link = ""
        /// The user's own guide link.
        public var guide = ""
        /// The playlist itself, when it came from a file.
        public var file: Data?
        public var on = true
        public init() {}
        public var isLogin: Bool { !server.isEmpty }
        /// Two items with the same source are the same playlist.
        public func same(_ o: Item) -> Bool {
            if isLogin || o.isLogin { return server.lowercased() == o.server.lowercased() && user == o.user }
            return file == nil && o.file == nil ? link == o.link : id == o.id && !id.isEmpty
        }
    }
    public var playlists: [Item] = []
    /// The settings, as the app saves them.
    public var settings: Data?
    public init() {}
}

public enum ImportFile {
    public enum Kind: Equatable, Sendable {
        /// Made by Slate, and locked with a passcode.
        case locked
        case settings
        case found(Transfer)
        case nothing
    }

    public static func read(_ data: Data, name: String = "") -> Kind {
        if let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return o["slate"] != nil && o["box"] != nil ? .locked : o["sports"] != nil && o["filter"] != nil ? .settings : .nothing
        }
        if data.range(of: Data("#EXTINF".utf8)) != nil {
            var i = Transfer.Item()
            i.name = (name as NSString).deletingPathExtension
            i.file = data
            var t = Transfer()
            t.playlists = [i]
            return .found(t)
        }
        guard data.count < 1_000_000 else { return .nothing }
        let t = links(String(decoding: data, as: UTF8.self))
        return t.playlists.isEmpty ? .nothing : .found(t)
    }

    /// One link a line. Text before a link names the playlist. A TV guide link belongs to the playlist above it.
    public static func links(_ text: String) -> Transfer {
        var out = Transfer()
        for raw in text.split(whereSeparator: \.isNewline) {
            guard let at = raw.range(of: #"https?://\S+"#, options: [.regularExpression, .caseInsensitive]) else { continue }
            let link = raw[at].trimmingCharacters(in: CharacterSet(charactersIn: "\"'<>,;"))
            let title = raw[..<at.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'<>,;:|=-\u{feff}"))
            let path = URLComponents(string: link)?.path.lowercased() ?? ""
            if path.hasSuffix("xmltv.php") || path.hasSuffix(".xml") || path.hasSuffix(".xml.gz") {
                if !out.playlists.isEmpty { out.playlists[out.playlists.count - 1].guide = link }
                continue
            }
            var i = Transfer.Item()
            i.name = title
            if let x = Xtream(m3uLink: link) { i.server = x.server; i.user = x.user; i.password = x.password } else { i.link = link }
            if !out.playlists.contains(where: { $0.same(i) }) { out.playlists.append(i) }
        }
        return out
    }
}
