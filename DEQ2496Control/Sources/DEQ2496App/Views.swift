import SwiftUI
import DEQ2496Kit

enum Page: String, CaseIterable, Identifiable {
    case connection = "Verbindung"
    case geq = "GEQ"
    case peq = "PEQ"
    case deq = "DEQ"
    case dyn = "Dynamik"
    case width = "Width"
    case io = "I/O & Delay"
    case fbd = "Feedback-Destroyer"
    case bypass = "Bypass"
    case presets = "Presets"
    case screen = "Display"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .connection: return "cable.connector"
        case .geq: return "slider.vertical.3"
        case .peq: return "waveform.path.ecg"
        case .deq: return "waveform.badge.magnifyingglass"
        case .dyn: return "gauge.with.dots.needle.33percent"
        case .width: return "arrow.left.and.right"
        case .io: return "arrow.triangle.branch"
        case .fbd: return "speaker.slash"
        case .bypass: return "power"
        case .presets: return "tray.full"
        case .screen: return "display"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var model: DeviceModel
    @State private var page: Page? = .connection

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, id: \.self, selection: $page) { p in
                Label(p.rawValue, systemImage: p.icon)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        detail
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                HStack {
                    Text(model.status).lineLimit(1).truncationMode(.tail)
                    Spacer()
                    if let p = model.preset {
                        Text(p.channelMode == .stereoLink ? "Stereo Link" : "Dual Mono").foregroundStyle(.secondary)
                    }
                    Button("Neu lesen") { model.reload() }.disabled(model.identity == nil)
                }
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .navigationTitle(page?.rawValue ?? "DEQ2496")
        }
        .sheet(isPresented: Binding(get: { model.rewImport != nil },
                                    set: { if !$0 { model.rewImport = nil } })) {
            REWImportSheet().environmentObject(model)
        }
    }

    @ViewBuilder private var detail: some View {
        switch page ?? .connection {
        case .connection: ConnectionView()
        case .geq: GEQView()
        case .peq: PEQView()
        case .deq: DEQView()
        case .dyn: DynamicsView()
        case .width: WidthView()
        case .io: IOView()
        case .fbd: FBDView()
        case .bypass: BypassView()
        case .presets: PresetsView()
        case .screen: ScreenView()
        }
    }
}

// MARK: - Connection

struct ConnectionView: View {
    @EnvironmentObject var model: DeviceModel

    var body: some View {
        Form {
            Picker("MIDI-Eingang (vom DEQ2496)", selection: $model.sourceID) {
                ForEach(model.sources) { Text($0.name).tag(Optional($0.id)) }
            }
            Picker("MIDI-Ausgang (zum DEQ2496)", selection: $model.destinationID) {
                ForEach(model.destinations) { Text($0.name).tag(Optional($0.id)) }
            }
            HStack {
                Button("Verbinden") { model.connect() }.keyboardShortcut(.defaultAction)
                Button("Geräteliste aktualisieren") { model.refreshPorts() }
            }
            if let id = model.identity {
                LabeledContent("Gerät", value: id)
            }
        }
        .frame(maxWidth: 560)

        GroupBox("Einrichtung am DEQ2496") {
            VStack(alignment: .leading, spacing: 4) {
                Text("1. UTILITY zweimal drücken (Seite 2).")
                Text("2. MIDI auf ON, SysEx Senden und Empfangen auf ON.")
                Text("3. MIDI OUT des Geräts mit dem Eingang des Interfaces verbinden, MIDI IN mit dem Ausgang.")
                Text("Hinweis: Änderungen direkt am Gerät werden nicht automatisch übertragen – dann „Neu lesen“ (⌘R).")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        GroupBox("MIDI-Protokoll (empfangen)") {
            ScrollView {
                Text(model.log.suffix(40).joined(separator: "\n"))
                    .font(.system(size: 10, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 160)
        }
    }
}

// MARK: - GEQ

struct GEQView: View {
    @EnvironmentObject var model: DeviceModel
    @State private var channel: Channel = .left

    private let labels = ["20", "25", "31", "40", "50", "63", "80", "100", "125", "160", "200", "250", "315", "400",
                          "500", "630", "800", "1k", "1k25", "1k6", "2k", "2k5", "3k15", "4k", "5k", "6k3", "8k",
                          "10k", "12k5", "16k", "20k"]

    var body: some View {
        NoDataHint()
        HStack {
            ChannelSelector(channel: $channel)
            Spacer()
            Button("Alle Bänder auf 0 dB") { model.resetGEQ(channel) }.disabled(model.preset == nil)
        }
        ScrollView(.horizontal) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<31, id: \.self) { b in
                    VerticalFader(param: .geqGain(channel, band: b), label: labels[b])
                }
            }
            .padding(.vertical, 8)
        }
        Text("Bereich ±15 dB in 0,5-dB-Schritten. Bei Stereo Link gilt der linke Kanal für beide Seiten.")
            .font(.caption).foregroundStyle(.secondary)
    }
}

// MARK: - PEQ

struct PEQView: View {
    @EnvironmentObject var model: DeviceModel
    @State private var channel: Channel = .left

