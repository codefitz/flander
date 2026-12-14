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

    static func indicator(for url: URL) -> Indicator {
        let path = url.path
        if path.contains(".app/Contents/") || path.hasPrefix("/System/") {
            return .critical
        }
        if path.hasPrefix(homePrefix) {
            let relative = String(path.dropFirst(homePrefix.count))
            switch relative {
            case ".aws/credentials", ".pgpass", ".npmrc", ".ssh/authorized_keys",
                 ".ssh/id_rsa", ".ssh/id_ed25519", ".ssh/id_ecdsa":
                return .critical
            default:
                if files[relative] != nil { return .settings }
            }
        }
        if url.lastPathComponent == ".DS_Store" { return .reproducible }
        let ext = url.pathExtension.lowercased()
        if personalTypes.contains(ext) { return .personal }
        if ["conf", "ini", "cfg"].contains(ext) { return .settings }
        return .unknown
    }

    func tooltip(_ url: URL, folder: Bool) -> String? {
        let name = url.lastPathComponent
        if !folder && name == ".DS_Store" {
            return "Finder stores this folder’s view settings and icon positions.\nIf removed: Finder may reset the layout and create a new file."
        }
        let home = Self.homePrefix
        guard url.path.hasPrefix(home) else { return nil }
        let path = String(url.path.dropFirst(home.count))
        if let entry = (folder ? Self.folders : Self.files)[path] {
            return entry.0 + "\nIf removed: " + entry.1
        }
        guard let app = apps[path] else { return nil }
        if !folder && name.hasSuffix("_history") {
            return "Likely stores command history for \(app).\nIf removed: Earlier commands may no longer be available to recall."
        }
        if !folder && (name.hasSuffix("rc") || name.hasSuffix(".conf")) {
            return "Likely stores settings for \(app).\nIf removed: Custom settings may be lost and the app may revert to defaults."
        }
        return "XDG Ninja associates this path with \(app). Its exact purpose is unknown.\nIf removed: You could lose settings or saved data. Check the contents first."
    }

    private static let files = [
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

    private static let folders = [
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
