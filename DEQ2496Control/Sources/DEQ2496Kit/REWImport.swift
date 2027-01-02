// Import of Room EQ Wizard filter files ("File > Export > Export filter settings as text").
// Works best with REW's equaliser set to "FBQ2496" (bandwidth in octaves), but also accepts
// Q-based exports (e.g. "Generic") and both decimal separators.

import Foundation

public struct REWFilter: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case peak
        case lowShelf(slopeDB: Int)
        case highShelf(slopeDB: Int)
        case lowCut        // high pass
        case highCut       // low pass
        case none
        case unsupported(String)
    }

    public var number: Int
    public var enabled: Bool
    public var kind: Kind
    public var frequencyHz: Double?
    public var gainDB: Double?
    public var bandwidthOctaves: Double?
    public var q: Double?

    /// Bandwidth in octaves, converted from Q if necessary.
    public var octaves: Double? {
        if let b = bandwidthOctaves { return b }
        if let q, q > 0 { return 2 / log(2) * asinh(1 / (2 * q)) }
        return nil
    }

    /// True when this line results in an active DEQ2496 PEQ filter.
    public var isUsable: Bool {
        guard enabled, frequencyHz != nil else { return false }
        switch kind {
        case .none, .unsupported: return false
        default: return true
        }
    }
}

/// Raw DEQ2496 values for one PEQ filter.
public struct PEQSetting: Equatable, Sendable {
    public var mode: Int        // 0 OFF, 1 PARAM
    public var bandwidth: Int   // 0...30
    public var frequency: Int   // 0...600
    public var gain: Int        // 0...105

    public static let off = PEQSetting(mode: 0, bandwidth: 15, frequency: 340, gain: 30)
}

public struct REWImport: Sendable {
    public var equaliser: String?
    public var filters: [REWFilter]
    public var warnings: [String]

    public var usable: [REWFilter] { filters.filter(\.isUsable) }

    /// The DEQ2496 offers 10 PEQs per channel.
    public static let maxFilters = 10
    /// DEQ2496-Control limits imported gains to the parametric range of +/-15 dB.
    public static let gainLimit = 15.0

    public enum ParseError: Error, Equatable {
        case notAFilterFile
        case noFilters
    }

