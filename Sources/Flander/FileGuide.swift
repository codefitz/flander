import Foundation
import CryptoKit

struct FileGuide: Codable, Sendable {
    let apps: [String: String]
    let licence: String
    var homebrew: HomebrewCatalogue?

    enum Indicator: Int, Comparable, Sendable {
        case unknown, reproducible, settings, personal, critical

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

        var explanation: String {
            switch self {
            case .unknown: "Unidentified"
            case .reproducible: "Reproducible — can be recreated"
            case .settings: "Settings or history — removal may affect functionality"
            case .personal: "Personal file — may contain important information"
            case .critical: "Critical — do not delete"
            }
        }
    }

    static let syncWarning = "Deletion may sync to your NAS and other devices. Check the sync task in Synology Drive Client and verify a separate backup first."
    private static let homePrefix = FileManager.default.homeDirectoryForCurrentUser.path + "/"
    private static let personalTypes: Set<String> = [
        "doc", "docx", "docm", "odt", "pages", "rtf", "pdf", "txt", "xlsx", "xls",
        "numbers", "ppt", "pptx", "key", "jpg", "jpeg", "heic", "png", "mov", "mp4"
    ]

    struct Finding {
        let purpose: String
        let effect: String
        let source: String
        let folder: Bool
        let indicator: Indicator

        var explanation: String { purpose + "\nIf removed: " + effect }
    }

    private static let credentials: Set<String> = [
        ".cache/huggingface/token", ".cache/huggingface/stored_tokens", ".huggingface/token",
        ".hermes/.env", ".local/share/atuin/key", ".local/share/atuin/session",
        ".aws/credentials", ".pgpass", ".npmrc", ".netrc", ".git-credentials",
        ".ssh/authorized_keys", ".ssh/id_rsa", ".ssh/id_ed25519", ".ssh/id_ecdsa",
        ".kube/config", ".docker/config.json"
    ]

    static func indicator(for url: URL) -> Indicator {
        builtin.lookup(url, folder: false)?.indicator ?? .unknown
    }

    func lookup(_ url: URL, folder: Bool, homePrefix: String = FileGuide.homePrefix) -> Finding? {
        var base = localFinding(url, folder: folder, homePrefix: homePrefix)
        guard url.path.hasPrefix(homePrefix), base?.indicator != .critical else { return base }
        let relative = String(url.path.dropFirst(homePrefix.count))
        if (folder && relative == "SynologyDrive") || relative.hasPrefix("SynologyDrive/") {
            let purpose = relative == "SynologyDrive"
                ? "Synology Drive Client typically uses this local folder to sync files between this Mac and a Synology NAS."
                : "Inside a possible Synology Drive sync folder."
            base = Finding(purpose: purpose + (base.map { " " + $0.purpose } ?? ""),
                           effect: Self.syncWarning + (base.map { " " + $0.effect } ?? ""),
                           source: "Home folder path ~/SynologyDrive", folder: folder,
                           indicator: base?.indicator ?? .unknown)
        } else if let tools = PythonTools(relative, folder: folder) {
            base = tools.finding(folder: folder, base: base)
        } else if let prefix = WinePrefix(relative, folder: folder) {
            base = prefix.finding(folder: folder, base: base)
        }
        guard let homebrew, let match = homebrew.match(relative) else { return base }
        let source = "Homebrew Cask · " + match.app + " · ~/" + match.root
        if let base {
            return Finding(purpose: base.purpose, effect: base.effect, source: base.source + "\n" + source,
                           folder: folder, indicator: base.indicator)
        }
        return Finding(purpose: "Homebrew associates this path with " + match.app + ".",
                       effect: "You may lose settings or unique data. This association does not establish that the app is unused.",
                       source: source, folder: folder, indicator: .unknown)
    }

