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

/// One file out of a zip archive, which is what a Word document is.
public struct ZipPart {
    public let data: Data
    public let deflated: Bool

    public static func find(_ name: String, in zip: Data) -> ZipPart? {
        let b = [UInt8](zip), want = Array(name.utf8)
        guard b.count > 22, b[0] == 0x50, b[1] == 0x4B else { return nil }
        func n(_ i: Int, _ c: Int) -> Int { i + c <= b.count ? (0..<c).reduce(0) { $0 | Int(b[i + $1]) << (8 * $1) } : 0 }
        // The list of files at the end has the sizes. The headers in front often do not.
        guard let end = (max(0, b.count - 65557)...(b.count - 22)).last(where: { n($0, 4) == 0x0605_4B50 }) else { return nil }
        var i = n(end + 16, 4)
        for _ in 0..<n(end + 10, 2) {
            guard n(i, 4) == 0x0201_4B50 else { return nil }
            let len = n(i + 28, 2)
            if i + 46 + len <= b.count, Array(b[(i + 46)..<(i + 46 + len)]) == want {
                let at = n(i + 42, 4), from = at + 30 + n(at + 26, 2) + n(at + 28, 2), size = n(i + 20, 4)
                guard from + size <= b.count else { return nil }
                return ZipPart(data: Data(b[from..<(from + size)]), deflated: n(i + 10, 2) == 8)
            }
            i += 46 + len + n(i + 30, 2) + n(i + 32, 2)
        }
        return nil
    }
}

public enum ImportFile {
    /// Paragraphs become lines, and the rest of the tags go.
    public static func wordText(_ xml: Data) -> String {
        var s = String(decoding: xml, as: UTF8.self)
        s = s.replacingOccurrences(of: #"</w:p>|<w:br[^>]*>"#, with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"<w:instrText.*?</w:instrText>|<[^>]+>"#, with: "", options: .regularExpression)
        for (a, b) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")] { s = s.replacingOccurrences(of: a, with: b) }
        return s
    }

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
        // Some Windows editors save text as UTF-16.
        let wide = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        let t = links(wide ? String(data: data, encoding: .utf16) ?? "" : String(decoding: data, as: UTF8.self))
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
