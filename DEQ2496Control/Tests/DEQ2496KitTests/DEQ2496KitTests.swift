import XCTest
@testable import DEQ2496Kit

final class SysExTests: XCTestCase {
    func hex(_ s: String) -> [UInt8] { s.split(separator: " ").map { UInt8($0, radix: 16)! } }

    func testIdentifyAndRequests() {
        XCTAssertEqual(SysEx.identify(), hex("F0 00 20 32 7F 12 01 F7"))
        XCTAssertEqual(SysEx.requestPreset(0), hex("F0 00 20 32 7F 12 60 00 F7"))
        XCTAssertEqual(SysEx.requestScreen(device: 0), hex("F0 00 20 32 00 12 76 F7"))
    }

    /// Both literal messages found in DEQ2496-Control.exe.
    func testSetValueVectorsFromWindowsTool() {
        XCTAssertEqual(SysEx.setValue(Param.peqFrequency(.left, filter: 0).address, value: 0, mode: .dualMono, device: 0),
                       hex("F0 00 20 32 00 12 22 01 00 17 02 00 00 F7"))
        XCTAssertEqual(SysEx.setValue(Param.geqGain(.left, band: 0).address, value: 0x20, mode: .stereoLink),
                       hex("F0 00 20 32 7F 12 22 00 01 03 01 20 F7"))
    }

    func testTwoByteValuesAreMSBFirst() {
        XCTAssertEqual(SysEx.encode(600, length: 2), [0x04, 0x58])
        XCTAssertEqual(SysEx.decode(msb: 0x04, lsb: 0x58), 600)
        let m = SysEx.setValue(Param.io(.delayLeft).address, value: 15000, mode: .dualMono)
        XCTAssertEqual(Array(m[7...12]), [0x05, 0x00, 0x0B, 0x02, 0x75, 0x18])
    }

    func testAddressesMatchOfficialTable() {
        XCTAssertEqual(Param.geqGain(.right, band: 30).address, ParamAddress(module: 0, offset: 64))
        XCTAssertEqual(Param.peqFrequency(.right, filter: 9).address, ParamAddress(module: 1, offset: 61, length: 2))
        XCTAssertEqual(Param.peqMode(.right, filter: 9).address, ParamAddress(module: 1, offset: 102))
        XCTAssertEqual(Param.deqRelease(.right, band: 2).address, ParamAddress(module: 2, offset: 43, length: 2))
        XCTAssertEqual(Param.deqBandwidth(.right, band: 2).address, ParamAddress(module: 2, offset: 68))
        XCTAssertEqual(Param.limiterRelease(.right).address, ParamAddress(module: 4, offset: 31, length: 2))
        XCTAssertEqual(Param.io(.temperature).address, ParamAddress(module: 5, offset: 15, length: 2))
        XCTAssertEqual(Param.bypass(.right, .limiter).address, ParamAddress(module: 7, offset: 12))
        XCTAssertEqual(Param.widthAsymmetry.address, ParamAddress(module: 3, offset: 2, length: 2))
    }

    func testAssemblerJoinsSplitPacketsAndSkipsRealtime() {
        var a = SysExAssembler()
        XCTAssertTrue(a.feed([0x90, 0x40, 0x7F, 0xF0, 0x00, 0x20]).isEmpty)
        XCTAssertTrue(a.feed([0xF8, 0x32, 0x00, 0x12]).isEmpty)
        let out = a.feed([0x02, 0x44, 0x45, 0x51, 0x00, 0xF7, 0xF0])
        XCTAssertEqual(out, [[0xF0, 0x00, 0x20, 0x32, 0x00, 0x12, 0x02, 0x44, 0x45, 0x51, 0x00, 0xF7]])
        XCTAssertEqual(Incoming.parse(out[0]), .identity("DEQ"))
    }
}

final class PresetTests: XCTestCase {
    /// Synthetic 378-byte preset with a known value in every module.
    func makePreset() -> Preset {
        var raw = [UInt8](repeating: 0, count: 378)
        raw[0...9] = [0xF0, 0x00, 0x20, 0x32, 0x00, 0x12, 0x20, 0x00, 0x02, 0x5E]
        raw[377] = 0xF7
        return Preset(raw: raw)!
    }

