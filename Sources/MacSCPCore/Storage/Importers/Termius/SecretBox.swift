import Foundation

/// Decrypt-only NaCl `secretbox` (XSalsa20-Poly1305), the cipher Termius uses for local fields.
/// CryptoKit only offers ChaCha20-Poly1305, so this avoids adding libsodium for one import path.
enum SecretBox {
    static let keySize = 32
    static let nonceSize = 24
    static let tagSize = 16

    /// Returns nil when the key is wrong or the data was changed.
    static func open(_ box: [UInt8], nonce: [UInt8], key: [UInt8]) -> [UInt8]? {
        guard key.count == keySize, nonce.count == nonceSize, box.count >= tagSize else { return nil }
        let subkey = hsalsa20(key: key, input: Array(nonce[0..<16]))
        let streamNonce = Array(nonce[16..<24])
        let cipher = Array(box[tagSize...])

        // The first 32 keystream bytes are the Poly1305 key; the message starts right after them.
        var stream: [UInt8] = []
        stream.reserveCapacity(cipher.count + 96)
        var counter: UInt64 = 0
        while stream.count < cipher.count + 32 {
            stream += salsa20Block(key: subkey, nonce: streamNonce, counter: counter)
            counter += 1
        }

        let expected = poly1305(cipher, key: Array(stream[0..<32]))
        var difference: UInt8 = 0
        for i in 0..<tagSize { difference |= expected[i] ^ box[i] }
        guard difference == 0 else { return nil }
        return cipher.indices.map { cipher[$0] ^ stream[32 + $0] }
    }

    // MARK: - Salsa20

    private static func word(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }

    private static func bytes(_ words: [UInt32]) -> [UInt8] {
        words.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8),
                         UInt8(truncatingIfNeeded: $0 >> 16), UInt8(truncatingIfNeeded: $0 >> 24)] }
    }

    private static func initialState(key: [UInt8], input: [UInt8]) -> [UInt32] {
        [0x6170_7865, word(key, 0), word(key, 4), word(key, 8),
         word(key, 12), 0x3320_646e, word(input, 0), word(input, 4),
         word(input, 8), word(input, 12), 0x7962_2d32, word(key, 16),
         word(key, 20), word(key, 24), word(key, 28), 0x6b20_6574]
    }

    private static func rounds(_ x: inout [UInt32]) {
        func quarter(_ a: Int, _ b: Int, _ c: Int, _ d: Int) {
            func rotl(_ v: UInt32, _ n: UInt32) -> UInt32 { v << n | v >> (32 - n) }
            x[b] ^= rotl(x[a] &+ x[d], 7)
            x[c] ^= rotl(x[b] &+ x[a], 9)
            x[d] ^= rotl(x[c] &+ x[b], 13)
            x[a] ^= rotl(x[d] &+ x[c], 18)
        }
        for _ in 0..<10 {
            quarter(0, 4, 8, 12); quarter(5, 9, 13, 1); quarter(10, 14, 2, 6); quarter(15, 3, 7, 11)
            quarter(0, 1, 2, 3); quarter(5, 6, 7, 4); quarter(10, 11, 8, 9); quarter(15, 12, 13, 14)
        }
    }

    private static func hsalsa20(key: [UInt8], input: [UInt8]) -> [UInt8] {
        var x = initialState(key: key, input: input)
        rounds(&x)
        return bytes([x[0], x[5], x[10], x[15], x[6], x[7], x[8], x[9]])
    }

    private static func salsa20Block(key: [UInt8], nonce: [UInt8], counter: UInt64) -> [UInt8] {
        let counterBytes = (0..<8).map { UInt8(truncatingIfNeeded: counter >> (8 * UInt64($0))) }
        let start = initialState(key: key, input: nonce + counterBytes)
        var x = start
        rounds(&x)
        return bytes(zip(x, start).map { $0 &+ $1 })
    }

    // MARK: - Poly1305 (26-bit limbs)

    private static func poly1305(_ message: [UInt8], key: [UInt8]) -> [UInt8] {
        let mask: UInt64 = 0x3ff_ffff
        func limbs(_ b: [UInt8]) -> [UInt64] {
            let t = (0..<4).map { UInt64(word(b, $0 * 4)) }
            return [t[0] & mask,
                    (t[0] >> 26 | t[1] << 6) & mask,
                    (t[1] >> 20 | t[2] << 12) & mask,
                    (t[2] >> 14 | t[3] << 18) & mask,
                    t[3] >> 8]
        }
        var clamped = Array(key[0..<16])
        for i in [3, 7, 11, 15] { clamped[i] &= 15 }
        for i in [4, 8, 12] { clamped[i] &= 252 }
        let r = limbs(clamped)
        var h: [UInt64] = [0, 0, 0, 0, 0]

        func carry() {
            var c: UInt64 = 0
            for i in 0..<5 { h[i] += c; c = h[i] >> 26; h[i] &= mask }
            h[0] += c * 5
            c = h[0] >> 26; h[0] &= mask; h[1] += c
        }

        var offset = 0
        while offset < message.count {
            let end = min(offset + 16, message.count)
            var block = Array(message[offset..<end])
            let isFull = block.count == 16
            if !isFull { block.append(1); block += [UInt8](repeating: 0, count: 16 - block.count) }
            var m = limbs(block)
            if isFull { m[4] |= 1 << 24 }
            for i in 0..<5 { h[i] += m[i] }
            var product: [UInt64] = [0, 0, 0, 0, 0]
            for i in 0..<5 {
                for j in 0..<5 {
                    product[(i + j) % 5] += h[i] * r[j] * (i + j >= 5 ? 5 : 1)
                }
            }
            h = product
            carry()
            offset = end
        }
        carry(); carry()

        // Subtract p = 2^130 - 5 when h >= p.
        var g = h
        var c: UInt64 = 5
        for i in 0..<5 { g[i] += c; c = g[i] >> 26; g[i] &= mask }
        if c > 0 { h = g }

        let words: [UInt64] = [(h[0] | h[1] << 26) & 0xffff_ffff,
                               (h[1] >> 6 | h[2] << 20) & 0xffff_ffff,
                               (h[2] >> 12 | h[3] << 14) & 0xffff_ffff,
                               (h[3] >> 18 | h[4] << 8) & 0xffff_ffff]
        var sum: UInt64 = 0
        return bytes((0..<4).map { i in
            sum = words[i] + UInt64(word(key, 16 + i * 4)) + (sum >> 32)
            return UInt32(truncatingIfNeeded: sum)
        })
    }
}
