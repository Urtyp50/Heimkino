import SwiftUI
import DEQ2496Kit

/// Horizontal slider for one parameter with its formatted value.
struct ParamSlider: View {
    @EnvironmentObject var model: DeviceModel
    let title: String
    let param: Param
    var inverted = false

    var body: some View {
        HStack {
            Text(title).frame(width: 110, alignment: .leading)
            Slider(value: model.binding(param, inverted: inverted),
                   in: Double(param.range.lowerBound)...Double(param.range.upperBound), step: 1)
            Text(Format.text(param, model.value(param), temperature: model.value(.io(.temperature))))
                .monospacedDigit()
                .frame(width: 130, alignment: .trailing)
        }
        .disabled(model.preset == nil)
    }
}

/// Picker over a list of named raw values (index = device value).
struct ParamPicker: View {
    @EnvironmentObject var model: DeviceModel
    let title: String
    let param: Param
    let options: [String]
    var offset = 0

    var body: some View {
        Picker(title, selection: model.intBinding(param)) {
            ForEach(options.indices, id: \.self) { i in
                Text(options[i]).tag(i + offset)
            }
        }
        .disabled(model.preset == nil)
    }
}

struct ParamToggle: View {
    @EnvironmentObject var model: DeviceModel
    let title: String
    let param: Param

    var body: some View {
        Toggle(title, isOn: model.boolBinding(param)).disabled(model.preset == nil)
    }
}

/// Vertical fader used for the 31-band GEQ (up = boost).
struct VerticalFader: View {
    @EnvironmentObject var model: DeviceModel
    let param: Param
    let label: String
    var height: CGFloat = 220

    var body: some View {
        VStack(spacing: 4) {
            Text(Format.number(Format.halfDB(model.value(param)), decimals: 1))
                .font(.system(size: 9).monospacedDigit())
                .frame(width: 30)
            Slider(value: model.binding(param, inverted: true), in: 0...60, step: 1)
                .rotationEffect(.degrees(-90))
                .frame(width: height)
                .frame(width: 26, height: height)
            Text(label).font(.system(size: 9)).frame(width: 30)
        }
        .disabled(model.preset == nil)
        .help("\(label) Hz: \(Format.text(param, model.value(param)))")
    }
}

/// Left/right selector; in stereo link only the left channel exists.
struct ChannelSelector: View {
    @EnvironmentObject var model: DeviceModel
    @Binding var channel: Channel

    var body: some View {
        if model.isStereo {
            Label("Stereo Link – Einstellungen gelten für beide Kanäle", systemImage: "link")
                .foregroundStyle(.secondary)
                .onAppear { channel = .left }
        } else {
            Picker("Kanal", selection: $channel) {
                Text("Links").tag(Channel.left)
                Text("Rechts").tag(Channel.right)
            }
            .pickerStyle(.segmented)
            .frame(width: 220)
        }
    }
}

struct NoDataHint: View {
    @EnvironmentObject var model: DeviceModel

    var body: some View {
        if model.preset == nil {
            Label("Noch keine Daten vom Gerät. Unter „Verbindung“ verbinden oder eine .bin-Datei öffnen.",
                  systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        }
    }
}
