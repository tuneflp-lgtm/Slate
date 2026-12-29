import Foundation

public enum M3U {
    public struct Result: Sendable {
        public var channels: [Channel] = []
        /// Address of the TV guide named in the file, if any.
        public var guideURL = ""
    }

    public static func parse(_ data: Data, playlist: String) -> Result {
        var out = Result()
        var info: Substring?
        var group = ""
        var seen: [String: Int] = [:]
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            var i = 0
            let n = bytes.count
            while i < n {
                var j = i
                while j < n && bytes[j] != 10 && bytes[j] != 13 { j += 1 }
                defer { i = j + 1 }
                if j == i { continue }
                let line = Substring(String(decoding: UnsafeBufferPointer(rebasing: bytes[i..<j]), as: UTF8.self))
                    .drop { $0 == " " || $0 == "\u{feff}" }
                if line.isEmpty { continue }
                if line.hasPrefix("#EXTINF") { info = line; group = ""; continue }
                if line.hasPrefix("#EXTGRP:") { group = String(line.dropFirst(8)); continue }
                if line.hasPrefix("#EXTM3U") {
                    out.guideURL = attribute("url-tvg", line) ?? attribute("x-tvg-url", line) ?? ""
                    if let c = out.guideURL.firstIndex(of: ",") { out.guideURL = String(out.guideURL[..<c]) }
                    continue
                }
                if line.hasPrefix("#") { continue }
                guard let inf = info else { continue }
                info = nil
                let url = line.trimmingCharacters(in: .whitespaces)
                // Films and series are not live channels.
                if url.contains("/movie/") || url.contains("/series/") { continue }
                let lower = url.lowercased()
                if lower.hasSuffix(".mp4") || lower.hasSuffix(".mkv") || lower.hasSuffix(".avi") { continue }
                let name = title(inf)
                if name.isEmpty { continue }
                // The address changes when a login changes, so the id uses the guide id and name instead.
                let guide = attribute("tvg-id", inf) ?? ""
                let base = playlist + ":" + guide + ":" + name
                let copy = seen[base, default: 0]
                seen[base] = copy + 1
                out.channels.append(Channel(id: copy == 0 ? base : base + "#\(copy)", playlist: playlist, name: name,
                                            group: attribute("group-title", inf) ?? group,
                                            logo: attribute("tvg-logo", inf) ?? "", guideID: guide, url: url))
            }
        }
        return out
    }

    /// The text after the first comma that is not inside quotes.
    static func title(_ line: Substring) -> String {
        var quoted = false
        for i in line.indices {
            let c = line[i]
            if c == "\"" { quoted.toggle() } else if c == ",", !quoted {
                return line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        // An unbalanced quote: use the last comma.
        guard let c = line.lastIndex(of: ",") else { return "" }
        return line[line.index(after: c)...].trimmingCharacters(in: .whitespaces)
    }

    static func attribute(_ key: String, _ line: Substring) -> String? {
        guard let r = line.range(of: key + "=\"") else { return nil }
        guard let e = line[r.upperBound...].firstIndex(of: "\"") else { return nil }
        let v = line[r.upperBound..<e]
        return v.isEmpty ? nil : String(v)
    }
}
