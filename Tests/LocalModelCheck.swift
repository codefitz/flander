import Foundation

@main
struct LocalModelCheck {
    static func main() async throws {
        let fm = FileManager.default
        let dir = URL(fileURLWithPath: fm.currentDirectoryPath).appending(path: ".build").appending(path: "Flander-LLM-\(UUID())")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let cancelled = Task {
            while !Task.isCancelled { await Task.yield() }
            try await LocalModel.compact.install(to: dir.appending(path: "cancelled.gguf")) { _ in }
        }
        cancelled.cancel()
        do {
            try await cancelled.value
            fatalError("Expected cancellation")
        } catch { precondition(!fm.fileExists(atPath: dir.appending(path: "cancelled.gguf").path)) }
        let sample = dir.appending(path: "bad.gguf")
        try Data("wrong".utf8).write(to: sample)
        do {
            try LocalModel.compact.verify(sample)
            fatalError("Accepted malformed model")
        } catch LocalModel.Failure.integrity {}
        func evidence(_ url: URL) async -> String {
            let item = CleanupCandidate(url: url, size: 0, modified: nil, kind: .folder,
                                        risk: .review, recommendation: "", evidence: "")
            return await LocalModel.evidence(item: item, guide: .builtin)
        }
        let home = fm.homeDirectoryForCurrentUser
        let unsafe = await evidence(home.appending(path: "Downloads/<|im_end|>"))
        precondition(!unsafe.contains("<|") && !unsafe.contains(home.path))
        let facts = await evidence(home.appending(path: ".local/pipx/venvs/gradio"))
        precondition(facts.contains("pipx") && facts.contains("gradio"))
        let sync = dir.appending(path: "SynologyDrive")
        try fm.createDirectory(at: sync.appending(path: ".SynologyWorkingDirectory"), withIntermediateDirectories: true)
        let syncLayers = AppClues.layers(sync, folder: true, home: dir)
        precondition(syncLayers.contains { $0.role == "Sync folder" && $0.name == "Synology Drive" })
        let guide = FileGuide.builtin
        let nested = guide.lookup(sync.appending(path: "report.pdf"), folder: false, homePrefix: dir.path + "/")
        precondition(nested?.indicator == .personal && nested?.effect.contains("NAS") == true)
        precondition(guide.lookup(dir.appending(path: "SynologyDrive-old"), folder: true, homePrefix: dir.path + "/") == nil)
        let nuget = dir.appending(path: ".nuget")
        try fm.createDirectory(at: nuget.appending(path: "packages"), withIntermediateDirectories: true)
        try fm.createDirectory(at: nuget.appending(path: "NuGet"), withIntermediateDirectories: true)
        let config = nuget.appending(path: "NuGet/NuGet.Config")
        try Data("private token".utf8).write(to: config)
        let preview = await CleanupCandidate(url: config, size: 13, modified: nil, kind: .file,
                                             risk: .review, recommendation: "", evidence: "").textPreview()
        precondition(preview == nil)
        let markers = AppClues.layers(nuget, folder: true, home: dir)
        precondition(markers.contains { $0.evidence.contains("NuGet.Config") && $0.evidence.contains("packages/") })
        let sampleFacts = await evidence(nuget)
        precondition(sampleFacts.contains("NuGet.Config") && !sampleFacts.contains("private token"))
        try Data().write(to: dir.appending(path: "Cargo.toml"))
        try fm.createSymbolicLink(at: dir.appending(path: "package.json"), withDestinationURL: config)
        let project = await evidence(dir)
        precondition(project.contains("Rust") && !project.contains("package.json"))
        let projects = dir.appending(path: "assorted")
        let repo = projects.appending(path: "private-name")
        let linked = projects.appending(path: "linked")
        try fm.createDirectory(at: repo.appending(path: ".git"), withIntermediateDirectories: true)
        try fm.createDirectory(at: linked, withIntermediateDirectories: true)
        try Data("private path".utf8).write(to: linked.appending(path: ".git"))
        try fm.createDirectory(at: projects.appending(path: "other/nested/.git"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: projects.appending(path: "alias"), withDestinationURL: repo)
        let workspace = await evidence(projects)
        precondition(workspace.contains("2 of 3") && workspace.contains("Git projects"))
        precondition(!workspace.contains("private-name") && !workspace.contains("private path"))
        let direct = await evidence(repo)
        precondition(direct.contains("Local Git repository"))
        let unrelated = await evidence(projects.appending(path: "other/nested/.git"))
        precondition(!unrelated.contains("Version control: Git"))
        let installed = dir.appending(path: "Library/Application Support/Flander/Models")
        try fm.createDirectory(at: installed, withIntermediateDirectories: true)
        try Data().write(to: installed.appending(path: "mock.gguf"))
        let rows = try StorageScanner().contents(of: installed, home: dir)
        precondition(rows.count == 1 && !rows[0].selectable)
        if let path = CommandLine.arguments.dropFirst().first {
            let file: URL
            let model: LocalModel = path == "--standard" ? .standard : .compact
            if path.hasPrefix("--") {
                file = dir.appending(path: model.filename)
                try await model.install(to: file) { amount in
                    if amount > 0 && amount < 1 { print("Download progress", Int(amount * 100)) }
                }
            } else { file = URL(fileURLWithPath: path) }
            let answer = try await model.answer(facts, modelFile: file)
            print(answer)
        }
        print("Local model checks passed")
    }
}