    var body: some View {
        NoDataHint()
        HStack {
            ChannelSelector(channel: $channel)
            Spacer()
            Button("REW-Import …") { model.chooseREWFile() }
                .help("REW: File → Export → Export filter settings as text (Equalizer FBQ2496)")
        }
        if model.isStereo {
            Text("Filter 6–10: Die Frequenz wird wegen eines Firmware-Fehlers über das komplette Preset geschrieben (kurze Verzögerung).")
                .font(.caption).foregroundStyle(.secondary)
        }
        ForEach(0..<10, id: \.self) { f in
            GroupBox("Filter \(f + 1)") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 16) {
                        ParamPicker(title: "Modus", param: .peqMode(channel, filter: f),
                                    options: ["Off", "Parametrisch", "Auto (FBD)", "Single (FBD)", "Lock (FBD)"])
                            .frame(width: 230)
                        ParamPicker(title: "Typ / Bandbreite", param: .peqBandwidth(channel, filter: f),
                                    options: Tables.peqBandwidth.enumerated().map { $0.offset < 25 ? $0.element + " Okt." : $0.element })
                            .frame(width: 280)
                    }
                    ParamSlider(title: "Frequenz", param: .peqFrequency(channel, filter: f))
                    ParamSlider(title: "Gain", param: .peqGain(channel, filter: f), inverted: true)
                }
            }
        }
    }
}

// MARK: - DEQ

struct DEQView: View {
    @EnvironmentObject var model: DeviceModel
    @State private var channel: Channel = .left

    var body: some View {
        NoDataHint()
        ChannelSelector(channel: $channel)
        ForEach(0..<3, id: \.self) { b in
            GroupBox("DEQ \(b + 1)") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 16) {
                        ParamPicker(title: "Filter", param: .deqFilter(channel, band: b),
                                    options: ["Low Shelf 6 dB", "Low Shelf 12 dB", "High Shelf 6 dB", "High Shelf 12 dB", "Bandpass"])
                            .frame(width: 240)
                        ParamPicker(title: "Bandbreite", param: .deqBandwidth(channel, band: b),
                                    options: Tables.deqBandwidth.map { $0 + " Okt." })
                            .frame(width: 200)
                        ParamPicker(title: "Ratio", param: .deqRatio(channel, band: b), options: Tables.deqRatio)
                            .frame(width: 150)
                    }
                    ParamSlider(title: "Frequenz", param: .deqFrequency(channel, band: b))
                    ParamSlider(title: "Gain", param: .deqGain(channel, band: b), inverted: true)
                    ParamSlider(title: "Threshold", param: .deqThreshold(channel, band: b), inverted: true)
                    ParamSlider(title: "Attack", param: .deqAttack(channel, band: b))
                    ParamSlider(title: "Release", param: .deqRelease(channel, band: b))
                }
            }
        }
    }
}

// MARK: - Dynamics

struct DynamicsView: View {
    @EnvironmentObject var model: DeviceModel
    @State private var channel: Channel = .left

