// Raw device value -> human readable text, per the official MIDI implementation V1.4
// plus the value lists taken from DEQ2496-Control.

import Foundation

public enum Format {
    /// GEQ / DEQ & DYN make-up gain / gain offsets: 0...60 -> +15...-15 dB.
    public static func halfDB(_ v: Int) -> Double { 15.0 - 0.5 * Double(v) }

    /// PEQ gain: 0...60 -> +15...-15 dB (0.5 dB), 61...105 -> -16...-60 dB (1 dB).
    public static func peqGainDB(_ v: Int) -> Double {
        v <= 60 ? 15.0 - 0.5 * Double(v) : -15.0 - Double(v - 60)
    }

    public static func frequencyHz(_ v: Int) -> Double {
        Tables.freqHz[clamp(v, Tables.freqHz.count)]
    }

    /// Nearest 0...600 step for a frequency in Hz.
    public static func frequencyIndex(forHz hz: Double) -> Int {
        var best = 0
        var bestDiff = Double.greatestFiniteMagnitude
        for (i, f) in Tables.freqHz.enumerated() {
            let d = abs(log2(f / hz))
            if d < bestDiff { bestDiff = d; best = i }
        }
        return best
    }

    public static func attackMs(_ v: Int) -> Double { Tables.attackMs[clamp(v, Tables.attackMs.count)] }
    public static func releaseMs(_ v: Int) -> Double { Tables.releaseMs[clamp(v, Tables.releaseMs.count)] }
    public static func holdMs(_ v: Int) -> Double { Tables.holdMs[clamp(v, Tables.holdMs.count)] }

    /// Delay value 0...15000 -> milliseconds (0.02 ms per step, max 300 ms).
    public static func delayMs(_ v: Int) -> Double { Double(v) * 0.02 }

    /// Temperature value 0...400 -> degrees Celsius.
    public static func temperatureC(_ v: Int) -> Double { Double(v) / 10.0 }

    /// Speed of sound used by the unit (m/s).
    public static func speedOfSound(celsius: Double) -> Double { 331.6 + 0.6 * celsius }

    public static func delayMeters(_ v: Int, temperature t: Int) -> Double {
        delayMs(v) / 1000.0 * speedOfSound(celsius: temperatureC(t))
    }

    public static func delayFeet(_ v: Int, temperature t: Int) -> Double {
        delayMeters(v, temperature: t) * 3.28
    }

    public static func dB(_ value: Double, decimals: Int = 1) -> String {
        let s = number(value, decimals: decimals)
        return (value > 0 ? "+" : "") + s + " dB"
    }

    public static func hz(_ value: Double) -> String {
        value >= 1000 ? number(value / 1000, decimals: value >= 10000 ? 1 : 2) + " kHz" : number(value, decimals: value < 100 ? 1 : 0) + " Hz"
    }

    public static func ms(_ value: Double) -> String {
        number(value, decimals: value < 10 ? 2 : (value < 100 ? 1 : 0)) + " ms"
    }

    /// Plain decimal formatting without Foundation (keeps the kit portable).
    public static func number(_ value: Double, decimals: Int) -> String {
        guard value.isFinite, abs(value) < 1e12 else { return "–" }   // Int() would trap
        var p = 1.0
        for _ in 0..<max(0, decimals) { p *= 10 }
        let scaled = (abs(value) * p).rounded()
        let neg = value < 0 && scaled != 0
        let intPart = Int(scaled / p)
        var text = String(intPart)
        if decimals > 0 {
            let frac = Int(scaled) - intPart * Int(p)
            var f = String(frac)
            while f.count < decimals { f = "0" + f }
            text += "." + f
        }
        return (neg ? "-" : "") + text
    }

