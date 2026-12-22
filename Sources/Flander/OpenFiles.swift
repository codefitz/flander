import Foundation

struct OpenFiles: Sendable {
    enum Visibility { case observed, partial, unavailable }
    let visibility: Visibility
    let checked = Date()
    var users: [UUID: Set<String>] = [:]

    func names(_ item: CleanupCandidate) -> String? {
        users[item.id]?.sorted().joined(separator: ", ")
    }

    func remove(_ item: CleanupCandidate, reviewed: OpenFiles, permanently: Bool) throws {
        guard visibility != .unavailable, reviewed.visibility != .unavailable,
              visibility != .partial || reviewed.visibility == .partial else {
            throw CocoaError(.fileWriteNoPermission)
        }
        if let names = names(item) ?? reviewed.names(item) {
            throw CocoaError(.fileWriteNoPermission, userInfo: [
                NSLocalizedDescriptionKey: "Skipped, in use by " + names
            ])
        }
        try item.remove(permanently: permanently)
    }

    static func check(_ items: [CleanupCandidate], timeout: Double = 8, watchedPaths: [String: UUID] = [:]) async -> OpenFiles {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-F0pcDinf"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let unavailable = OpenFiles(visibility: .unavailable)
        return await withTaskCancellationHandler {
            let worker = Task.detached(priority: .userInitiated) {
                do { try process.run() } catch { return unavailable }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationReason == .exit else { return unavailable }
                return parse(data, items: items, failed: process.terminationStatus != 0, watchedPaths: watchedPaths)
            }
            let result = await worker.value
            return Task.isCancelled ? unavailable : result
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    // lsof separates fields with NUL and starts each new record with a newline.
    static func parse(_ data: Data, items: [CleanupCandidate], failed: Bool, watchedPaths: [String: UUID] = [:]) -> OpenFiles {
        var process = "", path = ""
        var device: UInt64?, inode: UInt64?
        var partial = failed
        var found = false
        var users: [UUID: Set<String>] = [:]
        struct Identity: Hashable {
            let device: UInt64
            let inode: UInt64
        }
        var identities: [Identity: [UUID]] = [:]
        var paths = watchedPaths
        var folders: [String: UUID] = [:]
        for item in items {
            if let device = item.device, let inode = item.fileID {
                identities[Identity(device: device, inode: inode), default: []].append(item.id)
            }
            paths[item.url.path] = item.id
            if item.kind == .folder || item.kind == .cache { folders[item.url.path] = item.id }
        }
        func finish() -> Bool {
            guard !process.isEmpty, path.hasPrefix("/") || (device != nil && inode != nil) else { return false }
            if let device, let inode {
                for id in identities[Identity(device: device, inode: inode)] ?? [] {
                    users[id, default: []].insert(process)
                }
            }
            if let id = paths[path] { users[id, default: []].insert(process) }
            if !folders.isEmpty {
                var ancestor = path[...]
                while let slash = ancestor.lastIndex(of: "/") {
                    ancestor = ancestor[..<slash]
                    if let id = folders[String(ancestor)] { users[id, default: []].insert(process) }
                }
            }
            return true
        }
        for field in data.split(separator: 0) {
            let record = String(decoding: field, as: UTF8.self).drop(while: { $0 == "\n" })
            guard let key = record.first else { continue }
            let value = String(record.dropFirst())
            switch key {
            case "p", "f":
                if finish() { found = true }
                device = nil
                inode = nil
                path = ""
                if key == "p" { process = "PID " + value }
            case "c": process = value
            case "D": device = UInt64(value.dropFirst(2), radix: 16)
            case "i": inode = UInt64(value)
            case "n": path = value
            default: partial = true
            }
        }
        if finish() { found = true }
        return OpenFiles(visibility: found ? (partial ? .partial : .observed) : .unavailable, users: users)
    }
}
