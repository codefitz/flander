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
        model.toggle(model.entries.first { $0.hidden }!)
        precondition(model.selectedIDs.count == 1)
        precondition(model.availableOwners == [NSUserName()])
        model.ownerFilter = "nonexistent-owner"
        precondition(model.entries.isEmpty && model.selectedIDs.isEmpty)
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
        print("Browser cache, filtering and sorting checks passed")
    }
}
