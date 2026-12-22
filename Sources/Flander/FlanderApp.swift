import AppKit
import SwiftUI

@main
struct FlanderApp: App {
    @ObservedObject private var watch = FolderWatch.shared
    @StateObject private var model = AppModel()

    init() {
        // SwiftPM launches the executable without the packaged app's Info.plist.
        if Bundle.main.bundleURL.pathExtension != "app",
           let url = Bundle.module.url(forResource: "Flander", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = icon
        }
    }

    var body: some Scene {
        WindowGroup("Flander") {
            ContentView(model: model)
                .frame(minWidth: 820, minHeight: 620)
                .task { await model.prepareCasks() }
                .task {
                    if model.report.scannedAt == .distantPast {
                        model.scan()
                    }
                }
        }
        .defaultSize(width: 980, height: 760)

        MenuBarExtra {
            if let volume = model.internalVolume {
                Text("\(ByteCount.string(volume.free)) free on \(volume.name)")
            } else {
                Text("Flander")
            }
            Divider()
            if watch.active {
                Text("Watching " + (watch.folder?.lastPathComponent ?? "folder"))
                Button("Stop watching") { watch.stop() }
                Divider()
            }
            Button("Scan now") { model.scan() }
                .disabled(model.isScanning)
            Button("Open Flander") {
                NSApp.activate(ignoringOtherApps: true)
                for window in NSApp.windows where window.canBecomeMain {
                    window.makeKeyAndOrderFront(nil)
                }
            }
            Divider()
            Button("Quit") { NSApp.terminate(nil) }
        } label: {
            Label("Flander", systemImage: watch.active ? "eye.fill" : "externaldrive.fill.badge.checkmark")
        }
    }
}