    private func localFinding(_ url: URL, folder: Bool, homePrefix: String) -> Finding? {
        func finding(_ pair: (String, String), _ indicator: Indicator, _ source: String = "Known home path") -> Finding {
            Finding(purpose: pair.0, effect: pair.1, source: source, folder: folder, indicator: indicator)
        }
        let path = url.path
        if path.hasPrefix("/System/") || (path + "/").contains(".app/Contents/") {
            return finding(("Part of macOS or an application.", "The system or app may stop working."), .critical, "System or app path")
        }
        if path.hasPrefix(homePrefix) {
            let relative = String(path.dropFirst(homePrefix.count))
            if !folder && Self.credentials.contains(relative) {
                return finding(Self.files[relative] ?? ("This file can hold access keys or sign-in details.", "You may lose access to services or servers."), .critical)
            }
            if let pair = (folder ? Self.folders : Self.files)[relative] {
                let critical = [".ssh", ".aws", ".gnupg", "Library/Keychains"].contains(relative)
                let personal = ["Library/Mail", "Pictures/Photos Library.photoslibrary", "Library/Application Support/MobileSync/Backup"].contains(relative)
                return finding(pair, critical ? .critical : personal ? .personal : .settings)
            }
            if Self.files[relative] != nil || Self.folders[relative] != nil || Self.credentials.contains(relative) { return nil }
            if (folder || !relative.hasSuffix("/.DS_Store")), let storage = Storage.match(relative, folder: folder) {
                return storage.explain(url, folder: folder)
            }
            if let app = apps[relative] {
                return finding(("XDG Ninja associates this path with \(app). Its exact purpose is unknown.", "You could lose settings or saved data."), .unknown, "XDG Ninja association")
            }
        }
        guard !folder else { return nil }
        if url.lastPathComponent == ".DS_Store" {
            return finding(("Finder stores this folder’s view settings and icon positions.", "Finder may reset the layout and create a new file."), .reproducible, "Finder filename")
        }
        let ext = url.pathExtension.lowercased()
        if ["sqlite", "sqlite3", "db"].contains(ext) {
            return finding(("Possibly a local database.", "Stored records or app data could be lost."), .personal, "File extension")
        }
        if Self.personalTypes.contains(ext) {
            return finding(("Possibly a personal document or media file.", "You could lose the only copy."), .personal, "File extension")
        }
        if ["conf", "ini", "cfg"].contains(ext) {
            return finding(("Possibly an app configuration file.", "Custom settings may be lost."), .settings, "File extension")
        }
        return nil
    }

    func tooltip(_ url: URL, folder: Bool) -> String? {
        lookup(url, folder: folder)?.explanation
    }

    private static let files = [
        ".nuget/NuGet/NuGet.Config": ("NuGet user configuration. It may include private feed credentials.", "Package restores can lose access to configured sources."),
        ".x2goclient/sessions": ("X2Go Client stores saved remote desktop connection profiles here.", "You could lose saved hosts and session settings. Export or copy them first."),
        ".x2goclient/sizes": ("X2Go Client stores interface dimensions here.", "Window layout preferences may reset."),
        ".lmstudio-home-pointer": ("LM Studio uses this path to locate its data folder.", "The app may lose track of its local data."),
        ".bashrc": ("Bash can load these interactive shell settings.", "Aliases and shell functions may stop working."),
        ".profile": ("Login shells can load environment settings here.", "Commands may lose access to configured tools."),
        ".zshenv": ("Zsh reads environment settings here.", "Shell scripts may lose required variables."),
        ".psql_history": ("PostgreSQL’s psql tool saves previously entered database commands here.", "You lose this command history. Your databases are unaffected."),
        ".pgpass": ("PostgreSQL clients use this file for saved passwords.", "You may need to enter passwords again. Automated connections may fail."),
        ".pg_service.conf": ("PostgreSQL stores named connection settings here.", "Connections using those names may fail."),
        ".psqlrc": ("PostgreSQL runs these commands when psql starts.", "Your custom startup commands will no longer run."),
        ".zsh_history": ("Zsh saves previous Terminal commands here.", "You lose the commands saved in this history."),
        ".bash_history": ("Bash saves previous Terminal commands here.", "You lose the commands saved in this history."),
        ".zshrc": ("Zsh loads these shortcuts and settings for interactive shells.", "New Terminal sessions may lose shortcuts and access to tools."),
        ".zprofile": ("Zsh loads these settings at login.", "New sessions may lose environment variables and tool paths."),
        ".bash_profile": ("Bash loads these settings at login.", "New sessions may lose environment variables and tool paths."),
        ".gitconfig": ("Git stores your user identity and global preferences here.", "You may need to set up your commit identity and preferences again."),
        ".gitignore_global": ("Git can use these rules to ignore files across projects.", "Previously ignored files may appear as changes."),
        ".npmrc": ("npm uses this file for package sources, settings and access tokens.", "Private package downloads or publishing may fail."),
        ".ssh/known_hosts": ("SSH remembers the identities of servers you have contacted.", "You lose those records and may need to verify servers again."),
        ".ssh/config": ("SSH stores connection shortcuts and options here.", "Connections using those settings may fail."),
        ".aws/credentials": ("AWS tools use these saved credentials to access accounts.", "Tools using these profiles may stop connecting.")
    ]

