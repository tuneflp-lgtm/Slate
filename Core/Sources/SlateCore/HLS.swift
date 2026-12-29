import Foundation

/// Rewrites an HLS playlist so every address in it goes through another one. Used to pass a stream on to a TV.
public enum HLS {
    public static func rewrite(_ text: String, base: URL, wrap: (URL) -> String) -> String {
        func through(_ s: String) -> String { URL(string: s, relativeTo: base).map { wrap($0.absoluteURL) } ?? s }
        return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { raw -> String in
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { return "" }
            if !line.hasPrefix("#") { return through(line) }
            // Keys, maps and extra tracks carry their address in URI="..".
            guard let a = line.range(of: "URI=\""), let b = line[a.upperBound...].firstIndex(of: "\"") else { return line }
            return line[..<a.upperBound] + through(String(line[a.upperBound..<b])) + line[b...]
        }.joined(separator: "\n")
    }
}
