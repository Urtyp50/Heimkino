// Behringer DEQ2496 SysEx framing: F0 00 20 32 <device> 12 <command> <data...> F7

public enum DEQ2496 {
    public static let manufacturer: [UInt8] = [0x00, 0x20, 0x32]
    public static let modelID: UInt8 = 0x12
    /// Device ID 0x7F is accepted by every unit.
    public static let broadcastDevice: UInt8 = 0x7F
    /// Length of a complete single-preset message (command 0x20), including F0 ... F7.
    public static let presetMessageLength = 378
}

public enum Command: UInt8 {
    case identify = 0x01
    case identifyResponse = 0x02
    case writePreset = 0x20
    case writeModulePreset = 0x21
    case writeValue = 0x22
    case setMIDIChannel = 0x24
    case flashBlock = 0x34
    case flashResponse = 0x35
    case screenResponse = 0x36
    case requestPreset = 0x60
    case requestModulePreset = 0x61
    case requestScreen = 0x76
}

/// Address of a single value for command 0x22 (write single value).
public struct ParamAddress: Hashable, Sendable {
    public var module: UInt8
    public var offset: UInt8
    /// 1 or 2 data bytes.
    public var length: Int

    public init(module: UInt8, offset: UInt8, length: Int = 1) {
        self.module = module
        self.offset = offset
        self.length = length
    }
}

/// Channel mode used as `lrmode` in command 0x22 and stored in preset byte 359.
public enum ChannelMode: UInt8, Sendable {
    case dualMono = 0
    case stereoLink = 1
}

public enum SysEx {
    public static func message(device: UInt8 = DEQ2496.broadcastDevice, command: UInt8, data: [UInt8] = []) -> [UInt8] {
        var m: [UInt8] = [0xF0]
        m += DEQ2496.manufacturer
        m.append(device & 0x7F)
        m.append(DEQ2496.modelID)
        m.append(command & 0x7F)
        m += data.map { $0 & 0x7F }
        m.append(0xF7)
        return m
    }

    public static func identify(device: UInt8 = DEQ2496.broadcastDevice) -> [UInt8] {
        message(device: device, command: Command.identify.rawValue)
    }

    /// Request preset 1...64, or 0 for the current settings (temporary edit buffer).
    public static func requestPreset(_ number: Int, device: UInt8 = DEQ2496.broadcastDevice) -> [UInt8] {
        message(device: device, command: Command.requestPreset.rawValue, data: [UInt8(clamping: number)])
    }

    public static func requestScreen(device: UInt8 = DEQ2496.broadcastDevice) -> [UInt8] {
        message(device: device, command: Command.requestScreen.rawValue)
    }

    public static func setMIDIChannel(_ channel: Int, device: UInt8 = DEQ2496.broadcastDevice) -> [UInt8] {
        message(device: device, command: Command.setMIDIChannel.rawValue, data: [UInt8(clamping: max(0, min(15, channel)))])
    }

    /// Command 0x22. Two-byte values are sent MSB first (7 bit each).
    public static func setValue(_ address: ParamAddress, value: Int, mode: ChannelMode,
                                device: UInt8 = DEQ2496.broadcastDevice) -> [UInt8] {
        var data: [UInt8] = [address.module, mode.rawValue, address.offset, UInt8(address.length)]
        data += encode(value, length: address.length)
        return message(device: device, command: Command.writeValue.rawValue, data: data)
    }

    /// 7-bit encoding, MSB first.
    public static func encode(_ value: Int, length: Int) -> [UInt8] {
        let v = max(0, value)
        if length >= 2 {
            return [UInt8((v >> 7) & 0x7F), UInt8(v & 0x7F)]
        }
        return [UInt8(v & 0x7F)]
    }

    public static func decode(msb: UInt8, lsb: UInt8) -> Int {
        Int(msb & 0x7F) << 7 | Int(lsb & 0x7F)
    }
}

/// A parsed message received from the unit.
public enum Incoming: Equatable {
    case identity(String)
    case preset(number: Int, Preset)
    case modulePreset(number: Int, module: Int, data: [UInt8])
    case screen([UInt8])
    case flashAck(block: Int, status: Int)
    case other(command: UInt8, data: [UInt8])

    /// Returns nil for anything that is not a well-formed DEQ2496 SysEx message.
    public static func parse(_ msg: [UInt8]) -> Incoming? {
        guard msg.count >= 8, msg.first == 0xF0, msg.last == 0xF7,
              Array(msg[1...3]) == DEQ2496.manufacturer,
              msg[5] == DEQ2496.modelID || msg[5] == 0x7F else { return nil }
        let command = msg[6]
        let data = Array(msg[7..<(msg.count - 1)])
        switch command {
        case Command.identifyResponse.rawValue:
            let text = data.prefix { $0 != 0 }
            return .identity(String(decoding: text, as: UTF8.self))
        case Command.writePreset.rawValue:
            if let p = Preset(raw: msg) { return .preset(number: Int(msg[7]), p) }
            return .other(command: command, data: data)
        case Command.writeModulePreset.rawValue where data.count >= 3:
            return .modulePreset(number: Int(data[0]), module: Int(data[1]), data: Array(data.dropFirst(3)))
        case Command.screenResponse.rawValue:
            return .screen(data)
        case Command.flashResponse.rawValue where data.count >= 3:
            return .flashAck(block: SysEx.decode(msb: data[0], lsb: data[1]), status: Int(data[2]))
        default:
            return .other(command: command, data: data)
        }
    }
}

/// Reassembles SysEx messages that arrive split over several MIDI packets.
public struct SysExAssembler {
    private var buffer: [UInt8] = []
    private var inSysEx = false
    public var maxLength = 8192

    public init() {}

    /// Feed raw MIDI bytes; returns every SysEx message completed by them.
    public mutating func feed<S: Sequence>(_ bytes: S) -> [[UInt8]] where S.Element == UInt8 {
        var done: [[UInt8]] = []
        for b in bytes {
            if b >= 0xF8 { continue }               // realtime bytes may appear anywhere
            if b == 0xF0 {
                buffer = [b]; inSysEx = true
            } else if b == 0xF7 {
                if inSysEx { buffer.append(b); done.append(buffer) }
                buffer = []; inSysEx = false
            } else if inSysEx {
                if b & 0x80 != 0 {                  // any other status byte aborts the message
                    buffer = []; inSysEx = false
                } else if buffer.count < maxLength {
                    buffer.append(b)
                } else {
                    buffer = []; inSysEx = false
                }
            }
        }
        return done
    }
}

/// Decodes the 0x36 screen dump: 80 rows x 46 bytes, 7 pixels per byte (MSB = bit 6 first),
/// giving 322 x 80 pixels (the LCD shows 320). Firmware 2.5 sends 7 bytes short; missing pixels stay off.
public enum Screen {
    public static let bytesPerRow = 46
    public static let width = bytesPerRow * 7
    public static let height = 80

    /// Row-major bitmap, true = pixel on.
    public static func decode(_ data: [UInt8]) -> [Bool] {
        var pixels = [Bool](repeating: false, count: width * height)
        var bit = 0
        outer: for byte in data {
            for i in 0..<7 {
                if bit >= pixels.count { break outer }
                pixels[bit] = (byte << UInt8(i)) & 0x40 != 0
                bit += 1
            }
        }
        return pixels
    }
}