    var body: some View {
        NoDataHint()
        ChannelSelector(channel: $channel)
        GroupBox("Kompressor / Expander") {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 16) {
                    ParamPicker(title: "Modus", param: .dynMode(channel), options: ["Expander", "Kompressor"])
                        .frame(width: 240)
                    ParamPicker(title: "Ratio", param: .dynRatio(channel), options: Tables.dynRatio)
                        .frame(width: 150)
                }
                ParamSlider(title: "Threshold", param: .dynThreshold(channel), inverted: true)
                ParamSlider(title: "Gain", param: .dynGain(channel), inverted: true)
                ParamSlider(title: "Attack", param: .dynAttack(channel))
                ParamSlider(title: "Release", param: .dynRelease(channel))
                ParamSlider(title: "Knee", param: .dynKnee(channel))
            }
        }
        GroupBox("Limiter") {
            VStack(alignment: .leading, spacing: 6) {
                ParamSlider(title: "Threshold", param: .limiterThreshold(channel), inverted: true)
                ParamSlider(title: "Hold", param: .limiterHold(channel))
                ParamSlider(title: "Release", param: .limiterRelease(channel))
            }
        }
    }
}

// MARK: - Width

struct WidthView: View {
    @EnvironmentObject var model: DeviceModel

    var body: some View {
        NoDataHint()
        GroupBox("Stereobild (nur im Stereo-Betrieb wirksam)") {
            VStack(alignment: .leading, spacing: 6) {
                ParamSlider(title: "Stereobreite", param: .widthStereo)
                ParamSlider(title: "Asymmetrie", param: .widthAsymmetry)
                ParamSlider(title: "Rotation", param: .widthRotation)
                ParamSlider(title: "Shuffle", param: .widthShuffle)
                ParamSlider(title: "Bass Trim", param: .widthBassTrim)
                ParamSlider(title: "Frequenz", param: .widthFrequency)
            }
        }
        Text("Die Anzeige der Asymmetrie nach dem Einlesen ist noch nicht am Gerät verifiziert.")
            .font(.caption).foregroundStyle(.secondary)
    }
}

// MARK: - I/O & Delay

struct IOView: View {
    @EnvironmentObject var model: DeviceModel

    var body: some View {
        NoDataHint()
        GroupBox("Ein-/Ausgänge") {
            Form {
                ParamPicker(title: "Eingang", param: .io(.input), options: Format.inputNames)
                ParamPicker(title: "AUX / Digital Out", param: .io(.auxOutput), options: Format.auxOutNames)
                ParamPicker(title: "RTA-Eingang", param: .io(.rtaInput), options: Format.rtaInputNames)
                ParamPicker(title: "Clock", param: .io(.clock), options: Format.clockNames)
                ParamPicker(title: "Digitalformat", param: .io(.digitalProtocol), options: ["S/PDIF", "AES/EBU"])
                ParamPicker(title: "Dither", param: .io(.dither), options: Format.ditherNames)
                ParamToggle(title: "Noise Shaper", param: .io(.noiseShaper))
            }
            .frame(maxWidth: 480)
            ParamSlider(title: "Gain-Offset EQ", param: .io(.gainOffset), inverted: true)
        }
        GroupBox("Delay") {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 16) {
                    ParamPicker(title: "Pfad", param: .io(.delayPath), options: ["MAIN", "AUX"]).frame(width: 200)
                    ParamPicker(title: "Anzeige am Gerät", param: .io(.delayUnit), options: Format.delayUnitNames).frame(width: 220)
                }
                ParamSlider(title: "Delay links", param: .io(.delayLeft))
                ParamSlider(title: "Delay rechts", param: .io(.delayRight))
                ParamSlider(title: "Temperatur", param: .io(.temperature))
            }
        }
    }
}

// MARK: - Feedback destroyer

struct FBDView: View {
    @EnvironmentObject var model: DeviceModel

