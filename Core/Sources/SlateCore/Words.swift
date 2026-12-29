import Foundation

public enum Words {
    @inline(__always) static func isLetter(_ u: Unicode.Scalar) -> Bool {
        (u.value >= 65 && u.value <= 90) || (u.value >= 97 && u.value <= 122) || u.value >= 0xC0 && u.properties.isAlphabetic
    }

    /// Lowercase, without accents.
    public static func fold(_ s: String) -> String {
        var ascii = true
        for b in s.utf8 where b >= 128 { ascii = false; break }
        if ascii { return s.lowercased() }
        // Compatibility mapping turns styled letters such as "ᴴᴰ" into plain ones.
        let plain = s.precomposedStringWithCompatibilityMapping.decomposedStringWithCanonicalMapping
        var out = String.UnicodeScalarView()
        for u in plain.unicodeScalars where !(0x300...0x36F).contains(u.value) {
            switch u {
            case "ø", "Ø": out.append("o")
            case "ł", "Ł": out.append("l")
            case "ı": out.append("i")
            case "ß": out.append("s"); out.append("s")
            case "æ", "Æ": out.append("a"); out.append("e")
            default: out.append(u)
            }
        }
        return String(out).lowercased()
    }

    /// Letters and digits, split into folded words. An apostrophe or a dot between letters joins ("76ers", "st.").
    public static func words(_ s: String) -> [String] {
        var out: [String] = []
        var cur: [UInt8] = []
        let f = fold(s)
        for b in f.utf8 {
            if (b >= 97 && b <= 122) || (b >= 48 && b <= 57) || b >= 128 {
                cur.append(b)
            } else if b == 39 { // '
                continue
            } else if !cur.isEmpty {
                out.append(String(decoding: cur, as: UTF8.self)); cur.removeAll(keepingCapacity: true)
            }
        }
        if !cur.isEmpty { out.append(String(decoding: cur, as: UTF8.self)) }
        return out
    }
}