    func testRejectsWrongMessages() {
        XCTAssertNil(Preset(raw: [0xF0, 0xF7]))
        var raw = makePreset().raw
        raw[6] = 0x21
        XCTAssertNil(Preset(raw: raw))
    }

    func testOffsetsFoundInWindowsTool() {
        var p = makePreset()
        p[.geqGain(.left, band: 0)] = 1; XCTAssertEqual(p.raw[13], 1)
        p[.geqGain(.right, band: 30)] = 2; XCTAssertEqual(p.raw[74], 2)
        p[.peqFrequency(.left, filter: 0)] = 300; XCTAssertEqual(Array(p.raw[83...84]), [0x02, 0x2C])
        p[.peqMode(.right, filter: 9)] = 3; XCTAssertEqual(p.raw[181], 3)
        p[.deqGain(.left, band: 0)] = 5; XCTAssertEqual(p.raw[189], 5)
        p[.deqFrequency(.right, band: 2)] = 600; XCTAssertEqual(Array(p.raw[252...253]), [0x04, 0x58])
        p[.deqBandwidth(.right, band: 2)] = 7; XCTAssertEqual(p.raw[254], 7)
        // DEQ #3 left: bytes 214-220 are the ones DEQ2496-Control patches in its stereo-link workaround
        XCTAssertEqual(Param.deqAttack(.left, band: 2).presetOffset, 214)
        XCTAssertEqual(Param.deqFrequency(.left, band: 2).presetOffset, 219)
        p[.dynMode(.left)] = 1; XCTAssertEqual(p.raw[275], 1)
        p[.dynKnee(.right)] = 9; XCTAssertEqual(p.raw[292], 9)
        p[.limiterRelease(.right)] = 255; XCTAssertEqual(Array(p.raw[303...304]), [0x01, 0x7F])
        p[.widthShuffle] = 20; XCTAssertEqual(p.raw[267], 20)
        p[.io(.input)] = 2; XCTAssertEqual(p.raw[310], 2)
        p[.io(.delayLeft)] = 1000; XCTAssertEqual(Array(p.raw[320...321]), [0x07, 0x68])
        p[.io(.temperature)] = 200; XCTAssertEqual(Array(p.raw[324...325]), [0x01, 0x48])
        p[.fbdActive(.right)] = 1; XCTAssertEqual(p.raw[337], 1)
        XCTAssertEqual(p.raw[377], 0xF7)
    }

    func testValuesAreClampedToRange() {
        var p = makePreset()
        p[.geqGain(.left, band: 3)] = 999
        XCTAssertEqual(p[.geqGain(.left, band: 3)], 60)
        p[.widthBassTrim] = 0
        XCTAssertEqual(p[.widthBassTrim], 24)
    }

    func testTitleAndChannelMode() {
        var p = makePreset()
        p.title = "Living Room EQ with a long name"
        XCTAssertEqual(p.title, "Living Room EQ w")
        p.channelMode = .stereoLink
        XCTAssertEqual(p.raw[359], 1)
    }

    func testWriteMessageTargetsSlot() {
        let m = makePreset().writeMessage(slot: 0, device: 0x7F)
        XCTAssertEqual(Array(m[0...7]), [0xF0, 0x00, 0x20, 0x32, 0x7F, 0x12, 0x20, 0x00])
        XCTAssertEqual(m.count, 378)
        XCTAssertTrue(m.dropFirst().dropLast().allSatisfy { $0 < 0x80 })
    }

    func testParseRoundTrip() {
        let p = makePreset()
        XCTAssertEqual(Incoming.parse(p.raw), .preset(number: 0, p))
    }

    func testStereoLinkWorkaroundRule() {
        XCTAssertTrue(Param.peqFrequency(.left, filter: 5).needsPresetWorkaround(in: .stereoLink))
        XCTAssertFalse(Param.peqFrequency(.left, filter: 4).needsPresetWorkaround(in: .stereoLink))
        XCTAssertFalse(Param.peqFrequency(.left, filter: 9).needsPresetWorkaround(in: .dualMono))
        XCTAssertTrue(Param.deqRelease(.left, band: 2).needsPresetWorkaround(in: .stereoLink))
        XCTAssertFalse(Param.deqGain(.left, band: 2).needsPresetWorkaround(in: .stereoLink))
    }

