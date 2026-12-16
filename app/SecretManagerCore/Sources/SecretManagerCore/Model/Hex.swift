extension Sequence<UInt8> {
    /// Lower-case hexadecimal, two characters per byte.
    var hex: String {
        map { byte in
            let text = String(byte, radix: 16)
            return byte < 16 ? "0" + text : text
        }.joined()
    }
}
