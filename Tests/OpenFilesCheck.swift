import Foundation

@main
struct OpenFilesCheck {
    static func main() async throws {
        let fm = FileManager.default
        let dir = URL(fileURLWithPath: fm.currentDirectoryPath).appending(path: ".build/usage-\(UUID())")
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let file = dir.appending(path: "open café.txt")
        try Data("hello".utf8).write(to: file)
        func item(_ url: URL, _ kind: CandidateKind) -> CleanupCandidate {
            CleanupCandidate(url: url, size: 5, modified: try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, kind: kind, risk: .review,
                             recommendation: "", evidence: "")
        }
        let child = item(file, .file)
        let parent = item(dir, .folder)
        let sibling = item(URL(fileURLWithPath: String(dir.path.dropLast())), .folder)
        let items = [child, parent, sibling]
        let handle = try FileHandle(forReadingFrom: file)
        let busy = await OpenFiles.check(items)
        precondition(busy.visibility == .observed)
        precondition(busy.names(child) != nil && busy.names(parent) != nil && busy.names(sibling) == nil)
        try handle.close()
        let closed = await OpenFiles.check(items)
        precondition(closed.visibility == .observed && closed.users.isEmpty)
        for permanent in [false, true] {
            for (review, final) in [(closed, busy), (busy, closed)] {
                do {
                    try final.remove(child, reviewed: review, permanently: permanent)
                    fatalError("Removed a busy file")
                } catch {
                    precondition(error.localizedDescription.contains("in use"))
                    precondition(fm.fileExists(atPath: file.path))
                }
            }
        }
        let timedOut = await OpenFiles.check(items, timeout: 0)
        precondition(timedOut.visibility == .unavailable)
        let output = Data("p42\0cEditor\0\nf1\0D0x1\0i42\0n\(file.path)\0\n".utf8)
        let partial = OpenFiles.parse(output, items: items, failed: true)
        precondition(partial.visibility == .partial && partial.names(parent) == "Editor")
        precondition(OpenFiles.parse(Data(), items: items, failed: true).visibility == .unavailable)
        let shared = fm.homeDirectoryForCurrentUser.appending(path: "Library/Group Containers/group.example/data")
        precondition(AppClues.lookup(shared).contains("Shared container: group.example"))
        precondition(AppClues.lookup(file).isEmpty)
        print("Open file and app clue checks passed")
    }
}
