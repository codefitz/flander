import Foundation
import CryptoKit

struct FileGuide: Codable, Sendable {
    let apps: [String: String]
    let licence: String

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
        ".aws/credentials", ".pgpass", ".npmrc", ".netrc", ".git-credentials",
        ".ssh/authorized_keys", ".ssh/id_rsa", ".ssh/id_ed25519", ".ssh/id_ecdsa",
        ".kube/config", ".docker/config.json"
    ]

    static func indicator(for url: URL) -> Indicator {
        builtin.lookup(url, folder: false)?.indicator ?? .unknown
    }

    func lookup(_ url: URL, folder: Bool, homePrefix: String = FileGuide.homePrefix) -> Finding? {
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
