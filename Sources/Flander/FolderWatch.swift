import CoreServices
import Foundation
import Combine

@MainActor
final class FolderWatch: ObservableObject {
    static let shared = FolderWatch()
    struct Event: Identifiable {
        let id = UUID()
        let date = Date()
        let path: String
        let activity: String
        var observation = "Pending"
    }
    struct Summary: Codable, Identifiable {
        var id: String { folder }
        let folder: String
        let date: Date
        let names: [String]
    }
    @Published private(set) var folder: URL?
    @Published private(set) var active = false
    @Published private(set) var end: Date?
    @Published private(set) var events: [Event] = []
    @Published private(set) var warning: String?
    @Published private(set) var names = Set<String>()
    @Published private(set) var history: [Summary] = []
    private let key = "folderWatchSummaries"
    private var stream: FSEventStreamRef?
    private var timer: Task<Void, Never>?
    private var sampling: Task<Void, Never>?
    private var pending: [String: UUID] = [:]

    private init() {
        if let data = UserDefaults.standard.data(forKey: key) {
            history = (try? JSONDecoder().decode([Summary].self, from: data)) ?? []
        }
    }

    func save() {
        guard let folder, !names.isEmpty else { return }
        history.removeAll { $0.folder == folder.path }
        history.insert(Summary(folder: folder.path, date: Date(), names: names.sorted()), at: 0)
        history = Array(history.prefix(50))
        UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: key)
    }

    func clearHistory() {
        history = []
        UserDefaults.standard.removeObject(forKey: key)
    }

    func start(_ url: URL, seconds: Int?) {
        guard !active else { return }
        let root = url.resolvingSymlinksInPath()
        folder = root
        events = []
        names = []
        warning = nil
        end = nil
        guard (try? root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
              FileManager.default.isReadableFile(atPath: root.path) else {
            warning = "Cannot read this folder."
            return
        }
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
        guard let source = FSEventStreamCreate(nil, { source, _, count, raw, flags, _ in
            let paths = raw.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            MainActor.assumeIsolated {
                let watch = FolderWatch.shared
                guard watch.stream == source else { return }
                if count > 200 { watch.warning = "High activity. Showing the latest 200 events." }
                for index in max(0, count - 200)..<count {
                    watch.receive(String(cString: paths[index]), flags[index])
                    if !watch.active { break }
                }
            }
        }, nil, [root.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.35,
            FSEventStreamCreateFlags(flags)) else {
            warning = "Could not create a folder watch."
            return
        }
        stream = source
        FSEventStreamSetDispatchQueue(source, .main)
        guard FSEventStreamStart(source) else {
            warning = "Folder events are unavailable."
            stop()
            return
        }
        active = true
        if let seconds {
            end = Date().addingTimeInterval(Double(seconds))
            timer = Task {
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { stop() }
            }
        }
    }

    func stop() {
        timer?.cancel()
        sampling?.cancel()
        sampling = nil
        pending = [:]
        if let stream {
            if active { FSEventStreamStop(stream) }
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
        active = false
        end = nil
        for i in events.indices where events[i].observation == "Pending" {
            events[i].observation = "Not sampled"
        }
    }

    private func receive(_ path: String, _ flags: UInt32) {
        guard let root = folder?.path, active else { return }
        func has(_ flag: Int) -> Bool { flags & UInt32(flag) != 0 }
        if has(kFSEventStreamEventFlagRootChanged) || has(kFSEventStreamEventFlagUnmount) {
            warning = "Folder moved or unavailable. Watch stopped."
            stop()
            return
        }
        if has(kFSEventStreamEventFlagMustScanSubDirs) {
            warning = "Some events were dropped. This report is incomplete."
        }
        guard path == root || path.hasPrefix(root == "/" ? "/" : root + "/") else { return }
        var actions: [String] = []
        if has(kFSEventStreamEventFlagItemCreated) { actions.append("Created") }
        if has(kFSEventStreamEventFlagItemModified) { actions.append("Modified") }
        if has(kFSEventStreamEventFlagItemRenamed) { actions.append("Renamed") }
        if has(kFSEventStreamEventFlagItemRemoved) { actions.append("Removed") }
        let event = Event(path: path, activity: actions.isEmpty ? "Changed" : actions.joined(separator: ", "))
        events.insert(event, at: 0)
        pending[path] = event.id
        if events.count > 200 {
            let old = events.removeLast()
            if pending[old.path] == old.id { pending[old.path] = nil }
        }
        guard sampling == nil else { return }
        sampling = Task {
            while !pending.isEmpty && !Task.isCancelled {
                let batch = pending
                let cutoff = events.first?.id
                pending = [:]
                let result = await OpenFiles.check([], watchedPaths: batch)
                guard !Task.isCancelled else { return }
                guard let first = events.firstIndex(where: { $0.id == cutoff }) else { continue }
                for i in first..<events.count where events[i].observation == "Pending" {
                    guard let id = batch[events[i].path] else { continue }
                    let matches = result.users[id] ?? []
                    names.formUnion(matches)
                    events[i].observation = matches.isEmpty
                        ? (result.visibility == .observed ? "None observed" : "Check incomplete")
                        : matches.sorted().joined(separator: ", ")
                }
                try? await Task.sleep(for: .seconds(2))
            }
            if !Task.isCancelled { sampling = nil }
        }
    }
}
