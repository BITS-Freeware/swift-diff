/// A minimal, dependency-free SHA-1 implementation.
///
/// Needed to compute git blob object IDs for the `index` line of a git-style
/// unified diff. Git stores a blob as `blob <len>\0<content>` and its object
/// ID is the SHA-1 of that byte string. Only the first 7 hex characters are
/// used in the `index` line, but the full digest is computed.
///
/// This is a straightforward implementation of FIPS 180-1. It is not
/// optimized for speed (diff output is not the hot path) and is not
/// constant-time (no secret data is involved).
enum SHA1 {
    /// The SHA-1 digest of `data`, as 20 raw bytes.
    static func digest(_ data: [UInt8]) -> [UInt8] {
        var h0: UInt32 = 0x67452301
        var h1: UInt32 = 0xEFCDAB89
        var h2: UInt32 = 0x98BADCFE
        var h3: UInt32 = 0x10325476
        var h4: UInt32 = 0xC3D2E1F0

        // Pre-processing: pad the message.
        let bitLength = UInt64(data.count) * 8
        var msg = data
        msg.append(0x80)
        while msg.count % 64 != 56 {
            msg.append(0)
        }
        // Append the 64-bit big-endian bit length.
        for shift in stride(from: 56, through: 0, by: -8) {
            msg.append(UInt8((bitLength >> UInt64(shift)) & 0xFF))
        }

        var w = [UInt32](repeating: 0, count: 80)
        var offset = 0
        while offset < msg.count {
            for i in 0..<16 {
                let j = offset + i * 4
                w[i] = (UInt32(msg[j]) << 24)
                    | (UInt32(msg[j + 1]) << 16)
                    | (UInt32(msg[j + 2]) << 8)
                    | UInt32(msg[j + 3])
            }
            for i in 16..<80 {
                w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)
            }

            var a = h0
            var b = h1
            var c = h2
            var d = h3
            var e = h4

            for i in 0..<80 {
                var f: UInt32
                var k: UInt32
                switch i {
                case 0..<20:
                    f = (b & c) | (~b & d)
                    k = 0x5A827999
                case 20..<40:
                    f = b ^ c ^ d
                    k = 0x6ED9EBA1
                case 40..<60:
                    f = (b & c) | (b & d) | (c & d)
                    k = 0x8F1BBCDC
                default:
                    f = b ^ c ^ d
                    k = 0xCA62C1D6
                }
                let temp = rotl(a, 5) &+ f &+ e &+ k &+ w[i]
                e = d
                d = c
                c = rotl(b, 30)
                b = a
                a = temp
            }

            h0 = h0 &+ a
            h1 = h1 &+ b
            h2 = h2 &+ c
            h3 = h3 &+ d
            h4 = h4 &+ e
            offset += 64
        }

        var out = [UInt8]()
        out.reserveCapacity(20)
        for h in [h0, h1, h2, h3, h4] {
            out.append(UInt8((h >> 24) & 0xFF))
            out.append(UInt8((h >> 16) & 0xFF))
            out.append(UInt8((h >> 8) & 0xFF))
            out.append(UInt8(h & 0xFF))
        }
        return out
    }

    /// The SHA-1 digest of `data`, as a lowercase hex string.
    static func hex(_ data: [UInt8]) -> String {
        digest(data).map { String(format: "%02x", $0) }.joined()
    }

    /// The git blob object ID (7-char abbreviation) for file content `data`.
    static func gitBlobID(_ data: [UInt8]) -> String {
        var header = [UInt8]("blob".utf8)
        header.append(UInt8(" ".utf8.first!))
        header.append(contentsOf: [UInt8](String(data.count).utf8))
        header.append(0)
        let full = header + data
        return String(hex(full).prefix(7))
    }

    private static func rotl(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x << n) | (x >> (32 - n))
    }
}
