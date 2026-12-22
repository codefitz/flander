import Foundation

struct HomebrewCatalogue: Codable, Sendable {
    let paths: [String: String]
    let appCount: Int
    let date: Date
    let local: Bool

    static let endpoint = URL(string: "https://formulae.brew.sh/api/cask.json")!
    static let file = URL.applicationSupportDirectory.appending(path: "Flander/homebrew-v1.json")
    private static let limit = 128 * 1024 * 1024

    // Treat local caches and public JSON as untrusted hints. Never interpret scripts or globs.
    private static func literal(_ value: String) -> String? {
        guard let prefix = ["~/", "/$HOME/"].first(where: { value.hasPrefix($0) }) else { return nil }
        var path = String(value.dropFirst(prefix.count))
        if path.hasSuffix("/") { path.removeLast() }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard path.utf8.count <= 1024, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
              path.rangeOfCharacter(from: CharacterSet(charactersIn: "*?[]{}$~\\").union(.controlCharacters)) == nil,
              (path.hasPrefix("Library/") && parts.count >= 3) || path.hasPrefix("."),
              ![".config", ".local", ".local/share", ".local/bin", ".local/state", ".cache", ".ssh", ".Trash"].contains(path)
        else { return nil }
        return path
    }

    static func parse(_ data: Data, date: Date = Date(), local: Bool = false) throws -> Self {
        typealias Object = [String: Any]
        guard data.count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
        var json = try JSONSerialization.jsonObject(with: data)
        if let payload = (json as? Object)?["payload"] as? String {
            json = try JSONSerialization.jsonObject(with: Data(payload.utf8))
        }
        var owners: [String: Set<String>] = [:]
        var names: [String: String] = [:]
        func collect(_ cask: Object, token: String, records: [Object]) {
            let labels = (cask["name"] ?? cask["names"]) as? [String]
            let label = labels?.first ?? token
            guard !label.isEmpty, label.count <= 150, label.rangeOfCharacter(from: .controlCharacters) == nil,
                  !token.isEmpty else { return }
            names[token] = label
            for record in records {
                for key in ["trash", "delete"] {
                    let values = record[key] as? [String] ?? (record[key] as? String).map { [$0] } ?? []
                    for value in values {
                        if let path = literal(value) { owners[path, default: []].insert(token) }
                    }
                }
            }
        }
        if let casks = json as? [Object] {
            for cask in casks {
                guard let token = cask["token"] as? String, let artifacts = cask["artifacts"] as? [Any] else { continue }
                for case let artifact as Object in artifacts {
                    if let records = artifact["zap"] as? [Object] { collect(cask, token: token, records: records) }
                }
            }
        } else if let casks = (json as? Object)?["casks"] as? [String: Object] {
            // Recent Homebrew versions store compact artifact tuples in the packages cache.
            for (token, cask) in casks {
                for tuple in cask["raw_artifacts"] as? [[Any]] ?? [] where tuple.first as? String == "zap" {
                    collect(cask, token: token, records: tuple.compactMap { $0 as? Object })
                }
            }
        }
        let unique = owners.compactMapValues { $0.count == 1 ? $0.first : nil }
        guard !unique.isEmpty else { throw URLError(.cannotParseResponse) }
        return Self(paths: unique.compactMapValues { names[$0] }, appCount: Set(unique.values).count, date: date, local: local)
    }

    func match(_ relative: String) -> (root: String, app: String)? {
        var part = relative[...]
        while !part.isEmpty {
            if let app = paths[String(part)] { return (String(part), app) }
            guard let slash = part.lastIndex(of: "/") else { break }
            part = part[..<slash]
        }
        return nil
    }

    func save(to url: URL = file) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    static func load(from url: URL = file) -> Self? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func cached(newerThan date: Date, cache: URL = URL.cachesDirectory.appending(path: "Homebrew")) -> Self? {
        let api = cache.appending(path: "api")
        let internalFiles = (try? FileManager.default.contentsOfDirectory(at: api.appending(path: "internal"),
            includingPropertiesForKeys: nil)) ?? []
        let files = [api.appending(path: "cask.json"), api.appending(path: "cask.jws.json")] + internalFiles.filter {
            $0.lastPathComponent.hasPrefix("packages.") && $0.lastPathComponent.hasSuffix(".jws.json")
        }
        let candidates = files.compactMap { url -> (URL, Date)? in
            guard let info = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .fileSizeKey]),
                  info.isRegularFile == true, let size = info.fileSize, size <= limit,
                  let modified = info.contentModificationDate, modified > date else { return nil }
            return (url, modified)
        }
        for (url, modified) in candidates.sorted(by: { $0.1 > $1.1 }) {
            if let data = try? Data(contentsOf: url, options: .mappedIfSafe),
               let result = try? parse(data, date: min(modified, Date()), local: true) {
                return result
            }
        }
        return nil
    }

    static func download() async throws -> Self {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 60
        let (url, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: url) }
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https",
              response.url?.host == endpoint.host else { throw URLError(.badServerResponse) }
        return try parse(Data(contentsOf: url, options: .mappedIfSafe))
    }
}
