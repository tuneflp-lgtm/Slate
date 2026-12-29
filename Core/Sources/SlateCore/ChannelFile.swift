import Foundation

/// A small text format for the saved channel list. It loads several times faster than JSON,
/// which matters because it is read every time the app opens.
public enum ChannelFile {
    private static let head = "slate-channels-1"

    public static func encode(_ list: [Channel]) -> Data {
        var out = Data()
        out.reserveCapacity(list.count * 160)
        out.append(contentsOf: head.utf8); out.append(10)
        func put(_ s: String) {
            for b in s.utf8 { out.append(b == 9 || b == 10 || b == 13 ? 32 : b) }
            out.append(9)
        }
        for c in list {
            put(c.id); put(c.playlist); put(c.name); put(c.group); put(c.logo); put(c.guideID); put(c.url)
            put(String(c.streamID)); put(c.language); put(c.country)
            out.append(contentsOf: String(c.quality.rawValue).utf8); out.append(10)
        }
        return out
    }

    public static func decode(_ data: Data) -> [Channel]? {
        var list: [Channel] = []
        var good = true
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            let n = b.count
            var i = 0
            var first = true
            var f: [String] = []
            f.reserveCapacity(11)
            list.reserveCapacity(n / 150)
            // Repeated values share one string.
            var pool: [String: String] = [:]
            func share(_ s: String) -> String {
                if let p = pool[s] { return p }
                pool[s] = s
                return s
            }
            while i < n {
                f.removeAll(keepingCapacity: true)
                var start = i
                while i < n && b[i] != 10 {
                    if b[i] == 9 {
                        f.append(String(decoding: UnsafeBufferPointer(rebasing: b[start..<i]), as: UTF8.self)); start = i + 1
                    }
                    i += 1
                }
                f.append(String(decoding: UnsafeBufferPointer(rebasing: b[start..<i]), as: UTF8.self))
                i += 1
                if first {
                    first = false
                    if f != [head] { good = false; return }
                    continue
                }
                guard f.count == 11 else { continue }
                list.append(Channel(id: f[0], playlist: share(f[1]), name: f[2], group: share(f[3]), logo: f[4], guideID: f[5],
                                    url: f[6], streamID: Int(f[7]) ?? 0, language: share(f[8]), country: share(f[9]),
                                    quality: Quality(rawValue: Int(f[10]) ?? 0) ?? .unknown))
            }
            if first { good = false }
        }
        return good ? list : nil
    }
}