    var body: some View {
        NoDataHint()
        GroupBox("Feedback-Destroyer") {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 24) {
                    ParamToggle(title: "Links aktiv", param: .fbdActive(.left))
                    ParamToggle(title: "Rechts aktiv", param: .fbdActive(.right))
                }
                ParamSlider(title: "Max. Tiefe", param: .fbdDepth, inverted: true)
                ParamSlider(title: "Empfindlichkeit", param: .fbdSensitivity, inverted: true)
                ParamSlider(title: "Threshold", param: .fbdThreshold, inverted: true)
            }
        }
        Text("Die gefundenen Feedback-Filter erscheinen im PEQ als Modus Auto/Single/Lock.")
            .font(.caption).foregroundStyle(.secondary)
    }
}

// MARK: - Bypass

struct BypassView: View {
    @EnvironmentObject var model: DeviceModel

    var body: some View {
        NoDataHint()
        Grid(alignment: .leading, horizontalSpacing: 30, verticalSpacing: 10) {
            GridRow {
                Text("Modul").bold()
                Text("Links").bold()
                Text("Rechts").bold()
            }
            ForEach(BypassTarget.allCases, id: \.self) { t in
                GridRow {
                    Text(t.name)
                    Toggle("", isOn: model.boolBinding(.bypass(.left, t))).labelsHidden()
                    Toggle("", isOn: model.boolBinding(.bypass(.right, t))).labelsHidden()
                        .disabled(model.isStereo)
                }
                .disabled(model.preset == nil)
            }
        }
        Text("Eingeschaltet = Modul wird umgangen.").font(.caption).foregroundStyle(.secondary)
    }
}

// MARK: - Presets

struct PresetsView: View {
    @EnvironmentObject var model: DeviceModel
    @State private var title = ""
    @State private var slot = 1

    var body: some View {
        GroupBox("Aktuelle Einstellungen") {
            HStack {
                Button("Preset-Datei öffnen und senden …") { model.openFile() }
                Button("Als Preset-Datei sichern …") { model.saveFile() }.disabled(model.preset == nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(".bin-Dateien sind mit DEQ2496-Control (Windows) austauschbar.").font(.caption).foregroundStyle(.secondary)
        }
        GroupBox("Speicherplätze im Gerät") {
            VStack(alignment: .leading) {
                HStack {
                    Button(model.scanning ? "Lese …" : "Speicherplätze einlesen") { model.scanSlots() }
                        .disabled(model.scanning || model.identity == nil)
                    Text("dauert ca. 12 Sekunden").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Stepper("Platz \(slot)", value: $slot, in: 1...64).frame(width: 130)
                    TextField("Name (max. 16 Zeichen)", text: $title).frame(width: 220)
                    Button("Aktuelle Einstellungen hier speichern") { model.store(slot: slot, title: title) }
                        .disabled(model.preset == nil || model.identity == nil)
                }
                Divider()
                ForEach(model.slotTitles.keys.sorted(), id: \.self) { n in
                    HStack {
                        Text(String(format: "%02d", n)).monospacedDigit().frame(width: 30)
                        Text(model.slotTitles[n] ?? "")
                        Spacer()
                        Button("Aktivieren") { model.recall(slot: n) }
                        Button("Platz wählen") { slot = n; title = model.slotTitles[n] ?? "" }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { title = model.preset?.title ?? "" }
    }
}

// MARK: - Screen

struct ScreenView: View {
    @EnvironmentObject var model: DeviceModel

    var body: some View {
        HStack {
            Button("Display abrufen") { model.requestScreen() }.disabled(model.identity == nil)
            Text("Überträgt den aktuellen Bildschirminhalt des DEQ2496.").font(.caption).foregroundStyle(.secondary)
        }
        if let pixels = model.screen {
            Canvas { context, size in
                let scale = min(size.width / CGFloat(Screen.width), size.height / CGFloat(Screen.height))
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.55, green: 0.75, blue: 0.95)))
                for y in 0..<Screen.height {
                    for x in 0..<Screen.width where pixels[y * Screen.width + x] {
                        let r = CGRect(x: CGFloat(x) * scale, y: CGFloat(y) * scale, width: scale, height: scale)
                        context.fill(Path(r), with: .color(.black))
                    }
                }
            }
            .frame(width: CGFloat(Screen.width) * 2.5, height: CGFloat(Screen.height) * 2.5)
            .border(.secondary)
        }
    }
}
