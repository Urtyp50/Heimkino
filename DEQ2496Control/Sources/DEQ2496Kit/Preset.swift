/// One complete preset as sent by the unit in reply to command 0x60
/// (`F0 00 20 32 00 12 20 <nr> <lenH> <lenL> <data...> <title[16]> .. F7`, 378 bytes).
/// The raw bytes are also the on-disk format of DEQ2496-Control's `.bin` files.
public struct Preset: Equatable, Sendable {
    public private(set) var raw: [UInt8]

    public static let channelModeOffset = 359
    public static let titleOffset = 360
    public static let titleLength = 16

    static func peqBase(_ c: Channel) -> Int { c == .left ? 82 : 132 }
    static func deqBase(_ c: Channel) -> Int { c == .left ? 189 : 222 }

    /// Accepts a complete preset message (F0 ... F7) with command 0x20.
    public init?(raw: [UInt8]) {
        guard raw.count == DEQ2496.presetMessageLength,
              raw.first == 0xF0, raw.last == 0xF7,
              Array(raw[1...3]) == DEQ2496.manufacturer,
              raw[6] == Command.writePreset.rawValue else { return nil }
        self.raw = raw
    }

    public var number: Int { Int(raw[7]) }

    public var channelMode: ChannelMode {
        get { raw[Self.channelModeOffset] == 1 ? .stereoLink : .dualMono }
        set { raw[Self.channelModeOffset] = newValue.rawValue }
    }

    public var title: String {
        get {
            let bytes = raw[Self.titleOffset..<(Self.titleOffset + Self.titleLength)]
            return String(decoding: bytes.filter { $0 >= 0x20 && $0 < 0x7F }, as: UTF8.self)
                .trimmingTrailingSpaces()
        }
        set {
            let ascii = Array(newValue.utf8.filter { $0 >= 0x20 && $0 < 0x7F }.prefix(Self.titleLength))
            for i in 0..<Self.titleLength {
                raw[Self.titleOffset + i] = i < ascii.count ? ascii[i] : 0x20
            }
        }
    }

    public subscript(_ p: Param) -> Int {
        get {
            let o = p.presetOffset
            if p.presetLength == 2 { return SysEx.decode(msb: raw[o], lsb: raw[o + 1]) }
            return Int(raw[o])
        }
        set {
            let v = min(max(newValue, p.range.lowerBound), p.range.upperBound)
            let o = p.presetOffset
            let bytes = SysEx.encode(v, length: p.presetLength)
            for (i, b) in bytes.enumerated() { raw[o + i] = b }
        }
    }

    /// Message that writes this preset to `slot` (0 = current settings / edit buffer, 1...64 = memory).
    public func writeMessage(slot: Int, device: UInt8 = DEQ2496.broadcastDevice) -> [UInt8] {
        var m = raw
        m[4] = device & 0x7F
        m[5] = DEQ2496.modelID
        m[6] = Command.writePreset.rawValue
        m[7] = UInt8(clamping: max(0, min(64, slot)))
        return m
    }
}

extension String {
    func trimmingTrailingSpaces() -> String {
        var s = self
        while s.last == " " { s.removeLast() }
        return s
    }
}