    static let cachePaths = ["Library/Caches/pip", "Library/Caches/Homebrew", "Library/Caches/blender-benchmark-launcher"]

    private static let folders = [
        ".nuget": ("NuGet manages .NET packages here. This folder can also hold per-user settings.", "Removing the whole folder can erase package source settings and disrupt offline builds."),
        ".nuget/packages": ("NuGet’s default global package store. Multiple .NET projects can share these dependencies.", "Builds may need to download packages again. Private or discontinued packages may be unavailable."),
        ".nuget/NuGet": ("User-level NuGet configuration, including package sources.", "Private feeds or package restores may stop working."),
        "Library/PlayOnMac": ("PlayOnMac manages Windows applications with Wine here.", "You may lose installed Windows apps and their local data."),
        "Library/PlayOnMac/wineprefix": ("PlayOnMac stores separate Wine environments here.", "Removing this folder affects all of these environments."),
        "Library/Caches/pip": ("pip caches downloads and built wheels here.", "Installing packages may require a network connection or rebuilding wheels."),
        "Library/Caches/Homebrew": ("Homebrew caches package downloads here.", "Reinstalling packages may require fresh downloads. Older versions may be unavailable."),
        "Library/Caches/blender-benchmark-launcher": ("Blender Benchmark stores local benchmark resources here.", "Running benchmarks may require downloading resources again."),
        ".gradle/caches": ("Gradle caches dependencies and build outputs here.", "Offline builds may fail until dependencies are downloaded and outputs rebuilt."),
        ".npm/_cacache": ("npm caches package content here.", "Offline installs may fail until packages are downloaded again."),
        ".gnupg": ("GnuPG stores keys and trust settings here.", "Encrypted data may become inaccessible."),
        "Library/Keychains": ("macOS stores keychains here.", "You may lose passwords and certificates."),
        "Library/Mail": ("Mail stores messages and attachments here.", "Local-only mail may be lost."),
        "Pictures/Photos Library.photoslibrary": ("Photos stores a library of photos, videos and edits here.", "You may lose originals and edits."),
        "Library/Application Support/MobileSync/Backup": ("Local iPhone and iPad backups are stored here.", "You may lose the ability to restore a device."),
        ".ssh": ("SSH stores keys and remote connection settings here.", "You may permanently lose access to servers and Git repositories."),
        ".aws": ("AWS tools store account profiles and credentials here.", "Commands and apps may lose access to cloud services."),
        ".npm": ("npm stores downloaded packages and logs here.", "Packages may need downloading again and logs will be lost."),
        ".gradle": ("Gradle stores build caches, settings and sometimes credentials here.", "Builds may require new downloads and custom settings may be lost."),
        ".docker": ("Docker stores preferences, connection details and other local data here.", "You may lose configuration, sign-ins or local data."),
        ".config": ("Many apps keep personal settings and data here.", "Several apps may reset or lose saved data."),
        ".cache": ("Apps keep local copies of frequently used data here.", "Apps may need to rebuild or download data. Offline copies may be lost."),
        "Library/Caches": ("Mac apps store reusable data here.", "Apps may start more slowly or need to download data again."),
        "Library/Application Support": ("Mac apps store working data, profiles and sometimes projects here.", "You could lose work and apps may stop functioning."),
        "Library/Preferences": ("macOS and apps store preferences here.", "Personal settings may reset across many apps."),
        "Library/Developer/Xcode/DerivedData": ("Xcode stores build products and search indexes here.", "Xcode must rebuild projects and indexes.")
    ]

