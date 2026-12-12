import AppKit
import CoreMIDI
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import DEQ2496Kit

/// App state. All methods are called on the main thread.
final class DeviceModel: ObservableObject {
    @Published var sources: [MIDIEndpoint] = []
    @Published var destinations: [MIDIEndpoint] = []
    @Published var sourceID: MIDIUniqueID? { didSet { UserDefaults.standard.set(sourceID.map { Int($0) }, forKey: "source") } }
    @Published var destinationID: MIDIUniqueID? { didSet { UserDefaults.standard.set(destinationID.map { Int($0) }, forKey: "destination") } }

    @Published var identity: String?
    @Published var status = "Nicht verbunden"
    /// The unit's current settings (edit buffer), read with command 60 00.
    @Published var preset: Preset?
    @Published var log: [String] = []

    @Published var slotTitles: [Int: String] = [:]
    @Published var scanning = false
    @Published var screen: [Bool]?
    /// Parsed REW file waiting for confirmation in the import sheet.
    @Published var rewImport: REWImport?
    @Published var rewFileName = ""

    /// Device ID used for outgoing messages (0x7F = any unit).
    var deviceID: UInt8 = DEQ2496.broadcastDevice

    private let midi = MIDIManager()
    private var pending: [Param: Int] = [:]
    private var pendingOrder: [Param] = []
    private var flushTimer: Timer?
    private var presetWriteTimer: Timer?
    private var identifyTimer: Timer?
    private var slotPresets: [Int: Preset] = [:]
    private var awaitingRecall: Int?
    /// Width asymmetry (0...180) does not fit the single 7-bit preset byte; its preset encoding
    /// is still unverified, so the last value sent is kept here.
    private var asymmetry: Int?

    init() {
        midi.onSysEx = { [weak self] in self?.handle($0) }
        midi.onSetupChanged = { [weak self] in self?.refreshPorts() }
        let d = UserDefaults.standard
        if let s = d.object(forKey: "source") as? Int { sourceID = MIDIUniqueID(s) }
        if let s = d.object(forKey: "destination") as? Int { destinationID = MIDIUniqueID(s) }
        refreshPorts()
    }

    var channelMode: ChannelMode { preset?.channelMode ?? .dualMono }
    var isStereo: Bool { channelMode == .stereoLink }

    // MARK: Connection

    func refreshPorts() {
        sources = MIDIManager.sources()
        destinations = MIDIManager.destinations()
        if sourceID == nil || !sources.contains(where: { $0.id == sourceID }) { sourceID = sources.first?.id }
        if destinationID == nil || !destinations.contains(where: { $0.id == destinationID }) { destinationID = destinations.first?.id }
    }