    /// Text for a raw value of any parameter, as shown on the unit.
    public static func text(_ p: Param, _ v: Int, temperature: Int = 200) -> String {
        switch p {
        case .geqGain, .deqGain, .dynGain: return dB(halfDB(v))
        case .peqGain: return dB(peqGainDB(v))
        case .peqBandwidth: return v < Tables.peqBandwidth.count ? (v < 25 ? Tables.peqBandwidth[v] + " oct" : Tables.peqBandwidth[v]) : "?"
        case .peqFrequency, .deqFrequency: return hz(frequencyHz(v))
        case .peqMode: return pick(Tables.peqMode, v)
        case .deqThreshold, .dynThreshold: return dB(-Double(v), decimals: 0)
        case .deqRatio: return pick(Tables.deqRatio, v)
        case .dynRatio: return pick(Tables.dynRatio, v)
        case .deqAttack, .dynAttack: return ms(attackMs(v))
        case .deqRelease, .dynRelease, .limiterRelease: return ms(releaseMs(v))
        case .limiterHold: return ms(holdMs(v))
        case .deqFilter: return pick(Tables.deqFilter, v)
        case .deqBandwidth: return pick(Tables.deqBandwidth, v) + " oct"
        case .dynMode: return v == 0 ? "Expander" : "Compressor"
        case .dynKnee: return "\(v) dB"
        case .limiterThreshold: return dB(-Double(v) / 10.0)
        case .widthAsymmetry: return "\(v - 90)°"
        case .widthStereo, .widthShuffle: return number(Double(v) / 10.0, decimals: 1)
        case .widthRotation: return "\(v - 45)°"
        case .widthBassTrim: return dB(Double(v - 30) / 2.0)
        case .widthFrequency: return "\(350 + 10 * v) Hz"
        case let .io(f): return ioText(f, v, temperature: temperature)
        case .fbdDepth: return dB(peqGainDB(v), decimals: 0)
        case .fbdSensitivity: return dB(-Double(v) / 10.0)
        case .fbdThreshold: return dB(peqGainDB(v))
        case .fbdActive, .bypass: return v == 0 ? "Off" : "On"
        }
    }

    public static let inputNames = ["MAIN IN", "DIG IN OPT", "DIG IN XLR", "RTA/MIC"]
    public static let auxOutNames = ["INPUT", "BEHIND GEQ", "BEHIND DYN", "BEHIND WIDTH"]
    public static let rtaInputNames = ["INPUT", "OUTPUT", "DIG OUT", "RTA/MIC"]
    public static let clockNames = ["44.1 kHz", "48 kHz", "88.2 kHz", "96 kHz", "Word Clock", "Dig In XLR", "Dig In OPT"]
    public static let ditherNames = ["Off", "24 Bit", "20 Bit", "16 Bit"]
    public static let delayUnitNames = ["ms", "ft", "m"]

    static func ioText(_ f: IOField, _ v: Int, temperature: Int) -> String {
        switch f {
        case .input: return pick(inputNames, v)
        case .auxOutput: return pick(auxOutNames, v)
        case .rtaInput: return pick(rtaInputNames, v)
        case .clock: return pick(clockNames, v)
        case .gainOffset: return dB(halfDB(v))
        case .digitalProtocol: return v == 0 ? "S/PDIF" : "AES/EBU"
        case .noiseShaper: return v == 0 ? "Off" : "On"
        case .dither: return pick(ditherNames, v)
        case .delayPath: return v == 0 ? "MAIN" : "AUX"
        case .delayUnit: return pick(delayUnitNames, v)
        case .delayLeft, .delayRight:
            return ms(delayMs(v)) + " / " + number(delayMeters(v, temperature: temperature), decimals: 2) + " m"
        case .temperature: return number(temperatureC(v), decimals: 1) + " °C"
        case .noiseGain: return dB(-Double(v), decimals: 0)
        }
    }

    static func pick(_ list: [String], _ v: Int) -> String {
        v >= 0 && v < list.count ? list[v] : "?"
    }

    static func clamp(_ v: Int, _ count: Int) -> Int { max(0, min(count - 1, v)) }
}
