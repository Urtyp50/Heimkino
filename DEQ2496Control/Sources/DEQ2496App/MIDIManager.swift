import CoreMIDI
import Foundation
import DEQ2496Kit

struct MIDIEndpoint: Identifiable, Hashable {
    let id: MIDIUniqueID
    let name: String
    let ref: MIDIEndpointRef
}

/// Thin CoreMIDI wrapper: one input and one output endpoint, SysEx in and out.
final class MIDIManager {
    private var client = MIDIClientRef()
    private var inPort = MIDIPortRef()
    private var outPort = MIDIPortRef()
    private var connectedSource: MIDIEndpointRef = 0
    private(set) var destination: MIDIEndpointRef = 0

    private var assembler = SysExAssembler()
    private let assemblerLock = NSLock()
    private let sendQueue = DispatchQueue(label: "DEQ2496.midi.send")

    /// Called on the main thread for every complete SysEx message.
    var onSysEx: (([UInt8]) -> Void)?
    /// Called on the main thread when devices are added or removed.
    var onSetupChanged: (() -> Void)?

    private let packetDataOffset = MemoryLayout<MIDIPacket>.offset(of: \MIDIPacket.data) ?? 10

    init() {
        let status = MIDIClientCreateWithBlock("DEQ2496 Control" as CFString, &client) { [weak self] note in
            if note.pointee.messageID == .msgSetupChanged {
                DispatchQueue.main.async { self?.onSetupChanged?() }
            }
        }
        if status != noErr { NSLog("MIDIClientCreate failed: \(status)") }
        MIDIOutputPortCreate(client, "DEQ2496 out" as CFString, &outPort)
        MIDIInputPortCreateWithBlock(client, "DEQ2496 in" as CFString, &inPort) { [weak self] list, _ in
            self?.receive(list)
        }
    }

    deinit {
        MIDIClientDispose(client)
    }

    // MARK: Endpoints

    static func sources() -> [MIDIEndpoint] {
        (0..<MIDIGetNumberOfSources()).map { endpoint(MIDIGetSource($0)) }
    }

    static func destinations() -> [MIDIEndpoint] {
        (0..<MIDIGetNumberOfDestinations()).map { endpoint(MIDIGetDestination($0)) }
    }

    private static func endpoint(_ ref: MIDIEndpointRef) -> MIDIEndpoint {
        var name: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(ref, kMIDIPropertyDisplayName, &name)
        var uid: MIDIUniqueID = 0
        MIDIObjectGetIntegerProperty(ref, kMIDIPropertyUniqueID, &uid)
        let text: String = name.map { $0.takeRetainedValue() as String } ?? "MIDI \(ref)"
        return MIDIEndpoint(id: uid, name: text, ref: ref)
    }

    func connect(source: MIDIEndpoint?, destination: MIDIEndpoint?) {
        if connectedSource != 0 {
            MIDIPortDisconnectSource(inPort, connectedSource)
            connectedSource = 0
        }
        assemblerLock.lock(); assembler = SysExAssembler(); assemblerLock.unlock()
        if let s = source, MIDIPortConnectSource(inPort, s.ref, nil) == noErr {
            connectedSource = s.ref
        }
        self.destination = destination?.ref ?? 0
    }

    var isConnected: Bool { connectedSource != 0 && destination != 0 }

    // MARK: Sending

    /// Queues a message; `pause` is the time to wait afterwards (the DEQ2496 needs a moment
    /// after a full preset write, and some USB interfaces drop bytes when flooded).
    func send(_ bytes: [UInt8], pause: TimeInterval = 0.005) {
        let dest = destination
        let port = outPort
        guard dest != 0 else { return }
        sendQueue.async {
            let size = 1024 + bytes.count
            let raw = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
            defer { raw.deallocate() }
            let list = raw.bindMemory(to: MIDIPacketList.self, capacity: 1)
            let first = MIDIPacketListInit(list)
            bytes.withUnsafeBufferPointer { buf in
                _ = MIDIPacketListAdd(list, size, first, 0, bytes.count, buf.baseAddress!)
            }
            let status = MIDISend(port, dest, list)
            if status != noErr { NSLog("MIDISend failed: \(status)") }
            if pause > 0 { Thread.sleep(forTimeInterval: pause) }
        }
    }

    // MARK: Receiving

    private func receive(_ list: UnsafePointer<MIDIPacketList>) {
        var complete: [[UInt8]] = []
        assemblerLock.lock()
        for packet in list.unsafeSequence() {
            let count = Int(packet.pointee.length)
            let data = UnsafeRawPointer(packet).advanced(by: packetDataOffset).assumingMemoryBound(to: UInt8.self)
            complete += assembler.feed(UnsafeBufferPointer(start: data, count: count))
        }
        assemblerLock.unlock()
        guard !complete.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            for m in complete { self?.onSysEx?(m) }
        }
    }
}
