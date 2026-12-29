import Foundation

/// Tolerant JSON reading. IPTV servers and score feeds mix numbers and text freely.
struct J {
    let v: Any?
    init(_ v: Any?) { self.v = v }
    init?(data: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        v = o
    }
    subscript(k: String) -> J { J((v as? [String: Any])?[k]) }
    subscript(i: Int) -> J { let a = v as? [Any]; return J(a.flatMap { i < $0.count ? $0[i] : nil }) }
    var array: [J] { (v as? [Any])?.map(J.init) ?? [] }
    var isObject: Bool { v is [String: Any] }
    var string: String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }
    var int: Int {
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s) ?? 0 }
        return 0
    }
    var bool: Bool { (v as? Bool) ?? (int == 1) }
}
