import AppKit
import CoreServices
import PDFKit
import ImageIO

enum AppClues {
    // Absence from these locations is weak evidence. Libraries can be bundled
    // with unrelated apps, so avoid inferring removal from a missing CLI.
    static func installation(_ app: String, home: URL, exists: (String) -> Bool) -> String? {
        let bundles: [String]
        let commands: [String]
        switch app {
        case "X2Go":
            bundles = ["x2goclient", "X2Go Client", "X2GoClient", "X2Go"]
            commands = ["x2goclient"]
        case "Ghostty": bundles = ["Ghostty"]; commands = ["ghostty"]
        case "Atuin": bundles = ["Atuin", "Atuin Desktop"]; commands = ["atuin"]
        case "LM Studio": bundles = ["LM Studio"]; commands = ["lms"]
        case "Hermes": bundles = ["Hermes"]; commands = ["hermes", "hermes-agent"]
        case "Nod": bundles = ["Nod"]; commands = ["nod"]
        default: return nil
        }
        for base in ["/Applications", home.path + "/Applications"] {
            for name in bundles {
                let path = base + "/" + name + ".app"
                if exists(path) { return "App found at " + path }
            }
        }
        for base in ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", home.path + "/.local/bin",
                     home.path + "/.atuin/bin", home.path + "/.lmstudio/bin", home.path + "/bin"] {
            for name in commands {
                let path = base + "/" + name
                if exists(path) { return "Command found at " + path }
            }
        }
        return "Possible leftover · No " + app + " app or command found in common locations. A custom install or disconnected drive is possible. Keep any settings you may need again."
    }

    static func inspect(_ item: CleanupCandidate) -> [String] {
        let url = item.url
        guard item.kind == .file, item.indicator != .critical else { return ["Inspection unavailable."] }
        var results: [String] = []
        if let app = NSWorkspace.shared.urlForApplication(toOpen: url) {
            results.append("Default viewer or editor: " + app.deletingPathExtension().lastPathComponent)
        }
        let ext = url.pathExtension.lowercased()
        guard ["pdf", "jpeg", "jpg", "tif", "tiff", "png", "heic"].contains(ext) else {
            return results + ["Embedded metadata unsupported for this type."]
        }
        let limit = 32 * 1024 * 1024
        var info = stat()
        func eligible() -> Bool {
            info.st_mode & S_IFMT == S_IFREG && info.st_flags & UInt32(SF_DATALESS) == 0
                && info.st_size <= limit && info.st_ino == item.fileID
                && UInt64(UInt32(bitPattern: info.st_dev)) == item.device
        }
        let skip = results + ["Skipped unavailable, changed or oversized file (32 MB limit)."]
        guard lstat(url.path, &info) == 0, eligible() else { return skip }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { return skip }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        guard fstat(fd, &info) == 0, eligible(), !Task.isCancelled,
              let data = try? file.read(upToCount: limit + 1), data.count <= limit else { return skip }
        var tags: [String] = []
        func add(_ label: String, _ value: Any?) {
            if let text = value as? String, !text.isEmpty {
                tags.append(label + String(text.prefix(160)).components(separatedBy: .newlines).joined(separator: " "))
            }
        }
        if ext == "pdf" {
            guard let pdf = PDFDocument(data: data), !pdf.isEncrypted else {
                return results + ["Unreadable or encrypted PDF."]
            }
            add("PDF creator: ", pdf.documentAttributes?[PDFDocumentAttribute.creatorAttribute])
            add("PDF producer: ", pdf.documentAttributes?[PDFDocumentAttribute.producerAttribute])
        } else if let image = CGImageSourceCreateWithData(data as CFData, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [String: Any] {
            let tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
            add("Image software: ", tiff?[kCGImagePropertyTIFFSoftware as String])
            let png = props[kCGImagePropertyPNGDictionary as String] as? [String: Any]
            add("PNG software: ", png?["Software"])
        }
        return results + (tags.isEmpty ? ["No embedded software tags found."] : tags)
    }

    struct Layer: Sendable {
        let role: String
        let name: String
        let evidence: String
        var finding: FileGuide.Finding?
    }

    private static func commandPath(_ name: String, home: URL) -> String? {
        for base in ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", home.path + "/.local/bin", home.path + "/bin",
                     "/usr/local/share/dotnet", "/Library/Frameworks/Mono.framework/Versions/Current/Commands"] {
            let path = base + "/" + name
            var directory: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &directory), !directory.boolValue,
               FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    // Check only known marker paths. Symbolic links can lead outside the prefix.
    private static func marker(_ root: URL, _ path: String, directory: Bool = false) -> Bool {
        let fd = open(root.appending(path: path).path, O_EVTONLY | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        return fstat(fd, &info) == 0 && info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG)
    }

    // A workspace may contain many checkouts without being a checkout itself.
    // Keep only aggregate observations. Never read .git files or remote settings.
    private static func gitLayer(_ folder: URL) -> Layer? {
        func hasMarker(_ url: URL) -> Bool {
            marker(url, ".git", directory: true) || marker(url, ".git")
        }
        let purpose: String
        let evidence: String
        if hasMarker(folder) {
            purpose = "Local Git repository or linked working tree"
            evidence = "This folder contains a .git marker."
        } else {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isVolumeKey]
            guard folder.resolvingSymlinksInPath().path == folder.path,
                  let entries = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys),
                    options: [.skipsSubdirectoryDescendants]) else { return nil }
            var checked = 0
            var matches = 0
            for case let child as URL in entries.prefix(200) {
                if Task.isCancelled { return nil }
                guard let info = try? child.resourceValues(forKeys: keys), info.isDirectory == true,
                      info.isSymbolicLink == false, info.isVolume == false else { continue }
                checked += 1
                if hasMarker(child) { matches += 1 }
            }
            guard matches > 0 else { return nil }
            purpose = matches == 1 ? "Contains a local Git project" : "Workspace containing multiple local Git projects"
            evidence = "Found .git markers in \(matches) of \(checked) immediate subfolders checked."
        }
        let finding = FileGuide.Finding(purpose: purpose + ". The folder name cannot confirm where projects are hosted or backed up.",
            effect: "You could lose uncommitted changes, untracked files and commits that have never been pushed.",
            source: evidence, folder: true, indicator: .unknown)
        return Layer(role: "Version control", name: "Git", evidence: evidence, finding: finding)
    }

    static func layers(_ url: URL, folder: Bool, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [Layer] {
        var result = environmentLayers(url, folder: folder, home: home)
        guard !Task.isCancelled else { return result }
        let synology = home.appending(path: "SynologyDrive")
        let syncRoot = url.path.hasPrefix(synology.path + "/") ? synology : url
        if (folder || syncRoot != url) && marker(syncRoot, ".SynologyWorkingDirectory", directory: true) {
            result.append(Layer(role: "Sync folder", name: "Synology Drive",
                                evidence: "Found .SynologyWorkingDirectory. Sync status, direction and backup coverage are unknown."))
            let locations = [URL(fileURLWithPath: "/Applications/Synology Drive Client.app"),
                             home.appending(path: "Applications/Synology Drive Client.app"),
                             NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.synology.CloudStation")]
            if let app = locations.compactMap({ $0 }).first(where: { Bundle(url: $0)?.bundleIdentifier == "com.synology.CloudStation" }) {
                result.append(Layer(role: "Installed client", name: app.deletingPathExtension().lastPathComponent,
                                    evidence: app.path))
            }
        }
        guard folder else { return result }
        if let git = gitLayer(url) { result.append(git) }
        // Other signatures use fixed names only.
        var nuget = ["NuGet/NuGet.Config", "NuGet.Config", "packages.config"].filter { marker(url, $0) }
        if url.path == home.appending(path: ".nuget").path && marker(url, "packages", directory: true) {
            nuget.append("packages/")
        }
        if !nuget.isEmpty {
            result.append(Layer(role: "Folder markers", name: "NuGet (.NET package manager)",
                                evidence: "Found " + nuget.joined(separator: ", ")))
            let commands = ["dotnet", "nuget"].compactMap { commandPath($0, home: home) }
            if !commands.isEmpty {
                result.append(Layer(role: "Installed commands", name: commands.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", "),
                                    evidence: commands.joined(separator: " · ")))
            }
        }
        let signatures: [(String, [String])] = [
            ("Python", ["pyproject.toml", "pyvenv.cfg", "requirements.txt", "setup.py", "Pipfile"]),
            ("pipx", ["pipx_metadata.json"]),
            ("uv", ["uv.lock", "uv-receipt.toml"]),
            ("JavaScript", ["package.json", "package-lock.json", "yarn.lock", "pnpm-lock.yaml"]),
            ("Rust", ["Cargo.toml", "Cargo.lock"]),
            ("Ruby", ["Gemfile", "Gemfile.lock"]),
            ("Go", ["go.mod", "go.sum"]),
            ("Swift", ["Package.swift", "Package.resolved"]),
            ("Gradle", ["build.gradle", "build.gradle.kts", "gradlew"]),
            ("Maven", ["pom.xml"]),
            ("PHP Composer", ["composer.json", "composer.lock"]),
            ("Docker", ["Dockerfile", "docker-compose.yml", "compose.yaml"])
        ]
        for (name, files) in signatures {
            let matches = files.filter { marker(url, $0) }
            if !matches.isEmpty {
                result.append(Layer(role: "Folder markers", name: name, evidence: "Found " + matches.joined(separator: ", ")))
            }
        }
        return result
    }

    private static func environmentLayers(_ url: URL, folder: Bool, home: URL) -> [Layer] {
        let base = home.path + "/"
        guard url.path.hasPrefix(base) else { return [] }
        let relative = String(url.path.dropFirst(base.count))
        if let tools = FileGuide.PythonTools(relative, folder: folder) {
            let command = commandPath(tools.manager, home: home)
            var layers = [Layer(role: "Python tool manager", name: tools.manager,
                                evidence: command.map { "Command found at " + $0 } ?? "~/" + tools.root)]
            let receipt = tools.manager == "pipx" ? "pipx_metadata.json" : "uv-receipt.toml"
            let environments = tools.root + "/" + tools.environments
            if folder && (relative == tools.root || relative == environments),
               Self.marker(home, environments, directory: true) {
                let container = home.appending(path: environments)
                let children = (try? FileManager.default.contentsOfDirectory(atPath: container.path)) ?? []
                let confirmed = children.sorted().prefix(200).filter {
                    Self.marker(container, $0 + "/" + receipt) && Self.marker(container, $0 + "/pyvenv.cfg")
                }
                if !confirmed.isEmpty {
                    let names = confirmed.prefix(12).joined(separator: ", ")
                    layers.append(Layer(role: "Detected Python environments", name: names,
                                        evidence: "Found pyvenv.cfg and " + receipt + " in each listed environment."))
                }
            }
            if let tool = tools.tool {
                let directory = environments + "/" + tool
                let markers = ["pyvenv.cfg", receipt].filter { Self.marker(home.appending(path: directory), $0) }
                layers.append(Layer(role: "Python environment", name: tool,
                                    evidence: markers.isEmpty ? "~/" + directory : markers.joined(separator: " · ")))
                if let package = tools.package {
                    layers.append(Layer(role: "Package directory", name: package, evidence: "Inside site-packages"))
                }
            }
            return layers
        }
        guard let prefix = FileGuide.WinePrefix(relative, folder: folder) else {
            guard FileGuide.Storage.match(relative, folder: folder) == nil else { return [] }
            let roots = [".local/share/", ".local/state/", ".config/", ".cache/", ".local/"]
            guard let root = roots.first(where: { relative.hasPrefix($0) }) else { return [] }
            let parts = relative.dropFirst(root.count).split(separator: "/")
            guard let first = parts.first, folder || parts.count > 1,
                  first.wholeMatch(of: /[a-zA-Z0-9][a-zA-Z0-9_.+-]{1,63}/) != nil,
                  !["bin", "lib", "share", "state", "man", "tmp", "logs"].contains(first),
                  let path = commandPath(String(first), home: home) else { return [] }
            return [Layer(role: "Possible command association", name: String(first),
                          evidence: "Folder name matches " + path + ". Ownership unconfirmed.")]
        }
        let root = home.appending(path: prefix.root)
        func marker(_ path: String, directory: Bool = false) -> Bool {
            Self.marker(root, path, directory: directory)
        }
        var result: [Layer] = []
        if prefix.host != "Wine" {
            let config = prefix.host == "PlayOnMac" && marker("playonlinux.cfg") ? " · playonlinux.cfg" : ""
            result.append(Layer(role: "Environment manager", name: prefix.host, evidence: "~/" + prefix.root + config))
        }
        var markers = ["system.reg", "user.reg", "userdef.reg"].filter { marker($0) }
        if marker("drive_c", directory: true) { markers.insert("drive_c", at: 0) }
        result.append(Layer(role: "Windows compatibility layer", name: "Wine",
                            evidence: markers.isEmpty ? "Inferred from the prefix path" : markers.joined(separator: " · ")))

        var clickToRun = false
        var programs = Set<String>()
        for parent in ["drive_c/Program Files", "drive_c/Program Files (x86)"] {
            if marker(parent + "/Common Files/Microsoft Shared/ClickToRun/OfficeClickToRun.exe") {
                clickToRun = true
            }
            for subdir in ["root/Office16", "Office16", "Office15", "Office14", "Office12"] {
                for (exe, app) in [("WINWORD.EXE", "Word"), ("EXCEL.EXE", "Excel"), ("POWERPNT.EXE", "PowerPoint")] {
                    if marker(parent + "/Microsoft Office/" + subdir + "/" + exe) { programs.insert(app) }
                }
            }
        }
        var evidence: [String] = []
        if let hint = prefix.officeHint { evidence.append("Prefix name suggests " + hint + ".") }
        if clickToRun { evidence.append("Found OfficeClickToRun.exe.") }
        if !programs.isEmpty {
            evidence.append("Found executable files for " + programs.sorted().joined(separator: ", ") + ".")
        } else if clickToRun {
            evidence.append("Setup components alone cannot confirm a working installation.")
        }
        if !evidence.isEmpty {
            let name = clickToRun || !programs.isEmpty ? "Microsoft Office" : "Possible Microsoft Office"
            result.append(Layer(role: "Windows application", name: name, evidence: evidence.joined(separator: " ")))
        }
        return result
    }

    static func lookup(_ url: URL, folder: Bool? = nil) -> [String] {
        var clues: [String] = []
        if let item = MDItemCreateWithURL(nil, url as CFURL),
           let creator = MDItemCopyAttribute(item, kMDItemCreator) as? String, !creator.isEmpty {
            clues.append("Document creator reported by Spotlight: " + creator)
        }
        if let properties = try? url.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties {
            let name = properties[kLSQuarantineAgentNameKey as String] as? String
            let id = properties[kLSQuarantineAgentBundleIdentifierKey as String] as? String
            let agent = [name, id].compactMap { $0 }.joined(separator: " · ")
            if !agent.isEmpty { clues.append("Quarantine agent: " + agent) }
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        if url.path.hasPrefix(home.path + "/") {
            let relative = String(url.path.dropFirst(home.path.count + 1))
            let directory = folder ?? ((try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true)
            if let match = FileGuide.Storage.match(relative, folder: directory) {
                clues.append("Known storage path for " + match.app + " (~/" + match.root + ")")
                if let status = installation(match.app, home: home, exists: { path in
                    if path.hasSuffix(".app") { return Bundle(path: path)?.executableURL != nil }
                    return FileManager.default.isExecutableFile(atPath: path)
                }) {
                    clues.append(status)
                }
            }
        }
        let library = home.appending(path: "Library").pathComponents
        let parts = url.pathComponents
        guard parts.starts(with: library), parts.count >= library.count + 2 else { return clues }
        let category = parts[library.count]
        let component = parts[library.count + 1]
        if category == "Group Containers" {
            clues.append("Shared container: " + component)
        } else if ["Containers", "Application Support", "Caches", "Preferences"].contains(category) {
            let id = category == "Preferences" && component.hasSuffix(".plist")
                ? String(component.dropLast(6)) : component
            if id.contains("."), let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
               Bundle(url: app)?.bundleIdentifier == id {
                clues.append("Path matches " + app.deletingPathExtension().lastPathComponent + " (" + id + "). Creation unconfirmed.")
            }
        }
        return clues
    }
}
