import Foundation
import Compression
import Network
import SlateCore

struct Trouble: LocalizedError {
    let text: String
    init(_ t: String) { text = t }
    var errorDescription: String? { text }
}

/// Knows whether the phone is on Wi-Fi.
final class Path: @unchecked Sendable {
    static let shared = Path()
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var cell = false
    init() {
        monitor.pathUpdateHandler = { [weak self] p in
            guard let self else { return }
            self.lock.lock(); self.cell = p.isExpensive || p.usesInterfaceType(.cellular); self.lock.unlock()
        }
        monitor.start(queue: .global(qos: .utility))
    }
    var onCellular: Bool { lock.lock(); defer { lock.unlock() }; return cell }
}

enum Net {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 600
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    static func plain(_ e: Error) -> String {
        if let t = e as? Trouble { return t.text }
        switch (e as? URLError)?.code {
        case .notConnectedToInternet: return "Your phone is offline."
        case .timedOut: return "The server took too long to answer."
        case .cannotFindHost, .dnsLookupFailed, .badURL, .unsupportedURL: return "That address was not found. Check the server or link."
        case .cannotConnectToHost, .networkConnectionLost: return "The server refused the connection."
        default: return "The playlist could not be loaded."
        }
    }

    static func get(_ url: URL?) async throws -> Data {
        guard let url else { throw Trouble("That address does not look right.") }
        let (d, r) = try await session.data(from: url)
        try check(r)
        return d
    }

    private static func check(_ r: URLResponse) throws {
        guard let code = (r as? HTTPURLResponse)?.statusCode, code >= 400 else { return }
        throw Trouble(code == 401 || code == 403 ? "The server refused this login (\(code))." : "The server answered with an error (\(code)).")
    }

    /// Downloads to a file, so a big playlist or guide never sits in memory twice.
    static func file(_ url: URL?) async throws -> URL {
        guard let url else { throw Trouble("That address does not look right.") }
        let (tmp, r) = try await session.download(from: url)
        try check(r)
        let keep = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.moveItem(at: tmp, to: keep)
        return try unzip(keep)
    }

    /// Guides often come as ".xml.gz".
    private static func unzip(_ file: URL) throws -> URL {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        let head = [UInt8](try input.read(upToCount: 4096) ?? Data())
        guard head.count > 18, head[0] == 0x1F, head[1] == 0x8B else { return file }
        var i = 10
        let flags = head[3]
        if flags & 4 != 0 { i += 2 + Int(head[10]) + Int(head[11]) << 8 }
        if flags & 8 != 0 { while i < head.count, head[i] != 0 { i += 1 }; i += 1 }
        if flags & 16 != 0 { while i < head.count, head[i] != 0 { i += 1 }; i += 1 }
        if flags & 2 != 0 { i += 2 }
        try input.seek(toOffset: UInt64(i))
        let out = file.appendingPathExtension("x")
        FileManager.default.createFile(atPath: out.path, contents: nil)
        let output = try FileHandle(forWritingTo: out)
        defer { try? output.close(); try? FileManager.default.removeItem(at: file) }
        let filter = try InputFilter(.decompress, using: .zlib) { n in try input.read(upToCount: n) }
        while let d = try filter.readData(ofLength: 1 << 18), !d.isEmpty { try output.write(contentsOf: d) }
        return out
    }

    struct Loaded {
        var channels: [Channel] = []
        var guide = ""
        var connections = 1
        var expires: Date?
    }

    static func load(_ p: Playlist) async throws -> Loaded {
        if p.isFile {
            guard let d = Disk.read(p.fileName) else { throw Trouble("The saved playlist file is gone. Import it again.") }
            let r = M3U.parse(d, playlist: p.id)
            if r.channels.isEmpty { throw Trouble("No live channels were found in that file.") }
            return Loaded(channels: r.channels, guide: r.guideURL)
        }
        if let x = p.login {
            do { return try await xtream(x, p) } catch {
                // Some servers only offer the M3U file.
                guard p.kind == .m3u else { throw error }
            }
        }
        let file = try await file(URL(string: p.secret.trimmingCharacters(in: .whitespacesAndNewlines)))
        defer { try? FileManager.default.removeItem(at: file) }
        let r = M3U.parse(try Data(contentsOf: file, options: .mappedIfSafe), playlist: p.id)
        if r.channels.isEmpty { throw Trouble("The link opened, but no live channels were found in it.") }
        return Loaded(channels: r.channels, guide: r.guideURL)
    }

    private static func xtream(_ x: Xtream, _ p: Playlist) async throws -> Loaded {
        guard let a = Xtream.account(try await get(x.api())) else { throw Trouble("That server did not answer like an Xtream server. Check the address.") }
        guard a.ok else { throw Trouble("The username or password was not accepted.") }
        if !a.status.isEmpty && !["active", "trial"].contains(a.status.lowercased()) { throw Trouble("The server says this account is \(a.status.lowercased()).") }
        async let cats = get(x.api("get_live_categories"))
        async let list = get(x.api("get_live_streams"))
        let names = Xtream.categories((try? await cats) ?? Data())
        let ch = Xtream.channels(try await list, categories: names, playlist: p.id)
        if ch.isEmpty { throw Trouble("The login works, but the server listed no live channels.") }
        return Loaded(channels: ch, guide: x.guideURL?.absoluteString ?? "", connections: a.maxConnections, expires: a.expires)
    }

    static func guide(_ link: String, keep: [String: Date], names: [String: [(key: String, country: String)]], from: Date) async throws -> [Programme] {
        let f = try await file(URL(string: link))
        defer { try? FileManager.default.removeItem(at: f) }
        guard let s = InputStream(url: f) else { return [] }
        return GuideParser(channels: keep, names: names, from: from).parse(s)
    }
}
