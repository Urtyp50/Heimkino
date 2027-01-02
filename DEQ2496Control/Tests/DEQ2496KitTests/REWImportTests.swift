import XCTest
@testable import DEQ2496Kit

final class REWImportTests: XCTestCase {
    /// Like the example in the DEQ2496-Control help (REW 5.19, German locale).
    let fbqGerman = """
    Filter Settings file

    Room EQ V5.19
    Dated: 12.02.2021 10:16:14

    Notes:

    Equaliser: FBQ2496
    Feb 12 10:16:14
    Filter  1: ON  PEQ      Fc   33,58 Hz  Gain -14,5 dB  BW Oct 0,750
    Filter  2: ON  PEQ      Fc   99,09 Hz  Gain -12,5 dB  BW Oct 0,750
    Filter  3: ON  PEQ      Fc   48,53 Hz  Gain   4,5 dB  BW Oct 0,250
    Filter  4: ON  None
    Filter  5: OFF PEQ      Fc   1000 Hz  Gain  -3,0 dB  BW Oct 1,000
    """

    /// REW 5.20+ style with "PK", dot decimals, shelf and cut filters.
    let fbqNew = """
    Filter Settings file

    Room EQ V5.20.13
    Dated: 01.03.2024, 18:02:11

    Notes:Example

    Equaliser: FBQ2496
    Filter  1: ON  PK       Fc   63.00 Hz  Gain  -5.00 dB  BW Oct 0.333
    Filter  2: ON  LS 12dB  Fc   80.00 Hz  Gain   3.00 dB
    Filter  3: ON  HS 6dB   Fc   8000 Hz   Gain  -2.00 dB
    Filter  4: ON  HP       Fc   25.0 Hz
    Filter  5: ON  LP       Fc   18000 Hz
    Filter  6: ON  PK       Fc   120 Hz    Gain -30.00 dB  BW Oct 0.500
    Filter  7: ON  NO       Fc   200 Hz
    """

    let generic = """
    Filter Settings file
    Equaliser: Generic
    Filter  1: ON  PK       Fc   1000 Hz  Gain  -6.0 dB  Q  1.41
    Filter  2: ON  PK       Fc    685 Hz  Gain   2.0 dB  Q  4.32
    """

    func testGermanFBQExport() throws {
        let r = try REWImport.parse(fbqGerman)
        XCTAssertEqual(r.equaliser, "FBQ2496")
        XCTAssertEqual(r.filters.count, 5)
        XCTAssertEqual(r.usable.count, 3)
        XCTAssertTrue(r.warnings.isEmpty, "\(r.warnings)")
        XCTAssertEqual(r.filters[0].frequencyHz, 33.58)
        XCTAssertEqual(r.filters[0].gainDB, -14.5)
        XCTAssertEqual(r.filters[2].bandwidthOctaves, 0.25)
        XCTAssertFalse(r.filters[4].enabled)

        let s = r.settings
        XCTAssertEqual(s.count, 10)
        XCTAssertEqual(s[0].mode, 1)
        XCTAssertEqual(s[0].gain, 59)                       // -14.5 dB
        XCTAssertEqual(s[0].bandwidth, 14)                  // 3/4 octave
        XCTAssertEqual(s[2].gain, 21)                       // +4.5 dB
        XCTAssertEqual(s[2].bandwidth, 11)                  // 1/4 octave
        XCTAssertEqual(Format.frequencyHz(s[0].frequency), 33.58, accuracy: 33.58 * 0.012)
        XCTAssertEqual(s[3], .off)
        XCTAssertEqual(s[9], .off)
    }

