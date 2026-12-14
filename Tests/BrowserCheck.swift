import Foundation

@main
struct BrowserCheck {
    @MainActor static func main() async throws {
        let model = AppModel()
        let manager = FileManager.default
        let root = URL(fileURLWithPath: manager.currentDirectoryPath).appending(path: UUID().uuidString)
        let parent = root.appending(path: "parent")
        let child = parent.appending(path: "child")
        try manager.createDirectory(at: child, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }

        func displayedSize() async throws -> Int64 {
            for _ in 0..<500 {
                if !model.loadingDirectory {
                    precondition(model.entries.count == 1 && !model.entries[0].awaitingSize)
                    return model.entries[0].size
                }
                try await Task.sleep(for: .milliseconds(10))
            }
            fatalError("Browser timed out")
        }

        model.browse(root)
        let initial = try await displayedSize()
        precondition(initial == 0 && model.entries[0].indicator == .unknown)
        let home = manager.homeDirectoryForCurrentUser
        precondition(FileGuide.indicator(for: home.appending(path: ".bash_history")) == .settings)
        precondition(FileGuide.indicator(for: home.appending(path: ".aws/credentials")) == .critical)
        precondition(FileGuide.indicator(for: child.appending(path: "unknown.tmp")) == .unknown)
        try Data().write(to: child.appending(path: ".DS_Store"))
        model.sizeFilter = .nonzero
        precondition(model.entries.isEmpty)
        model.sizeFilter = .all
        try Data(repeating: 1, count: 65536).write(to: child.appending(path: "new"))
        model.browse(parent)
        let nested = try await displayedSize()
        precondition(nested == initial, "Drilling down recalculated a scanned folder")
        model.browse(root)
        let revisited = try await displayedSize()
        precondition(revisited == initial, "Going up recalculated a scanned folder")
        model.refreshBrowser()
        let refreshed = try await displayedSize()
        precondition(refreshed > initial && model.entries[0].indicator == .reproducible)
        let examples: [(String, FileGuide.Indicator)] = [
            ("options.ini", .settings), ("letter.DOCX", .personal), ("Demo.app/Contents/Info.plist", .critical)
        ]
        for (name, expected) in examples {
            let example = child.appending(path: name)
            try manager.createDirectory(at: example.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: example)
            model.refreshBrowser()
            _ = try await displayedSize()
            precondition(model.entries[0].indicator == expected)
            model.browse(parent)
            _ = try await displayedSize()
            precondition(model.entries[0].indicator == expected)
            model.browse(root)
            _ = try await displayedSize()
        }
        let file = root.appending(path: "Alpha")
        try Data().write(to: file)
        try manager.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1000)], ofItemAtPath: file.path)
        model.browse(root)
        for _ in 0..<500 where model.loadingDirectory {
            try await Task.sleep(for: .milliseconds(10))
        }
        let ids = Set(model.entries.map(\.id))
        precondition(ids.count == 2)
        model.sizeFilter = .zero
        precondition(model.entries.map(\.url.path) == [file.path])
        model.toggle(model.entries[0])
        model.sizeFilter = .nonzero
        precondition(model.entries.count == 1 && model.entries[0].size > 0 && model.selectedIDs.isEmpty)
        model.sizeFilter = .all
        precondition(Set(model.entries.map(\.id)) == ids)
        for order in AppModel.BrowserSort.allCases {
            model.browserSort = order
            let first = [.name, .smallest, .oldest, .reverseType].contains(order) ? "Alpha" : "parent"
            precondition(model.entries.first?.url.lastPathComponent == first)
            precondition(Set(model.entries.map(\.id)) == ids && !model.loadingDirectory)
        }
        for name in [".hidden.TXT", "visible.txt", ".DS_Store", ".diffusionbee"] {
            try Data().write(to: root.appending(path: name))
        }
        model.browse(root)
        for _ in 0..<500 where model.loadingDirectory {
            try await Task.sleep(for: .milliseconds(10))
        }
        model.fileType = ".txt"
        precondition(model.entries.count == 2)
        model.inspectedIDs = Set(model.entries.map(\.id))
        precondition(model.showingInspector && model.selectedIDs.isEmpty)
        precondition(model.entries.shared(\.fileType) == ".txt")
        precondition(model.entries.shared(\.owner) == NSUserName())
        model.toggle(model.entries.first { $0.hidden }!)
        precondition(model.selectedIDs.count == 1 && model.inspectedIDs == model.selectedIDs)
        precondition(model.availableOwners == [NSUserName()])
        model.ownerFilter = "nonexistent-owner"
        precondition(model.entries.isEmpty && model.selectedIDs.isEmpty)
        precondition(model.inspectedIDs.isEmpty && !model.showingInspector)
        model.ownerFilter = NSUserName()
        precondition(model.entries.count == 2)
        model.toggle(model.entries.first { $0.hidden }!)
        model.showHidden = false
        precondition(model.entries.count == 1 && model.selectedIDs.isEmpty)
        model.fileType = ""
        model.showHidden = true
        model.showSystem = false
        precondition(model.entries.count == 5)
        model.showLocked = false
        precondition(model.entries.allSatisfy(\.selectable) && !model.loadingDirectory)
        precondition(model.entries.shared(\.fileType) == nil)
        let guide = FileGuide(apps: [".pgpass": "test", ".other": "sample"], licence: "")
        precondition(guide.lookup(home.appending(path: ".pgpass"), folder: true) == nil)
        precondition(guide.lookup(home.appending(path: ".pgpass"), folder: false)?.indicator == .critical)
        precondition(guide.lookup(home.appending(path: ".other"), folder: false)?.indicator == .unknown)
        precondition(guide.lookup(root.appending(path: ".pgpass"), folder: false) == nil)
        precondition(guide.lookup(root.appending(path: "data.sqlite"), folder: false)?.indicator == .personal)
        let scanner = StorageScanner()
        let ssh = root.appending(path: ".ssh")
        try manager.createDirectory(at: ssh, withIntermediateDirectories: true)
        let rows = try scanner.contents(of: root, home: root)
        precondition(rows.first { $0.url.path == ssh.path }?.selectable == false)
        for path in FileGuide.cachePaths {
            let cache = root.appending(path: path)
            let nested = cache.appending(path: ".hidden")
            try manager.createDirectory(at: nested, withIntermediateDirectories: true)
            try Data("personal".utf8).write(to: nested.appending(path: "notes.pdf"))
            let dashboard = scanner.cacheCandidates(home: root, minimumSize: 0)
            precondition(dashboard.first { $0.url.path == cache.path }?.risk == .review)
            let before = try scanner.contents(of: cache.deletingLastPathComponent(), home: root)
                .first { $0.url.path == cache.path }!
            var measured = before
            measured.apply(try FolderSizes.inspect(cache))
            precondition(measured.risk == .review && measured.indicator == .personal && measured.selectable)
            try manager.createDirectory(at: nested.appending(path: "Test.app/Contents"), withIntermediateDirectories: true)
            for permanent in [false, true] {
                do {
                    try measured.remove(permanently: permanent)
                    fatalError("Removed a newly protected descendant")
                } catch { precondition(manager.fileExists(atPath: cache.path)) }
            }
            measured.apply(try FolderSizes.inspect(cache))
            precondition(measured.risk == .protected && !measured.selectable)
        }
        let caches = scanner.cacheCandidates(home: root, minimumSize: 0)
        precondition(caches.count == 3 && caches.allSatisfy { !$0.selectable })
        let samples: [(String, Data, String?)] = [
            ("README", Data("Hello 🌍".utf8), "Hello 🌍"),
            ("settings.ini", "a = 1".data(using: .utf16)!, "a = 1"),
            ("binary.txt", Data([65, 0, 66]), nil),
            ("invalid.txt", Data([0x80, 0xff]), nil),
            (".env.local", Data("TOKEN=value".utf8), nil),
            (".pgpass", Data("private".utf8), nil),
            ("large.txt", Data((String(repeating: "a", count: 4095) + "🌍").utf8),
             String(repeating: "a", count: 4095) + "\n…")
        ]
        for (name, data, _) in samples { try data.write(to: root.appending(path: name)) }
        let files = try scanner.contents(of: root, home: root)
        for (name, _, expected) in samples {
            let item = files.first { $0.url.lastPathComponent == name }!
            let preview = await item.textPreview()
            precondition(preview == expected, "Unexpected preview for \(name)")
        }
        let original = files.first { $0.url.lastPathComponent == "README" }!
        try manager.moveItem(at: original.url, to: root.appending(path: "old"))
        try Data("replacement".utf8).write(to: original.url)
        let stale = await original.textPreview()
        precondition(stale == nil)
        print("Browser cache, filtering, sorting and preview checks passed")
    }
}
