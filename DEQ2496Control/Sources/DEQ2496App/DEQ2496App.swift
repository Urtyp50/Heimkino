import AppKit
import SwiftUI

@main
struct DEQ2496ControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = DeviceModel()

    var body: some Scene {
        WindowGroup("DEQ2496 Control") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 980, minHeight: 640)
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Gerät") {
                Button("Einstellungen neu lesen") { model.reload() }.keyboardShortcut("r")
                Divider()
                Button("Preset-Datei öffnen …") { model.openFile() }.keyboardShortcut("o")
                Button("Als Preset-Datei sichern …") { model.saveFile() }.keyboardShortcut("s")
                Divider()
                Button("REW-Filter importieren …") { model.chooseREWFile() }.keyboardShortcut("i")
            }
        }
    }
}

/// Makes the window come to the front when started with `swift run` (no app bundle).
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
