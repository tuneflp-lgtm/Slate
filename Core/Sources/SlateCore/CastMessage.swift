import Foundation

/// One message to or from a Chromecast. On the wire it is a small protobuf after a four byte length.
public struct CastMessage: Equatable, Sendable {
    public var source, target, space, text: String
    public init(source: String, target: String, space: String, text: String) {
        self.source = source; self.target = target; self.space = space; self.text = text
    }
    private static let limit = 1 << 20

    public var packed: Data {
        var body = Data([0x08, 0x00])                       // protocol version
        func add(_ field: UInt8, _ s: String) {
            let d = Data(s.utf8)
            body.append(field << 3 | 2)
            var n = d.count
            while n > 127 { body.append(UInt8(n & 127) | 128); n >>= 7 }
            body.append(UInt8(n)); body.append(d)
        }
        add(2, source); add(3, target); add(4, space)
        body.append(contentsOf: [0x28, 0x00])               // the payload is text
        add(6, text)
        let n = UInt32(body.count)
        return Data([UInt8(n >> 24), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)]) + body
    }

    public enum Bad: Error { case message }

    /// Takes the next whole message off the front of the buffer. Nil when more data is needed.
    public static func next(_ buffer: inout Data) throws -> CastMessage? {
        let b = [UInt8](buffer.prefix(4))
        guard b.count == 4 else { return nil }
        let n = Int(b[0]) << 24 | Int(b[1]) << 16 | Int(b[2]) << 8 | Int(b[3])
        guard n <= limit else { throw Bad.message }
        guard buffer.count >= 4 + n else { return nil }
        let body = [UInt8](buffer.dropFirst(4).prefix(n))
        buffer = Data(buffer.dropFirst(4 + n))
        return try CastMessage(body)
    }

    private init(_ b: [UInt8]) throws {
        self.init(source: "", target: "", space: "", text: "")
        var i = 0
        func number() throws -> Int {
            var out = 0, shift = 0
            while i < b.count, shift < 56 {
                let x = b[i]; i += 1
                out |= Int(x & 127) << shift; shift += 7
                if x < 128 { return out }
            }
            throw Bad.message
        }
        while i < b.count {
            let key = try number()
            switch key & 7 {
            case 0: _ = try number()
            case 1: i += 8
            case 5: i += 4
            case 2:
                let n = try number()
                guard n <= b.count - i else { throw Bad.message }
                let s = String(decoding: b[i..<i + n], as: UTF8.self); i += n
                switch key >> 3 { case 2: source = s; case 3: target = s; case 4: space = s; case 6: text = s; default: break }
            default: throw Bad.message
            }
        }
    }
}