    static let key = "fileGuide.v1"
    static let builtin = FileGuide(apps: [:], licence: "")
    static var saved: FileGuide {
        guard let data = UserDefaults.standard.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return builtin }
        return value
    }

    private static let revision = "ebf481aee21326cacb87bcb628b19be53b00db82"

    static func download() async throws -> Self {
        let url = URL(string: "https://codeload.github.com/b3nj5m1n/xdg-ninja/zip/\(revision)")!
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> Self {
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == "846d8eb61d64be7df2f448821edd608f96c5fefeb8e1a9b7f80fc05c5b8c2a2e" else {
            throw URLError(.cannotDecodeContentData)
        }
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appending(path: UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: temp) }
        let archive = temp.appending(path: "catalogue.zip")
        try data.write(to: archive)
        let root = "xdg-ninja-" + revision
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-qq", archive.path, root + "/programs/*.json", root + "/LICENSE", "-d", temp.path]
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { throw URLError(.cannotDecodeContentData) }

        struct Program: Decodable {
            struct Entry: Decodable { let path: String }
            let files: [Entry]
        }
        let base = temp.appending(path: root)
        let licence = try String(contentsOf: base.appending(path: "LICENSE"), encoding: .utf8)
        var matches = [String: Set<String>]()
        for url in try fm.contentsOfDirectory(at: base.appending(path: "programs"), includingPropertiesForKeys: nil) {
            let program = try JSONDecoder().decode(Program.self, from: Data(contentsOf: url))
            for file in program.files where file.path.hasPrefix("$HOME/.") {
                var name = String(file.path.dropFirst(6))
                if name.hasSuffix("/") { name.removeLast() }
                guard name.wholeMatch(of: /\.[\w.-]+/) != nil else { continue }
                matches[name, default: []].insert(url.deletingPathExtension().lastPathComponent)
            }
        }
        let apps = matches.compactMapValues { $0.count == 1 ? $0.first : nil }
        guard apps.count == 772 else { throw URLError(.cannotParseResponse) }
        return Self(apps: apps, licence: licence)
    }
}

extension FileGuide {
    // Keep this lookup free of filesystem calls. Folder measurement visits every descendant.
    struct Storage {
        let app: String
        let root: String
        let role: String

        private static let rules: [String: Storage] = {
            var rules = [String: Storage]()
            func add(_ app: String, _ role: String, _ paths: String...) {
                for root in paths { rules[root] = Storage(app: app, root: root, role: role) }
            }
            add("Synology Drive Client", "local client settings and state", "Library/Application Support/SynologyDrive")
            add("NuGet", ".NET package dependencies", ".nuget/packages")
            add("NuGet", "package source settings", ".nuget/NuGet")
            add("NuGet", "local package management data", ".local/share/NuGet")
            add("LM Studio", "models and app data", ".lmstudio", ".lm-studio", ".cache/lm-studio", "Library/Application Support/LM Studio")
            add("Hugging Face", "shared models and datasets", ".cache/huggingface", ".huggingface")
            add("PyTorch", "shared models and compiled code", ".cache/torch", ".torch")
            add("Nod", "app data", ".nod-desktop", "Library/Application Support/nod", "Library/Caches/dev.nod.desktop")
            add("Ghostty", "terminal settings", ".config/ghostty", "Library/Application Support/com.mitchellh.ghostty")
            add("Ghostty", "terminal cache", ".cache/ghostty")
            add("Hermes", "agent settings and working data", ".hermes", ".config/hermes", "Library/Application Support/Hermes")
            add("Atuin", "shell history and settings", ".atuin", ".config/atuin", ".local/share/atuin")
            add("X2Go", "remote desktop settings and session data", ".x2go", ".x2goclient", ".config/x2go", ".config/x2goclient")
            add("Visual Studio Code", "editor settings and extensions", "Library/Application Support/Code", ".vscode")
            add("Google Chrome", "browser profiles", "Library/Application Support/Google/Chrome")
            add("Firefox", "browser profiles", "Library/Application Support/Firefox")
            add("Blender", "preferences and add-ons", "Library/Application Support/Blender")
            add("Discord", "app data", "Library/Application Support/discord")
            add("Slack", "app data", "Library/Application Support/Slack")
            add("Xcode", "developer tools and build data", "Library/Developer/Xcode")
            add("Homebrew", "package cache", "Library/Caches/Homebrew")
            add("Docker", "container settings", ".docker")
            add("npm", "packages and logs", ".npm")
            add("OBS Studio", "recording profiles and scenes", "Library/Application Support/obs-studio")
            add("Android Studio", "developer settings", ".android-studio")
            return rules
        }()

        static func match(_ relative: String, folder: Bool) -> Storage? {
            guard relative.hasPrefix(".") || relative.hasPrefix("Library/") else { return nil }
            let parts = relative.split(separator: "/", maxSplits: 4)
            guard !parts.contains("..") else { return nil }
            var prefix = ""
            for (i, part) in parts.prefix(4).enumerated() {
                if i == parts.count - 1 && !folder { break }
                if i > 0 { prefix += "/" }
                prefix += part
                if let rule = rules[prefix] { return rule }
            }
            return nil
        }

        func explain(_ url: URL, folder: Bool) -> Finding {
            let source = "Storage path ~/" + root
            let context = "This path matches \(app) storage for \(role)."
            let ext = url.pathExtension.lowercased()
            let name = url.lastPathComponent.lowercased()
            let purpose: String
            let effect: String
            var indicator = Indicator.unknown
            if !folder && ext == "py" {
                purpose = "Python code in the \(app) directory. It may be a dependency or a custom script."
                effect = "A tool may stop working or you may lose local changes."
            } else if !folder && (FileGuide.personalTypes.contains(ext) || ["sqlite", "sqlite3", "db"].contains(ext)) {
                purpose = "Potentially unique data. " + context
                effect = "You may lose documents, history or database records."
                indicator = .personal
            } else if !folder && (name == "config" || ["toml", "conf", "ini", "cfg", "yaml", "yml", "json"].contains(ext)) {
                purpose = "Possible \(app) configuration or saved state."
                effect = "Custom settings or saved data may be lost."
                indicator = .settings
            } else {
                purpose = context
                effect = "You may lose \(role). Other tools may also rely on this path."
            }
            return Finding(purpose: purpose, effect: effect, source: source, folder: folder, indicator: indicator)
        }
    }
}

extension FileGuide {
    struct WinePrefix {
        let host: String
        let root: String
        let inside: String

        init?(_ relative: String, folder: Bool) {
            let play = "Library/PlayOnMac/wineprefix/"
            let crossover = "Library/Application Support/CrossOver/Bottles/"
            if relative == ".wine" || relative.hasPrefix(".wine/") {
                host = "Wine"
                root = ".wine"
            } else {
                let base: String
                if relative.hasPrefix(play) {
                    host = "PlayOnMac"
                    base = play
                } else if relative.hasPrefix(crossover) {
                    host = "CrossOver"
                    base = crossover
                } else { return nil }
                let name = relative.dropFirst(base.count).prefix { $0 != "/" }
                guard !name.isEmpty, name != ".", name != ".." else { return nil }
                root = base + name
            }
            inside = String(relative.dropFirst(root.count + 1))
            if !folder && (inside.isEmpty || inside == "drive_c") { return nil }
        }

        var label: String { root.split(separator: "/").last.map(String.init) ?? root }

        var officeHint: String? {
            let name = label.lowercased().filter { !" -_".contains($0) }
            for version in ["", "2007", "2010", "2013", "2016", "2019", "2021", "2024", "365"] {
                if ["office", "msoffice", "microsoftoffice"].contains(where: { name == $0 + version }) {
                    return version.isEmpty ? "Microsoft Office" : "Microsoft Office " + version
                }
            }
            return nil
        }

        func finding(folder: Bool, base: Finding?) -> Finding {
            let environment = host == "Wine" ? "the default Wine environment" : "the \(host) Wine environment “\(label)”"
            var purpose: String
            switch inside {
            case "": purpose = "This is \(environment). It keeps Windows apps, settings and user files together."
            case "drive_c": purpose = "Virtual Windows C: drive for \(environment)."
            case _ where !folder && ["system.reg", "user.reg", "userdef.reg"].contains(inside):
                purpose = "Windows registry data for \(environment)."
            default:
                purpose = inside.hasPrefix("drive_c/") ? "Inside the virtual Windows C: drive for \(environment)." : "Part of \(environment)."
            }
            if let officeHint { purpose += " The name suggests " + officeHint + "." }
            if let base { purpose += " " + base.purpose }
            let effect = "Removing this could break Windows apps or erase local settings and documents. Review the environment in \(host) first."
            return Finding(purpose: purpose, effect: base.map { $0.effect + " " + effect } ?? effect,
                           source: "Wine prefix ~/" + root, folder: folder, indicator: base?.indicator ?? .unknown)
        }
    }
}

extension FileGuide {
    struct PythonTools {
        let manager: String
        let root: String
        let section: String
        let tool: String?
        let package: String?
        var environments: String { manager == "pipx" ? "venvs" : "tools" }

        init?(_ relative: String, folder: Bool) {
            guard relative.hasPrefix(".local/") || relative.hasPrefix("Library/Application Support/") else { return nil }
            let roots = [".local/pipx", ".local/share/pipx", "Library/Application Support/pipx", ".local/share/uv"]
            guard let root = roots.first(where: { relative == $0 || relative.hasPrefix($0 + "/") }) else { return nil }
            let parts = relative.dropFirst(root.count).split(separator: "/")
            guard !parts.contains(".."), folder || !parts.isEmpty else { return nil }
            self.root = root
            let pipx = root.hasSuffix("/pipx")
            manager = pipx ? "pipx" : "uv"
            section = String(parts.first ?? "")
            let directories = folder ? parts[...] : parts.dropLast()
            if directories.count >= 2 && directories.first == (pipx ? "venvs" : "tools") {
                tool = String(directories[1])
                if directories.count >= 6, directories[2] == "lib", directories[3].hasPrefix("python"),
                   directories[4] == "site-packages" {
                    package = String(directories[5])
                } else { package = nil }
            } else {
                tool = nil
                package = nil
            }
        }

        func finding(folder: Bool, base: Finding?) -> Finding {
            let purpose: String
            var effect = "Removing this may break Python commands. Review installations with “" +
                (manager == "pipx" ? "pipx list" : "uv tool list") + "” first."
            if let tool {
                purpose = (package.map { "Package directory “" + $0 + "” in " } ?? "Part of ") +
                    "the Python environment “" + tool + "” managed by " + manager + "."
            } else {
                switch section {
                case "shared": purpose = manager + " keeps shared Python dependencies here. Multiple tools may use them."
                case "py", "python": purpose = manager + " stores Python runtimes here."
                case ".cache", "logs":
                    purpose = manager + (section == "logs" ? " diagnostic logs." : " cache directory.")
                    effect = section == "logs" ? "Troubleshooting records may be lost." : "Future installs may require downloads."
                default: purpose = manager + " manages Python tools in isolated environments here."
                }
            }
            return Finding(purpose: purpose + (base.map { " " + $0.purpose } ?? ""),
                           effect: (base.map { $0.effect + " " } ?? "") + effect,
                           source: "Python tool storage ~/" + root, folder: folder, indicator: base?.indicator ?? .unknown)
        }
    }
}