    public static func parse(_ text: String) throws -> REWImport {
        var equaliser: String?
        var filters: [REWFilter] = []
        var warnings: [String] = []
        var sawHeader = false

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("filter settings file") { sawHeader = true; continue }
            if line.lowercased().hasPrefix("equaliser:") || line.lowercased().hasPrefix("equalizer:") {
                equaliser = line.split(separator: ":", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) }
                continue
            }
            if let f = parseFilterLine(line) { filters.append(f) }
        }

        guard sawHeader || !filters.isEmpty else { throw ParseError.notAFilterFile }
        guard !filters.isEmpty else { throw ParseError.noFilters }

        if let e = equaliser, !e.uppercased().contains("FBQ2496") {
            warnings.append("REW-Equalizer ist „\(e)“, nicht FBQ2496. Bandbreiten werden aus Q umgerechnet und auf die festen Stufen des DEQ2496 gerundet.")
        }
        for f in filters where f.enabled {
            if case let .unsupported(name) = f.kind {
                warnings.append("Filter \(f.number): Typ „\(name)“ gibt es am DEQ2496 nicht – übersprungen.")
            }
            if let g = f.gainDB, abs(g) > gainLimit, f.isUsable {
                warnings.append("Filter \(f.number): Gain \(Format.number(g, decimals: 1)) dB auf ±15 dB begrenzt.")
            }
        }
        let count = filters.filter(\.isUsable).count
        if count > maxFilters {
            warnings.append("\(count) aktive Filter – der DEQ2496 hat nur \(maxFilters) pro Kanal. Filter ab Nr. \(maxFilters + 1) werden ignoriert.")
        }
        return REWImport(equaliser: equaliser, filters: filters, warnings: warnings)
    }

    /// "Filter  1: ON  PK       Fc   63.0 Hz  Gain  -5.0 dB  BW Oct 0.250"
    static func parseFilterLine(_ line: String) -> REWFilter? {
        let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard tokens.count >= 3, tokens[0].lowercased() == "filter" else { return nil }
        let numberToken = tokens[1].hasSuffix(":") ? String(tokens[1].dropLast()) : tokens[1]
        guard let number = Int(numberToken) else { return nil }
        var i = tokens[1].hasSuffix(":") ? 2 : 3     // also accept "Filter 1 : ON"
        guard i < tokens.count else { return nil }
        let state = tokens[i].uppercased()
        guard state == "ON" || state == "OFF" else { return nil }
        i += 1

        // Type tokens run until "Fc" (or the end of the line).
        var typeTokens: [String] = []
        while i < tokens.count, tokens[i].lowercased() != "fc" {
            typeTokens.append(tokens[i]); i += 1
        }

        func value(after key: String) -> Double? {
            guard let k = tokens.firstIndex(where: { $0.lowercased() == key.lowercased() }), k + 1 < tokens.count else { return nil }
            var j = k + 1
            if key.lowercased() == "bw", j < tokens.count, tokens[j].lowercased() == "oct" { j += 1 }
            guard j < tokens.count else { return nil }
            return finite(tokens[j])
        }

        let fc = value(after: "Fc").flatMap { $0 > 0 ? $0 : nil }
        let gain = value(after: "Gain")
        let q = value(after: "Q")
        var bwOct: Double?
        if let k = tokens.firstIndex(where: { $0.lowercased() == "bw" }), k + 1 < tokens.count {
            let unit = tokens[k + 1].lowercased()
            if unit == "oct" {
                bwOct = value(after: "BW")
            } else if unit.hasPrefix("/60") || tokens[k].lowercased().hasPrefix("bw/60") {
                // "BW/60 15" style: bandwidth in 1/60 octave units
                if let v = finite(tokens[k + 1]) { bwOct = v / 60 }
            }
        }
        if bwOct == nil, let k = tokens.firstIndex(where: { $0.lowercased() == "bw/60" }), k + 1 < tokens.count,
           let v = finite(tokens[k + 1]) {
            bwOct = v / 60
        }

        return REWFilter(number: number, enabled: state == "ON", kind: kind(typeTokens),
                         frequencyHz: fc, gainDB: gain, bandwidthOctaves: bwOct, q: q)
    }

    /// Number from a file; "nan", "inf" and absurd values would trap later when converted to Int.
    static func finite(_ token: String) -> Double? {
        guard let v = Double(token.replacingOccurrences(of: ",", with: ".")), v.isFinite, abs(v) <= 1_000_000 else { return nil }
        return v
    }

    static func kind(_ tokens: [String]) -> REWFilter.Kind {
        guard let first = tokens.first?.uppercased() else { return .none }
        let rest = tokens.dropFirst().joined(separator: " ").uppercased()
        let slope = rest.contains("12") ? 12 : 6
        switch first {
        case "PK", "PEQ", "PEAK", "PA", "MODAL": return .peak
        case "LS", "LSC", "LSQ", "LOWSHELF": return .lowShelf(slopeDB: first == "LSC" ? 12 : slope)
        case "HS", "HSC", "HSQ", "HIGHSHELF": return .highShelf(slopeDB: first == "HSC" ? 12 : slope)
        case "HP", "HPQ", "HPF", "LC": return .lowCut
        case "LP", "LPQ", "LPF", "HC": return .highCut
        case "NONE", "": return .none
        default: return .unsupported(tokens.joined(separator: " "))
        }
    }

    /// Converts one REW filter into DEQ2496 PEQ raw values.
    public static func setting(for f: REWFilter) -> PEQSetting {
        guard f.isUsable, let fc = f.frequencyHz else { return .off }
        let frequency = Format.frequencyIndex(forHz: fc)
        let g = max(-gainLimit, min(gainLimit, f.gainDB ?? 0))
        let gain = max(0, min(60, Int(((15 - g) * 2).rounded())))
        let bandwidth: Int
        switch f.kind {
        case .lowShelf(let s): bandwidth = s == 12 ? 26 : 25
        case .highShelf(let s): bandwidth = s == 12 ? 28 : 27
        case .lowCut: bandwidth = 29
        case .highCut: bandwidth = 30
        default: bandwidth = nearestBandwidth(octaves: f.octaves ?? 1)
        }
        return PEQSetting(mode: 1, bandwidth: bandwidth, frequency: frequency, gain: gain)
    }

    /// Nearest of the 25 PEQ bandwidth steps (compared on a log scale).
    public static func nearestBandwidth(octaves: Double) -> Int {
        let table = Tables.peqBandwidthOctaves
        var best = 0
        var bestDiff = Double.greatestFiniteMagnitude
        for (i, b) in table.enumerated() {
            let d = abs(log(b) - log(max(octaves, 0.001)))
            if d < bestDiff { bestDiff = d; best = i }
        }
        return best
    }

    /// The ten PEQ settings for one channel: usable filters in file order, remaining slots off.
    public var settings: [PEQSetting] {
        let used = usable.prefix(Self.maxFilters).map(Self.setting(for:))
        return used + Array(repeating: PEQSetting.off, count: Self.maxFilters - used.count)
    }
}

extension Preset {
    /// Writes the imported filters into the PEQ of the given channels (all 10 slots are replaced).
    public mutating func applyPEQ(_ settings: [PEQSetting], to channels: [Channel]) {
        for c in channels {
            for (f, s) in settings.prefix(REWImport.maxFilters).enumerated() {
                self[.peqMode(c, filter: f)] = s.mode
                self[.peqBandwidth(c, filter: f)] = s.bandwidth
                self[.peqFrequency(c, filter: f)] = s.frequency
                self[.peqGain(c, filter: f)] = s.gain
            }
        }
    }
}
