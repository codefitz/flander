import Foundation

@main
struct TrashCheck {
    static func main() throws {
        let manager = FileManager.default
        let folder = URL(fileURLWithPath: manager.currentDirectoryPath).appending(path: ".build")
            .appending(path: "Flander-test-\(UUID())")
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        let file = folder.appending(path: "test.zip")
        try Data("test".utf8).write(to: file)
        func candidate(_ url: URL, _ kind: CandidateKind) throws -> CleanupCandidate {
            let url = URL(fileURLWithPath: url.path)
            let date = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return CleanupCandidate(url: url, size: 4, modified: date, kind: kind,
                                    risk: .review, recommendation: "", evidence: "")
        }
        let stale = try candidate(file, .installer)
        try manager.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1600000000)], ofItemAtPath: file.path)
        for blocked in [stale, try candidate(file, .managedModel), try candidate(file, .virtualMachine)] {
            for permanent in [false, true] {
                do {
                    try blocked.remove(permanently: permanent)
                    fatalError("Moved blocked item")
                } catch {
                    precondition(manager.fileExists(atPath: file.path))
                }
            }
        }
        let scanner = StorageScanner()
        let nested = folder.appending(path: "nested")
        let protected = folder.appending(path: ".diffusionbee")
        try manager.createDirectory(at: nested, withIntermediateDirectories: false)
        try manager.createDirectory(at: protected, withIntermediateDirectories: false)
        try Data(repeating: 42, count: 8192).write(to: nested.appending(path: ".hidden"))
        try manager.createSymbolicLink(at: nested.appending(path: "link"), withDestinationURL: file)
        let rows = try scanner.contents(of: folder, home: folder)
        precondition(rows.count == 3)
        precondition(rows.first { $0.url.path == protected.path }?.selectable == false)
        let children = try scanner.contents(of: nested, home: folder)
        precondition(children.count == 1 && children[0].url.lastPathComponent == ".hidden")
        precondition(scanner.allocatedSize(of: nested, options: []) == children[0].size)
        var measured = rows.first { $0.url.path == nested.path }!
        measured.apply(try FolderSizes.inspect(nested))
        try measured.remove(permanently: true)
        precondition(!manager.fileExists(atPath: nested.path) && manager.fileExists(atPath: file.path))
        try rows.first { $0.url.path == file.path }!.remove(permanently: true)
        precondition(!manager.fileExists(atPath: file.path))
        try Data("trash".utf8).write(to: file)
        try candidate(file, .installer).remove(permanently: false)
        precondition(!manager.fileExists(atPath: file.path))
        let deep = protected.appending(path: "document")
        try Data("old".utf8).write(to: deep)
        var reviewed = try candidate(folder, .cache)
        reviewed.apply(try FolderSizes.inspect(folder))
        precondition(reviewed.selectable)
        try Data("new".utf8).write(to: deep, options: .atomic)
        for permanent in [false, true] {
            do {
                try reviewed.remove(permanently: permanent)
                fatalError("Removed a folder with a replaced descendant")
            } catch {
                let contents = try Data(contentsOf: deep)
                precondition(contents == Data("new".utf8))
            }
        }
        reviewed.apply(try FolderSizes.inspect(folder))
        try reviewed.remove(permanently: false)
        precondition(!manager.fileExists(atPath: folder.path))
        print("Trash checks passed")
    }
}
