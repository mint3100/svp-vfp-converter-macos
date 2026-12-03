import SwiftUI
import AppKit

@main
struct SVPVFPConverterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = ConverterModel.shared

    var body: some Scene {
        Window("SVP ↔ VFP 변환기", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 640, idealWidth: 700, minHeight: 600, idealHeight: 760)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("파일 열기…") { model.chooseInput() }
                    .keyboardShortcut("o")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // a SwiftPM executable starts as a background process: make it a regular app with a Dock icon and focus
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    /// files dropped on the Dock icon or opened with "Open With"
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        Task { @MainActor in ConverterModel.shared.load(url) }
    }
}
