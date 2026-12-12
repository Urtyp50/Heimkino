import SwiftUI
import DEQ2496Kit

/// Preview of a REW filter file with the values the DEQ2496 will actually use.
struct REWImportSheet: View {
    @EnvironmentObject var model: DeviceModel
    @State private var left = true
    @State private var right = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("REW-Import: \(model.rewFileName)").font(.headline)
            if let r = model.rewImport {
                if let e = r.equaliser {
                    Text("REW-Equalizer: \(e)").foregroundStyle(.secondary)
                }
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                    GridRow {
                        Text("REW").bold()
                        Text("Typ").bold()
                        Text("Frequenz").bold()
                        Text("Gain").bold()
                        Text("Bandbreite").bold()
                        Text("→ PEQ").bold()
                    }
                    Divider().gridCellColumns(6)
                    ForEach(rows(r), id: \.filter.number) { row in
                        GridRow {
                            Text("\(row.filter.number)")
                            Text(typeName(row.filter))
                            Text(row.slot != nil ? Format.hz(Format.frequencyHz(row.setting.frequency)) : "–")
                            Text(row.slot != nil && row.setting.bandwidth < 29 ? Format.text(.peqGain(.left, filter: 0), row.setting.gain) : "–")
                            Text(row.slot != nil ? Format.text(.peqBandwidth(.left, filter: 0), row.setting.bandwidth) : "–")
                            Text(row.slot.map { "Filter \($0 + 1)" } ?? "übersprungen")
                                .foregroundStyle(row.slot == nil ? .secondary : .primary)
                        }
                        .monospacedDigit()
                    }
                }
                .font(.callout)

                ForEach(r.warnings, id: \.self) { w in
                    Label(w, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.callout)
                }

                Text("Frequenzen und Bandbreiten werden auf die festen Stufen des DEQ2496 gerundet. Alle 10 PEQ-Filter der gewählten Kanäle werden ersetzt.")
                    .font(.caption).foregroundStyle(.secondary)

                if model.isStereo {
                    Label("Stereo Link – gilt für beide Kanäle", systemImage: "link").foregroundStyle(.secondary)
                } else {
                    HStack {
                        Toggle("Links", isOn: $left)
                        Toggle("Rechts", isOn: $right)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Abbrechen") { model.rewImport = nil }.keyboardShortcut(.cancelAction)
                Button("Übernehmen") { model.applyREW(left: left, right: right) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.preset == nil || (!model.isStereo && !left && !right))
            }
            if model.preset == nil {
                Text("Zuerst mit dem Gerät verbinden oder eine .bin-Datei öffnen.").font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(20)
        .frame(minWidth: 640)
    }

    struct Row {
        let filter: REWFilter
        let setting: PEQSetting
        let slot: Int?
    }

    private func rows(_ r: REWImport) -> [Row] {
        var slot = 0
        return r.filters.map { f in
            if f.isUsable && slot < REWImport.maxFilters {
                defer { slot += 1 }
                return Row(filter: f, setting: REWImport.setting(for: f), slot: slot)
            }
            return Row(filter: f, setting: .off, slot: nil)
        }
    }

    private func typeName(_ f: REWFilter) -> String {
        if !f.enabled { return "aus" }
        switch f.kind {
        case .peak: return "Peak"
        case let .lowShelf(s): return "Low Shelf \(s) dB"
        case let .highShelf(s): return "High Shelf \(s) dB"
        case .lowCut: return "Low Cut"
        case .highCut: return "High Cut"
        case .none: return "–"
        case let .unsupported(n): return n
        }
    }
}
