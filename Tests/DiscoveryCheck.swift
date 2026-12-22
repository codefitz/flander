import Foundation
import CoreGraphics
import ImageIO

@main
struct DiscoveryCheck {
    @MainActor static func main() async throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: fm.currentDirectoryPath).appending(path: ".build/watch-\(UUID())")
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        func inspect(_ url: URL) -> [String] {
            AppClues.inspect(CleanupCandidate(url: url, size: 0, modified: nil, kind: .file, risk: .review,
                                             recommendation: "", evidence: ""))
        }
        let pdf = root.appending(path: "export.pdf")
        let context = CGContext(pdf as CFURL, mediaBox: nil, [kCGPDFContextCreator: "Example Editor"] as CFDictionary)!
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        let fields = inspect(pdf)
        print(fields)
        precondition(fields.contains("PDF creator: Example Editor"))
        precondition(fields.contains { $0.hasPrefix("PDF producer: ") })
        let tiff = root.appending(path: "export.tiff")
        let image = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let out = CGImageDestinationCreateWithURL(tiff as CFURL, "public.tiff" as CFString, 1, nil)!
        CGImageDestinationAddImage(out, image.makeImage()!, [kCGImagePropertyTIFFDictionary:
            [kCGImagePropertyTIFFSoftware: "Example Camera"]] as CFDictionary)
        precondition(CGImageDestinationFinalize(out))
        precondition(inspect(tiff).contains("Image software: Example Camera"))
        let known = fm.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Code")
        precondition(AppClues.lookup(known, folder: true).contains { $0.contains("Visual Studio Code") })
        precondition(!AppClues.lookup(known.appendingPathExtension("old"), folder: true).contains { $0.contains("Visual Studio Code") })
        let home = fm.homeDirectoryForCurrentUser
        func finding(_ path: String, folder: Bool = false) -> FileGuide.Finding? {
            FileGuide.builtin.lookup(home.appending(path: path), folder: folder)
        }
        for (path, name) in [(".nod-desktop", "Nod"), (".cache/lm-studio", "LM Studio"),
                             (".cache/torch", "PyTorch"), (".cache/huggingface", "Hugging Face"),
                             (".config/ghostty", "Ghostty"), (".hermes", "Hermes"),
                             (".config/atuin", "Atuin"), (".x2go", "X2Go")] {
            precondition(finding(path, folder: true)?.purpose.contains(name) == true)
            precondition(finding(path + "/plugins/nested/task.py")?.purpose.contains(name) == true)
            precondition(finding(path + "/config.toml")?.indicator == .settings)
            precondition(finding(path + ".old/task.py") == nil)
            precondition(finding("Downloads/" + path + "/task.py") == nil)
        }
        precondition(finding(".x2goclient/sessions")?.purpose.contains("profiles") == true)
        precondition(finding(".cache/huggingface/token")?.indicator == .critical)
        precondition(finding(".local/share/atuin/history.db")?.indicator == .personal)
        precondition(finding(".hermes/.DS_Store")?.indicator == .reproducible)
        precondition(finding(".nod-studio/example.py") == nil)
        precondition(AppClues.installation("X2Go", home: home) { _ in false }?.contains("Possible leftover") == true)
        precondition(AppClues.installation("X2Go", home: home) { $0 == "/opt/homebrew/bin/x2goclient" }?.contains("Command found") == true)
        precondition(AppClues.installation("PyTorch", home: home) { _ in false } == nil)
        let prefix = root.appending(path: "Library/PlayOnMac/wineprefix/Office2016")
        let drive = prefix.appending(path: "drive_c")
        func layers() -> [AppClues.Layer] { AppClues.layers(drive, folder: true, home: root) }
        try fm.createDirectory(at: drive, withIntermediateDirectories: true)
        precondition(layers().map(\.name) == ["PlayOnMac", "Wine", "Possible Microsoft Office"])
        try Data().write(to: prefix.appending(path: "system.reg"))
        let setup = drive.appending(path: "Program Files/Common Files/Microsoft Shared/ClickToRun")
        try fm.createDirectory(at: setup, withIntermediateDirectories: true)
        try Data().write(to: setup.appending(path: "OfficeClickToRun.exe"))
        precondition(layers().map(\.name) == ["PlayOnMac", "Wine", "Microsoft Office"])
        precondition(layers()[1].evidence.contains("system.reg"))
        precondition(layers()[2].evidence.contains("cannot confirm"))
        let office = drive.appending(path: "Program Files (x86)/Microsoft Office/root/Office16")
        try fm.createDirectory(at: office, withIntermediateDirectories: true)
        try Data().write(to: office.appending(path: "WINWORD.EXE"))
        precondition(layers()[2].evidence.contains("Word"))
        precondition(finding("Library/PlayOnMac/wineprefix/Office2016/drive_c", folder: true)?.purpose.contains("Virtual Windows") == true)
        precondition(finding(".wine/drive_c/users/sample.docx")?.indicator == .personal)
        precondition(finding("Downloads/wineprefix/Office2016/drive_c", folder: true) == nil)
        precondition(AppClues.layers(root.appending(path: ".wine/drive_c"), folder: true, home: root).map(\.name) == ["Wine"])
        let pipx = root.appending(path: ".local/pipx")
        let env = pipx.appending(path: "venvs/gradio")
        try fm.createDirectory(at: env, withIntermediateDirectories: true)
        let receipt = env.appending(path: "pipx_metadata.json")
        try Data("private".utf8).write(to: receipt)
        try Data().write(to: env.appending(path: "pyvenv.cfg"))
        let preview = await CleanupCandidate(url: receipt, size: 7, modified: nil, kind: .file,
                                             risk: .review, recommendation: "", evidence: "").textPreview()
        precondition(preview == nil)
        precondition(AppClues.layers(pipx, folder: true, home: root).map(\.name) == ["pipx", "gradio"])
        let module = env.appending(path: "lib/python3.12/site-packages/httpx/client.py")
        precondition(AppClues.layers(module, folder: false, home: root).map(\.name) == ["pipx", "gradio", "httpx"])
        precondition(finding(".local/pipx", folder: true)?.purpose.contains("pipx") == true)
        precondition(finding(".local/pipx/venvs/gradio/data.db")?.indicator == .personal)
        precondition(finding(".local/share/uv/tools/browser-use/pyvenv.cfg")?.purpose.contains("browser-use") == true)
        precondition(finding(".local/pipx-old/venvs/test/mod.py") == nil)
        precondition(finding("Downloads/.local/pipx", folder: true) == nil)
        let bin = root.appending(path: ".local/bin")
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        let tool = bin.appending(path: "test-cli")
        try Data().write(to: tool)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let unknown = root.appending(path: ".config/test-cli/settings.ini")
        precondition(AppClues.layers(unknown, folder: false, home: root).first?.name == "test-cli")
        print("Metadata and storage path checks passed")
        if CommandLine.arguments.contains("--metadata-only") { return }
        let watch = FolderWatch.shared
        watch.start(root, seconds: 5)
        guard watch.active else { fatalError(watch.warning ?? "Unavailable") }
        let file = root.appending(path: "sample.txt")
        try Data("hello".utf8).write(to: file)
        let handle = try FileHandle(forReadingFrom: file)
        try await Task.sleep(for: .seconds(4))
        try handle.close()
        precondition(watch.events.contains { $0.path == file.path && $0.observation.contains("Discovery") })
        try await Task.sleep(for: .seconds(2))
        precondition(!watch.active)
        watch.start(root, seconds: nil)
        precondition(watch.active && watch.end == nil)
        watch.stop()
        try Data("later".utf8).write(to: file)
        try await Task.sleep(for: .seconds(1))
        precondition(!watch.active && watch.events.isEmpty)
        print("Discovery checks passed")
    }
}
