// Every editable value of the DEQ2496 with
//  - its address for command 0x22 (official MIDI implementation V1.4) and
//  - its byte offset inside the 378-byte preset message (reverse engineered from DEQ2496-Control).
// Offsets marked "unverified" in DEQ2496-protokoll.md still need confirmation on hardware.

public enum Channel: Int, CaseIterable, Sendable {
    case left = 0, right = 1
}

public enum Module: UInt8, Sendable {
    case geq = 0, peq = 1, deq = 2, width = 3, dyn = 4, io = 5, fbd = 6
    case bypass = 7, util = 8, rta = 9, memory = 11, meter = 12, menu = 127
}

/// Order of the bypass switches (module 7, offsets 1...6 left / 7...12 right).
public enum BypassTarget: Int, CaseIterable, Sendable {
    case geq = 0, peq, deq, width, dyn, limiter

    public var name: String {
        ["GEQ", "PEQ", "DEQ", "WIDTH", "DYN", "LIMIT"][rawValue]
    }
}

public enum IOField: Int, CaseIterable, Sendable {
    case input = 1, auxOutput = 2, rtaInput = 3, clock = 4, gainOffset = 5, digitalProtocol = 6
    case noiseShaper = 7, dither = 8, delayPath = 9, delayUnit = 10
    case delayLeft = 11, delayRight = 13, temperature = 15, noiseGain = 17

    var length: Int {
        switch self {
        case .delayLeft, .delayRight, .temperature: return 2
        default: return 1
        }
    }

    var range: ClosedRange<Int> {
        switch self {
        case .input, .auxOutput, .rtaInput, .dither: return 0...3
        case .clock: return 0...6
        case .gainOffset, .noiseGain: return 0...60
        case .digitalProtocol, .noiseShaper, .delayPath: return 0...1
        case .delayUnit: return 0...2
        case .delayLeft, .delayRight: return 0...15000
        case .temperature: return 0...400
        }
    }
}

public enum Param: Hashable, Sendable {
    // GEQ, band 0...30
    case geqGain(Channel, band: Int)
    // PEQ, filter 0...9
    case peqBandwidth(Channel, filter: Int)
    case peqFrequency(Channel, filter: Int)
    case peqGain(Channel, filter: Int)
    case peqMode(Channel, filter: Int)
    // DEQ, band 0...2
    case deqGain(Channel, band: Int)
    case deqThreshold(Channel, band: Int)
    case deqRatio(Channel, band: Int)
    case deqAttack(Channel, band: Int)
    case deqRelease(Channel, band: Int)
    case deqFilter(Channel, band: Int)
    case deqFrequency(Channel, band: Int)
    case deqBandwidth(Channel, band: Int)
    // Dynamics + limiter
    case dynMode(Channel)
    case dynGain(Channel)
    case dynThreshold(Channel)
    case dynRatio(Channel)
    case dynAttack(Channel)
    case dynRelease(Channel)
    case dynKnee(Channel)
    case limiterHold(Channel)
    case limiterThreshold(Channel)
    case limiterRelease(Channel)
    // Width (stereo only)
    case widthAsymmetry, widthStereo, widthRotation, widthBassTrim, widthFrequency, widthShuffle
    // I/O incl. delay
    case io(IOField)
    // Feedback destroyer
    case fbdDepth, fbdSensitivity, fbdThreshold
    case fbdActive(Channel)
    // Bypass
    case bypass(Channel, BypassTarget)

    // MARK: Command 0x22 address