    func testNewFormatWithShelvesAndCuts() throws {
        let r = try REWImport.parse(fbqNew)
        XCTAssertEqual(r.filters.map(\.kind), [.peak, .lowShelf(slopeDB: 12), .highShelf(slopeDB: 6), .lowCut, .highCut,
                                               .peak, .unsupported("NO")])
        let s = r.settings
        XCTAssertEqual(s[0].bandwidth, 12)                  // 1/3 octave
        XCTAssertEqual(s[1].bandwidth, 26)                  // low shelf 12 dB
        XCTAssertEqual(s[1].gain, 24)                       // +3 dB
        XCTAssertEqual(s[2].bandwidth, 27)                  // high shelf 6 dB
        XCTAssertEqual(s[3].bandwidth, 29)                  // low cut
        XCTAssertEqual(s[4].bandwidth, 30)                  // high cut
        XCTAssertEqual(s[5].gain, 60)                       // -30 dB clamped to -15 dB
        XCTAssertEqual(s[6], .off)
        XCTAssertTrue(r.warnings.contains { $0.contains("±15 dB") })
        XCTAssertTrue(r.warnings.contains { $0.contains("„NO“") })
    }

    func testQBasedExportIsConverted() throws {
        let r = try REWImport.parse(generic)
        XCTAssertTrue(r.warnings.contains { $0.contains("Generic") })
        XCTAssertEqual(r.settings[0].bandwidth, 15)         // Q 1.41 = 1 octave
        XCTAssertEqual(r.settings[1].bandwidth, 12)         // Q 4.32 = 1/3 octave
        XCTAssertEqual(r.settings[1].frequency, 307)        // 685 Hz step
    }

    func testMoreThanTenFiltersAreCut() throws {
        let lines = (1...12).map { "Filter \($0): ON  PK  Fc \(100 * $0) Hz  Gain -1.0 dB  BW Oct 0.500" }
        let r = try REWImport.parse("Filter Settings file\nEqualiser: FBQ2496\n" + lines.joined(separator: "\n"))
        XCTAssertEqual(r.usable.count, 12)
        XCTAssertEqual(r.settings.count, 10)
        XCTAssertTrue(r.warnings.contains { $0.contains("12 aktive Filter") })
    }

    func testRejectsOtherFiles() {
        XCTAssertThrowsError(try REWImport.parse("Freq(Hz) SPL(dB)\n20 80.1\n")) { e in
            XCTAssertEqual(e as? REWImport.ParseError, .notAFilterFile)
        }
        XCTAssertThrowsError(try REWImport.parse("Filter Settings file\nEqualiser: FBQ2496\n")) { e in
            XCTAssertEqual(e as? REWImport.ParseError, .noFilters)
        }
    }

    func testAbsurdNumbersDoNotCrash() throws {
        for bad in ["nan", "inf", "-inf", "1e300", "-1e300", "0", "-5"] {
            let r = try REWImport.parse("""
                Filter Settings file
                Filter 1: ON  PK  Fc \(bad) Hz  Gain \(bad) dB  BW Oct \(bad)
                Filter 2: ON  PK  Fc 100 Hz  Gain \(bad) dB  Q \(bad)
                Filter 3: ON  PK  Fc 100 Hz  Gain -3 dB  BW/60 \(bad)
                """)
            XCTAssertEqual(r.settings.count, 10)
            for s in r.settings { XCTAssertTrue((0...60).contains(s.gain) && (0...600).contains(s.frequency)) }
        }
        XCTAssertEqual(Format.number(.nan, decimals: 1), "–")
        XCTAssertEqual(Format.number(.infinity, decimals: 1), "–")
    }

    func testApplyToPresetChannels() throws {
        var raw = [UInt8](repeating: 0, count: 378)
        raw[0...9] = [0xF0, 0x00, 0x20, 0x32, 0x00, 0x12, 0x20, 0x00, 0x02, 0x5E]
        raw[377] = 0xF7
        var p = Preset(raw: raw)!
        let s = try REWImport.parse(fbqGerman).settings
        p.applyPEQ(s, to: [.right])
        XCTAssertEqual(p[.peqGain(.right, filter: 0)], 59)
        XCTAssertEqual(p[.peqMode(.right, filter: 0)], 1)
        XCTAssertEqual(p[.peqMode(.right, filter: 9)], 0)
        XCTAssertEqual(p[.peqGain(.left, filter: 0)], 0)    // left untouched
        XCTAssertEqual(p.raw[132], UInt8(s[0].bandwidth))   // right PEQ block starts at 132
    }
}