    func connect() {
        midi.connect(source: sources.first { $0.id == sourceID }, destination: destinations.first { $0.id == destinationID })
        identity = nil
        guard midi.isConnected else { status = "Bitte MIDI-Ein- und Ausgang wählen"; return }
        status = "Suche DEQ2496 …"
        midi.send(SysEx.identify(device: DEQ2496.broadcastDevice))
        identifyTimer?.invalidate()
        identifyTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
            guard let self, self.identity == nil else { return }
            self.status = "Keine Antwort. Am DEQ2496: UTILITY → Seite 2 → MIDI, SysEx Senden/Empfangen einschalten, Kabel In/Out prüfen."
        }
    }

    /// Reads the current settings (edit buffer) from the unit.
    func reload() {
        flushPending()
        midi.send(SysEx.requestPreset(0, device: deviceID))
        status = "Lese aktuelle Einstellungen …"
    }

    // MARK: Incoming

    private func handle(_ msg: [UInt8]) {
        guard let incoming = Incoming.parse(msg) else { return }
        switch incoming {
        case let .identity(text):
            identifyTimer?.invalidate()
            identity = text
            status = "Verbunden: \(text)"
            reload()
        case let .preset(number, p):
            if let slot = awaitingRecall, number == slot {
                awaitingRecall = nil
                slotPresets[number] = p
                midi.send(p.writeMessage(slot: 0, device: deviceID), pause: 0.3)
                status = "Preset \(number) „\(p.title)“ aktiviert"
                midi.send(SysEx.requestPreset(0, device: deviceID))
            } else if number == 0 {
                preset = p
                asymmetry = nil
                status = "Einstellungen gelesen (\(p.channelMode == .stereoLink ? "Stereo Link" : "Dual Mono"))"
            } else {
                slotPresets[number] = p
                slotTitles[number] = p.title.isEmpty ? "(ohne Namen)" : p.title
            }
        case let .screen(data):
            screen = Screen.decode(data)
        default:
            break
        }
        appendLog("◀︎ " + msg.prefix(12).map { String(format: "%02X", $0) }.joined(separator: " ") + (msg.count > 12 ? " … (\(msg.count) Bytes)" : ""))
    }

    private func appendLog(_ s: String) {
        log.append(s)
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }

    // MARK: Parameter access

    func value(_ p: Param) -> Int {
        if p == .widthAsymmetry, let a = asymmetry { return a }
        return preset?[p] ?? p.range.lowerBound
    }

    func set(_ p: Param, _ v: Int) {
        guard var current = preset else { return }
        let clamped = min(max(v, p.range.lowerBound), p.range.upperBound)
        if p == .widthAsymmetry {
            guard asymmetry != clamped else { return }
            asymmetry = clamped
            objectWillChange.send()
            queue(p, clamped)
            return
        }
        guard current[p] != clamped else { return }
        current[p] = clamped
        if isStereo, let other = p.otherChannel { current[other] = clamped }
        preset = current

        if p.needsPresetWorkaround(in: channelMode) {
            // Firmware 2.5 ignores this value via 0x22 in stereo link: rewrite the whole edit buffer.
            presetWriteTimer?.invalidate()
            presetWriteTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
                guard let self, let p = self.preset else { return }
                self.midi.send(p.writeMessage(slot: 0, device: self.deviceID), pause: 0.3)
            }
            return
        }
        queue(p, clamped)
    }

    private func queue(_ p: Param, _ v: Int) {
        if pending[p] == nil { pendingOrder.append(p) }
        pending[p] = v
        if flushTimer == nil {
            flushTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: false) { [weak self] _ in
                self?.flushPending()
            }
        }
    }

    /// Sends the latest value of every changed parameter (coalesces slider drags).
    private func flushPending() {
        flushTimer?.invalidate()
        flushTimer = nil
        for p in pendingOrder {
            guard let v = pending[p] else { continue }
            midi.send(SysEx.setValue(p.address, value: v, mode: channelMode, device: deviceID))
        }
        pending.removeAll()
        pendingOrder.removeAll()
    }

    func binding(_ p: Param, inverted: Bool = false) -> Binding<Double> {
        Binding(
            get: { [weak self] in
                let v = Double(self?.value(p) ?? 0)
                return inverted ? Double(p.range.upperBound + p.range.lowerBound) - v : v
            },
            set: { [weak self] newValue in
                let v = Int(newValue.rounded())
                self?.set(p, inverted ? p.range.upperBound + p.range.lowerBound - v : v)
            }
        )
    }

    func intBinding(_ p: Param) -> Binding<Int> {
        Binding(get: { [weak self] in self?.value(p) ?? 0 }, set: { [weak self] in self?.set(p, $0) })
    }

    func boolBinding(_ p: Param) -> Binding<Bool> {
        Binding(get: { [weak self] in (self?.value(p) ?? 0) != 0 }, set: { [weak self] in self?.set(p, $0 ? 1 : 0) })
    }

    /// Resets all 31 GEQ bands of one channel (or both in stereo link) to 0 dB.
    func resetGEQ(_ c: Channel) {
        for b in 0..<31 { set(.geqGain(c, band: b), 30) }
    }

    // MARK: Presets on the unit

    func scanSlots() {
        guard midi.isConnected else { return }
        scanning = true
        slotTitles = [:]
        // Empty slots do not answer at all, so requests are simply spaced out.
        for n in 1...64 {
            midi.send(SysEx.requestPreset(n, device: deviceID), pause: 0.15)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 64 * 0.16 + 1) { [weak self] in
            self?.scanning = false
        }
    }

    /// Loads preset `slot` from the unit's memory into the current settings.
    func recall(slot: Int) {
        awaitingRecall = slot
        midi.send(SysEx.requestPreset(slot, device: deviceID))
        status = "Lade Preset \(slot) …"
    }

    /// Stores the current settings into memory slot 1...64 (rejected by the unit if write protected).
    func store(slot: Int, title: String) {
        guard var p = preset else { return }
        flushPending()
        p.title = title
        midi.send(p.writeMessage(slot: slot, device: deviceID), pause: 0.3)
        slotTitles[slot] = p.title
        status = "Preset \(slot) „\(p.title)“ gespeichert"
    }

    func requestScreen() {
        midi.send(SysEx.requestScreen(device: deviceID))
    }

    // MARK: Files (.bin, compatible with DEQ2496-Control)

    func saveFile() {
        guard let p = preset else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "bin") ?? .data]
        panel.nameFieldStringValue = (p.title.isEmpty ? "DEQ2496" : p.title) + ".bin"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(p.raw).write(to: url)
            status = "Gespeichert: \(url.lastPathComponent)"
        } catch {
            status = "Fehler beim Speichern: \(error.localizedDescription)"
        }
    }

    func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "bin") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else { return }
        guard let p = Preset(raw: [UInt8](data)) else {
            status = "Keine gültige DEQ2496-Preset-Datei (erwartet: 378 Bytes SysEx)"
            return
        }
        preset = p
        midi.send(p.writeMessage(slot: 0, device: deviceID), pause: 0.3)
        status = "„\(url.lastPathComponent)“ an das Gerät gesendet"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.reload() }
    }

    // MARK: REW import

    func chooseREWFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "txt") ?? .text]
        panel.message = "REW: File → Export → Export filter settings as text (Equalizer FBQ2496)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url) else { status = "Datei konnte nicht gelesen werden"; return }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        do {
            rewImport = try REWImport.parse(text)
            rewFileName = url.lastPathComponent
        } catch REWImport.ParseError.noFilters {
            status = "Die REW-Datei enthält keine Filter."
        } catch {
            status = "Keine REW-Filterdatei. In REW: File → Export → Export filter settings as text."
        }
    }

    /// Writes the imported filters into the PEQ and sends the complete edit buffer once
    /// (one message instead of 40, and not affected by the stereo-link firmware bug).
    func applyREW(left: Bool, right: Bool) {
        guard var p = preset, let r = rewImport else { return }
        flushPending()
        var channels: [Channel] = []
        if left || isStereo { channels.append(.left) }
        if right || isStereo { channels.append(.right) }
        guard !channels.isEmpty else { return }
        p.applyPEQ(r.settings, to: channels)
        preset = p
        rewImport = nil
        midi.send(p.writeMessage(slot: 0, device: deviceID), pause: 0.3)
        let n = min(r.usable.count, REWImport.maxFilters)
        status = "REW-Import: \(n) Filter auf " + (channels.count == 2 ? "beide Kanäle" : (channels[0] == .left ? "links" : "rechts")) + " übertragen"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.reload() }
    }
}
