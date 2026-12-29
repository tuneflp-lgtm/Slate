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
    private var also: [String] = []
    private var inTitle = false
    private var inSub = false
    private var text = ""
    private var sub = ""

    // Matching by name, for channels whose guide id is missing or not in this guide.
    private let names: [String: [(key: String, country: String)]]
    private var present = Set<String>()
    private var candidates: [(id: String, name: String)] = []
    private var alias: [String: [String]] = [:]
    private var named = false
    private var channelID = ""
    private var inName = false

    /// - Parameters:
    ///   - channels: guide keys to keep, each with the latest start that is still wanted
    ///   - names: the channels' names without tags, each with the guide keys that go by it
    ///   - from: programmes that ended before this are dropped
    public init(channels: [String: Date], names: [String: [(key: String, country: String)]] = [:], from: Date) {
        keep = channels; self.names = names; self.from = from
    }

    /// The keys and names of a list of channels.
    public static func wanted(_ channels: [Channel], until: (Channel) -> Date) -> (keep: [String: Date], names: [String: [(key: String, country: String)]]) {
        var keep: [String: Date] = [:]
        var names: [String: [(key: String, country: String)]] = [:]
        for c in channels {
            let k = c.guideKey, u = until(c)
            if let old = keep[k] { if u > old { keep[k] = u } } else { keep[k] = u }
            let n = Matcher.core(Words.words(c.name))
            if n.count > 1, !(names[n] ?? []).contains(where: { $0.key == k }) { names[n, default: []].append((k, c.country)) }
        }
        return (keep, names)
    }

    /// Channels come before programmes in a guide, so by the first programme it is known which ids fit.
    private func pair() {
        named = true
        var taken = present
        for c in candidates {
            let tail = c.id.split(separator: ".").last.map(String.init) ?? ""
            var country = ChannelLabel.detect(name: c.name, group: "").country
            if country.isEmpty && c.id.contains(".") { country = ChannelLabel.codes[tail]?.country ?? "" }
            for t in names[Matcher.core(Words.words(c.name))] ?? [] where keep[t.key] != nil && !taken.contains(t.key) && (country.isEmpty || t.country.isEmpty || country == t.country) {
                taken.insert(t.key); alias[c.id, default: []].append(t.key)
            }
        }
        candidates = []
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
            if !named { pair() }
            let ch = Words.fold(a["channel"] ?? "")
            also = alias[ch] ?? []
            guard let to = ([keep[ch]] + also.map { keep[$0] }).compactMap({ $0 }).max(), let s = Self.date(a["start"] ?? ""), let e = Self.date(a["stop"] ?? ""),
                  e > from, s < to else { return }
            cur = Programme(channel: ch, start: s, end: e, title: "")
            text = ""; sub = ""
        case "channel":
            channelID = Words.fold(a["id"] ?? ""); text = ""
            if keep[channelID] != nil { present.insert(channelID) }
        case "display-name": inName = !channelID.isEmpty && !names.isEmpty; if inName { text = "" }
        case "title": inTitle = cur != nil && text.isEmpty
        case "sub-title": inSub = cur != nil && sub.isEmpty
        default: break
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters s: String) {
        if inTitle || inName { text += s } else if inSub { sub += s }
    }

    public func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "display-name":
            if inName { candidates.append((channelID, text)) }
            inName = false; text = ""
        case "channel": channelID = ""
        case "title": inTitle = false
        case "sub-title": inSub = false
        case "programme":
            if var c = cur {
                c.title = sub.isEmpty ? text : text + ": " + sub
                if !c.title.isEmpty {
                    if keep[c.channel] != nil { out.append(c) }
                    for k in also { c.channel = k; out.append(c) }
                }
            }
            cur = nil
        default: break
        }
    }
}

/// Programmes by channel, in order of time.
public struct Schedule: Sendable {
    private var list: [String: [Programme]] = [:]
    public init(_ all: [Programme] = []) {
        list = Dictionary(grouping: all, by: \.channel).mapValues { l in
            var end = Date.distantPast
            // Two guides, or one guide twice, can fill the same hour.
            return l.sorted { $0.start < $1.start }.filter { p in
                guard p.start >= end, p.end > p.start else { return false }
                end = p.end
                return true
            }
        }
    }
    public var isEmpty: Bool { list.isEmpty }
    public func has(_ c: Channel) -> Bool { list[c.guideKey] != nil }
    public func of(_ c: Channel, from: Date, to: Date) -> [Programme] { (list[c.guideKey] ?? []).filter { $0.end > from && $0.start < to } }
    public func now(_ c: Channel, at t: Date) -> Programme? { list[c.guideKey]?.first { $0.start <= t && $0.end > t } }
    public func next(_ c: Channel, at t: Date) -> Programme? { list[c.guideKey]?.first { $0.start > t } }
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