    public var address: ParamAddress {
        func a(_ m: Module, _ o: Int, _ len: Int = 1) -> ParamAddress {
            ParamAddress(module: m.rawValue, offset: UInt8(o), length: len)
        }
        switch self {
        case let .geqGain(c, b): return a(.geq, (c == .left ? 3 : 34) + b)
        case let .peqBandwidth(c, f): return a(.peq, (c == .left ? 3 : 13) + f)
        case let .peqFrequency(c, f): return a(.peq, (c == .left ? 23 : 43) + 2 * f, 2)
        case let .peqGain(c, f): return a(.peq, (c == .left ? 63 : 73) + f)
        case let .peqMode(c, f): return a(.peq, (c == .left ? 83 : 93) + f)
        case let .deqGain(c, b): return a(.deq, (c == .left ? 3 : 6) + b)
        case let .deqThreshold(c, b): return a(.deq, (c == .left ? 9 : 12) + b)
        case let .deqRatio(c, b): return a(.deq, (c == .left ? 15 : 18) + b)
        case let .deqAttack(c, b): return a(.deq, (c == .left ? 21 : 27) + 2 * b, 2)
        case let .deqRelease(c, b): return a(.deq, (c == .left ? 33 : 39) + 2 * b, 2)
        case let .deqFilter(c, b): return a(.deq, (c == .left ? 45 : 48) + b)
        case let .deqFrequency(c, b): return a(.deq, (c == .left ? 51 : 57) + 2 * b, 2)
        case let .deqBandwidth(c, b): return a(.deq, (c == .left ? 63 : 66) + b)
        case let .dynMode(c): return a(.dyn, 3 + c.rawValue)
        case let .dynGain(c): return a(.dyn, 5 + c.rawValue)
        case let .dynThreshold(c): return a(.dyn, 7 + c.rawValue)
        case let .dynRatio(c): return a(.dyn, 9 + c.rawValue)
        case let .dynAttack(c): return a(.dyn, 11 + 2 * c.rawValue, 2)
        case let .dynRelease(c): return a(.dyn, 15 + 2 * c.rawValue, 2)
        case let .dynKnee(c): return a(.dyn, 19 + c.rawValue)
        case let .limiterHold(c): return a(.dyn, 21 + 2 * c.rawValue, 2)
        case let .limiterThreshold(c): return a(.dyn, 25 + 2 * c.rawValue, 2)
        case let .limiterRelease(c): return a(.dyn, 29 + 2 * c.rawValue, 2)
        case .widthAsymmetry: return a(.width, 2, 2)
        case .widthStereo: return a(.width, 4)
        case .widthRotation: return a(.width, 5)
        case .widthBassTrim: return a(.width, 6)
        case .widthFrequency: return a(.width, 7)
        case .widthShuffle: return a(.width, 8)
        case let .io(f): return a(.io, f.rawValue, f.length)
        case .fbdDepth: return a(.fbd, 2)
        case .fbdSensitivity: return a(.fbd, 3)
        case .fbdThreshold: return a(.fbd, 4)
        case let .fbdActive(c): return a(.fbd, 5 + c.rawValue)
        case let .bypass(c, t): return a(.bypass, (c == .left ? 1 : 7) + t.rawValue)
        }
    }

    public var length: Int { address.length }

    // MARK: Offset inside the 378-byte preset message (incl. F0)

    public var presetOffset: Int {
        switch self {
        case let .geqGain(c, b): return 13 + 2 * b + c.rawValue
        case let .peqBandwidth(c, f): return Preset.peqBase(c) + 5 * f
        case let .peqFrequency(c, f): return Preset.peqBase(c) + 5 * f + 1
        case let .peqGain(c, f): return Preset.peqBase(c) + 5 * f + 3
        case let .peqMode(c, f): return Preset.peqBase(c) + 5 * f + 4
        case let .deqGain(c, b): return Preset.deqBase(c) + 11 * b
        case let .deqThreshold(c, b): return Preset.deqBase(c) + 11 * b + 1
        case let .deqRatio(c, b): return Preset.deqBase(c) + 11 * b + 2
        case let .deqAttack(c, b): return Preset.deqBase(c) + 11 * b + 3
        case let .deqRelease(c, b): return Preset.deqBase(c) + 11 * b + 5
        case let .deqFilter(c, b): return Preset.deqBase(c) + 11 * b + 7
        case let .deqFrequency(c, b): return Preset.deqBase(c) + 11 * b + 8
        case let .deqBandwidth(c, b): return Preset.deqBase(c) + 11 * b + 10
        case let .dynMode(c): return 275 + 9 * c.rawValue
        case let .dynGain(c): return 276 + 9 * c.rawValue
        case let .dynThreshold(c): return 277 + 9 * c.rawValue
        case let .dynRatio(c): return 278 + 9 * c.rawValue
        case let .dynAttack(c): return 279 + 9 * c.rawValue
        case let .dynRelease(c): return 281 + 9 * c.rawValue
        case let .dynKnee(c): return 283 + 9 * c.rawValue
        case let .limiterHold(c): return 293 + 6 * c.rawValue
        case let .limiterThreshold(c): return 295 + 6 * c.rawValue
        case let .limiterRelease(c): return 297 + 6 * c.rawValue
        case .widthAsymmetry: return 262
        case .widthStereo: return 263
        case .widthRotation: return 264
        case .widthBassTrim: return 265
        case .widthFrequency: return 266
        case .widthShuffle: return 267
        case let .io(f): return 309 + f.rawValue
        case .fbdDepth: return 333
        case .fbdSensitivity: return 334
        case .fbdThreshold: return 335
        case let .fbdActive(c): return 336 + c.rawValue
        case let .bypass(c, t): return 343 + 2 * t.rawValue + c.rawValue
        }
    }