    func testAllPresetOffsetsAreInsideDataArea() {
        var params: [Param] = [.widthAsymmetry, .widthStereo, .widthRotation, .widthBassTrim, .widthFrequency,
                               .widthShuffle, .fbdDepth, .fbdSensitivity, .fbdThreshold]
        for c in Channel.allCases {
            params += (0..<31).map { Param.geqGain(c, band: $0) }
            for f in 0..<10 {
                params += [.peqBandwidth(c, filter: f), .peqFrequency(c, filter: f), .peqGain(c, filter: f), .peqMode(c, filter: f)]
            }
            for b in 0..<3 {
                params += [.deqGain(c, band: b), .deqThreshold(c, band: b), .deqRatio(c, band: b), .deqAttack(c, band: b),
                           .deqRelease(c, band: b), .deqFilter(c, band: b), .deqFrequency(c, band: b), .deqBandwidth(c, band: b)]
            }
            params += [.dynMode(c), .dynGain(c), .dynThreshold(c), .dynRatio(c), .dynAttack(c), .dynRelease(c), .dynKnee(c),
                       .limiterHold(c), .limiterThreshold(c), .limiterRelease(c), .fbdActive(c)]
            params += BypassTarget.allCases.map { Param.bypass(c, $0) }
        }
        params += IOField.allCases.map { Param.io($0) }
        var used = Set<Int>()
        for p in params {
            for i in 0..<p.presetLength {
                let o = p.presetOffset + i
                XCTAssertTrue((10..<359).contains(o), "\(p) at \(o)")
                XCTAssertTrue(used.insert(o).inserted, "\(p) overlaps at \(o)")
            }
        }
    }
}

final class FormatTests: XCTestCase {
    func testGains() {
        XCTAssertEqual(Format.halfDB(0), 15)
        XCTAssertEqual(Format.halfDB(30), 0)
        XCTAssertEqual(Format.halfDB(60), -15)
        XCTAssertEqual(Format.peqGainDB(61), -16)
        XCTAssertEqual(Format.peqGainDB(105), -60)
        XCTAssertEqual(Format.text(.geqGain(.left, band: 0), 32), "-1.0 dB")
        XCTAssertEqual(Format.text(.fbdThreshold, 85), "-40.0 dB")
        XCTAssertEqual(Format.text(.fbdDepth, 63), "-18 dB")
    }

    func testTablesAndFrequency() {
        XCTAssertEqual(Tables.freqHz.count, 601)
        XCTAssertEqual(Format.frequencyHz(0), 20)
        XCTAssertEqual(Format.frequencyHz(600), 20000)
        XCTAssertEqual(Format.frequencyIndex(forHz: 1000), 340)
        XCTAssertEqual(Format.frequencyIndex(forHz: 5), 0)
        XCTAssertEqual(Format.frequencyIndex(forHz: 50000), 600)
        XCTAssertEqual(Tables.peqBandwidth.count, 31)
        XCTAssertEqual(Tables.attackMs.count, 201)
        XCTAssertEqual(Tables.releaseMs.count, 256)
        XCTAssertEqual(Tables.holdMs.count, 201)
        XCTAssertEqual(Tables.dynRatio.count, 16)
        XCTAssertEqual(Tables.deqRatio.count, 11)
        XCTAssertEqual(Tables.deqBandwidth.count, 20)
    }

    func testDelay() {
        XCTAssertEqual(Format.delayMs(15000), 300, accuracy: 1e-9)
        XCTAssertEqual(Format.delayMeters(15000, temperature: 0), 99.48, accuracy: 0.01)
        XCTAssertEqual(Format.text(.io(.delayLeft), 500, temperature: 200), "10.0 ms / 3.44 m")
    }

    func testNumberFormatting() {
        XCTAssertEqual(Format.number(-0.04, decimals: 1), "0.0")
        XCTAssertEqual(Format.number(2.25, decimals: 1), "2.3")
        XCTAssertEqual(Format.hz(1000), "1.00 kHz")
        XCTAssertEqual(Format.hz(20000), "20.0 kHz")
        XCTAssertEqual(Format.hz(63.5), "63.5 Hz")
    }
}
