import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct Programme: Codable, Hashable, Sendable {
    /// The channel's guide id, folded.
    public var channel: String
    public var start: Date
    public var end: Date
    public var title: String
    public init(channel: String, start: Date, end: Date, title: String) {
        self.channel = channel; self.start = start; self.end = end; self.title = title
    }
}

/// Reads an XMLTV guide as a stream, so a guide of hundreds of megabytes never sits in memory.
public final class GuideParser: NSObject, XMLParserDelegate {
    private let keep: [String: Date]
    private let from: Date
    private var out: [Programme] = []
    private var cur: Programme?
    private var inTitle = false
    private var inSub = false
    private var text = ""
    private var sub = ""

    /// - Parameters:
    ///   - channels: guide ids (folded) to keep, each with the latest start that is still wanted
    ///   - from: programmes that ended before this are dropped
    public init(channels: [String: Date], from: Date) {
        keep = channels; self.from = from
    }

    public func parse(_ stream: InputStream) -> [Programme] {
        let p = XMLParser(stream: stream)
        p.delegate = self
        p.parse()
        return out
    }

    public func parse(_ data: Data) -> [Programme] {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
        return out
    }

    /// "20261229193000 +0100"
    static func date(_ s: String) -> Date? {
        let u = Array(s.utf8)
        guard u.count >= 12 else { return nil }
        func num(_ i: Int, _ c: Int) -> Int? {
            guard i + c <= u.count else { return nil }
            var v = 0
            for b in u[i..<(i + c)] { guard b >= 48 && b <= 57 else { return nil }; v = v * 10 + Int(b) - 48 }
            return v
        }
        guard let y = num(0, 4), let mo = num(4, 2), let d = num(6, 2), let h = num(8, 2), let mi = num(10, 2),
              let t = ESPN.utc(y, mo, d, h, mi, num(12, 2) ?? 0) else { return nil }
        if let z = u.lastIndex(where: { $0 == 43 || $0 == 45 }), z >= 12, let zh = num(z + 1, 2), let zm = num(z + 3, 2) {
            let off = TimeInterval((zh * 60 + zm) * 60)
            return t.addingTimeInterval(u[z] == 43 ? -off : off)
        }
        return t
    }

    public func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                       attributes a: [String: String] = [:]) {
        switch name {
        case "programme":
            cur = nil
            let ch = Words.fold(a["channel"] ?? "")
            guard let to = keep[ch], let s = Self.date(a["start"] ?? ""), let e = Self.date(a["stop"] ?? ""),
                  e > from, s < to else { return }
            cur = Programme(channel: ch, start: s, end: e, title: "")
            text = ""; sub = ""
        case "title": inTitle = cur != nil && text.isEmpty
        case "sub-title": inSub = cur != nil && sub.isEmpty
        default: break
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters s: String) {
        if inTitle { text += s } else if inSub { sub += s }
    }

    public func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "title": inTitle = false
        case "sub-title": inSub = false
        case "programme":
            if var c = cur {
                c.title = sub.isEmpty ? text : text + ": " + sub
                if !c.title.isEmpty { out.append(c) }
            }
            cur = nil
        default: break
        }
    }
}

/// The saved guide, one programme a line.
public enum GuideFile {
    public static func encode(_ list: [Programme]) -> Data {
        var out = Data()
        out.reserveCapacity(list.count * 70)
        for p in list {
            out.append(contentsOf: "\(Int(p.start.timeIntervalSince1970))\t\(Int(p.end.timeIntervalSince1970))\t\(p.channel)\t".utf8)
            for b in p.title.utf8 { out.append(b == 9 || b == 10 || b == 13 ? 32 : b) }
            out.append(10)
        }
        return out
    }

    public static func decode(_ data: Data) -> [Programme] {
        data.split(separator: 10).compactMap { line in
            let f = line.split(separator: 9, maxSplits: 3, omittingEmptySubsequences: false)
            guard f.count == 4, let s = Int(String(decoding: f[0], as: UTF8.self)), let e = Int(String(decoding: f[1], as: UTF8.self)) else { return nil }
            return Programme(channel: String(decoding: f[2], as: UTF8.self), start: Date(timeIntervalSince1970: TimeInterval(s)),
                             end: Date(timeIntervalSince1970: TimeInterval(e)), title: String(decoding: f[3], as: UTF8.self))
        }
    }
}