    /// Number of bytes the value occupies in the preset. Width asymmetry is 2 bytes in
    /// command 0x22 but only a single byte in the preset.
    public var presetLength: Int {
        if case .widthAsymmetry = self { return 1 }
        return length
    }

    // MARK: Value range (raw device values)

    public var range: ClosedRange<Int> {
        switch self {
        case .geqGain, .deqGain, .deqThreshold, .dynGain, .dynThreshold: return 0...60
        case .peqBandwidth: return 0...30
        case .peqFrequency, .deqFrequency: return 0...600
        case .peqGain: return 0...105
        case .peqMode, .deqFilter: return 0...4
        case .deqRatio: return 0...10
        case .deqAttack, .dynAttack, .limiterHold: return 0...200
        case .deqRelease, .dynRelease, .limiterRelease: return 0...255
        case .deqBandwidth: return 0...19
        case .dynMode, .fbdActive, .bypass: return 0...1
        case .dynRatio: return 0...15
        case .dynKnee: return 0...30
        case .limiterThreshold: return 0...240
        case .widthAsymmetry: return 0...180
        case .widthStereo: return 0...30
        case .widthRotation: return 0...90
        case .widthBassTrim: return 24...36
        case .widthFrequency: return 0...105
        case .widthShuffle: return 10...30
        case let .io(f): return f.range
        case .fbdDepth: return 63...105
        case .fbdSensitivity: return 30...90
        case .fbdThreshold: return 30...85
        }
    }

    public var channel: Channel? {
        switch self {
        case let .geqGain(c, _), let .peqBandwidth(c, _), let .peqFrequency(c, _), let .peqGain(c, _),
             let .peqMode(c, _), let .deqGain(c, _), let .deqThreshold(c, _), let .deqRatio(c, _),
             let .deqAttack(c, _), let .deqRelease(c, _), let .deqFilter(c, _), let .deqFrequency(c, _),
             let .deqBandwidth(c, _), let .dynMode(c), let .dynGain(c), let .dynThreshold(c), let .dynRatio(c),
             let .dynAttack(c), let .dynRelease(c), let .dynKnee(c), let .limiterHold(c),
             let .limiterThreshold(c), let .limiterRelease(c), let .fbdActive(c), let .bypass(c, _):
            return c
        default:
            return nil
        }
    }

    /// The same parameter on the other channel (used to mirror values in stereo-link mode).
    public var otherChannel: Param? {
        guard let c = channel else { return nil }
        let o: Channel = c == .left ? .right : .left
        switch self {
        case let .geqGain(_, b): return .geqGain(o, band: b)
        case let .peqBandwidth(_, f): return .peqBandwidth(o, filter: f)
        case let .peqFrequency(_, f): return .peqFrequency(o, filter: f)
        case let .peqGain(_, f): return .peqGain(o, filter: f)
        case let .peqMode(_, f): return .peqMode(o, filter: f)
        case let .deqGain(_, b): return .deqGain(o, band: b)
        case let .deqThreshold(_, b): return .deqThreshold(o, band: b)
        case let .deqRatio(_, b): return .deqRatio(o, band: b)
        case let .deqAttack(_, b): return .deqAttack(o, band: b)
        case let .deqRelease(_, b): return .deqRelease(o, band: b)
        case let .deqFilter(_, b): return .deqFilter(o, band: b)
        case let .deqFrequency(_, b): return .deqFrequency(o, band: b)
        case let .deqBandwidth(_, b): return .deqBandwidth(o, band: b)
        case .dynMode: return .dynMode(o)
        case .dynGain: return .dynGain(o)
        case .dynThreshold: return .dynThreshold(o)
        case .dynRatio: return .dynRatio(o)
        case .dynAttack: return .dynAttack(o)
        case .dynRelease: return .dynRelease(o)
        case .dynKnee: return .dynKnee(o)
        case .limiterHold: return .limiterHold(o)
        case .limiterThreshold: return .limiterThreshold(o)
        case .limiterRelease: return .limiterRelease(o)
        case .fbdActive: return .fbdActive(o)
        case let .bypass(_, t): return .bypass(o, t)
        default: return nil
        }
    }

    /// Firmware 2.5 ignores these via SysEx/NRPN while in stereo link mode
    /// (PEQ frequency of filters 6-10, DEQ #3 attack/release/frequency).
    /// They have to be changed by rewriting the edit buffer with command 0x20.
    public func needsPresetWorkaround(in mode: ChannelMode) -> Bool {
        guard mode == .stereoLink else { return false }
        switch self {
        case let .peqFrequency(_, f): return f >= 5
        case let .deqAttack(_, b), let .deqRelease(_, b), let .deqFrequency(_, b): return b == 2
        default: return false
        }
    }
}
