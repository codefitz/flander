import SwiftUI

struct WatchOptions: View {
    let folder: URL
    @Binding var presented: Bool

    var body: some View {
        Menu("Watch This Folder", systemImage: "eye") {
            Button("5 minutes") { start(300) }
            Button("30 minutes") { start(1800) }
            Button("Until I stop") { start(nil) }
        }
        .disabled(FolderWatch.shared.active)
    }

    private func start(_ seconds: Int?) {
        FolderWatch.shared.start(folder, seconds: seconds)
        presented = true
    }
}

struct WatchReport: View {
    @ObservedObject var watch: FolderWatch
    @Environment(\.dismiss) private var dismiss
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(watch.active ? "Watching folder" : "Folder watch", systemImage: "eye").font(.title2.bold())
                if let end = watch.end { Text("Until \(end.formatted(date: .omitted, time: .standard))") }
                Spacer()
                if watch.active { Button("Stop watching") { watch.stop() } }
                Button("Done") { dismiss() }
            }
            if let folder = watch.folder {
                Text(folder.path).textSelection(.enabled)
                Text("Events may be combined or missed. Processes had the path open when sampled and may only have been reading it.")
                    .foregroundStyle(.secondary)
                if let warning = watch.warning { Text(warning).foregroundStyle(.orange) }
                Table(watch.events) {
                    TableColumn("Observed") { Text($0.date.formatted(date: .omitted, time: .standard)) }.width(90)
                    TableColumn("Activity", value: \.activity)
                    TableColumn("Path") { event in
                        let relative = event.path.dropFirst(folder.path.count).drop(while: { $0 == "/" })
                        Text(relative.isEmpty ? "." : String(relative)).help(event.path)
                    }
                    TableColumn("Open by", value: \.observation)
                }
                .overlay {
                    if watch.events.isEmpty { Text(watch.active ? "Waiting for changes…" : "No events recorded") }
                }
                HStack {
                    Text("Latest 200 events in memory. A new watch replaces this list.").font(.caption)
                    Spacer()
                    Button(saved ? "Saved" : "Save summary") { watch.save(); saved = true }
                        .disabled(saved || watch.names.isEmpty || watch.active)
                }
            } else {
                Text("Right-click a folder in the browser and choose Watch This Folder.")
                Spacer()
            }
            Divider()
            HStack {
                Text("Saved on this Mac").font(.headline)
                Spacer()
                if !watch.history.isEmpty { Button("Clear history") { watch.clearHistory(); saved = false } }
            }
            Text("Stop watching to save the folder path, date and observed process names. Quitting ends monitoring.").font(.caption)
            if !watch.history.isEmpty {
                List(watch.history) { entry in
                    VStack(alignment: .leading) {
                        Text(entry.folder).fontWeight(.medium)
                        Text(entry.date.formatted() + " · " + entry.names.joined(separator: ", ")).foregroundStyle(.secondary)
                    }
                }.frame(height: 100)
            }
        }
        .padding(22)
        .frame(minWidth: 740, minHeight: 510)
    }
}
