import Foundation

struct StorageScanner {
    private let fileManager = FileManager.default

    func scan(home: URL) -> ScanReport {
        var warnings: [String] = []
        let volumes = scanVolumes(warnings: &warnings)
        let snapshots = localSnapshots()
        var candidates: [CleanupCandidate] = []

        candidates += cacheCandidates(home: home)
        candidates += recordingCandidates(home: home)
        candidates += installerCandidates(home: home)
        candidates += virtualMachineCandidates(home: home)
        candidates += managedModelCandidates(home: home)

        candidates.sort {
            if $0.risk != $1.risk {
                return riskRank($0.risk) < riskRank($1.risk)
            }
            return $0.size > $1.size
        }

        if !snapshots.isEmpty {
            warnings.append(
                "Local Time Machine snapshots may temporarily retain space after approved files are removed."
            )
        }

        return ScanReport(
            scannedAt: Date(),
            volumes: volumes,
            localSnapshots: snapshots,
            candidates: candidates,
            warnings: warnings
        )
    }

    private static let modelName: String = {
        let output = command("/usr/sbin/system_profiler", arguments: ["SPHardwareDataType", "-json"])
        if let report = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: [[String: Any]]],
           let name = report["SPHardwareDataType"]?.first?["machine_name"] as? String, !name.isEmpty {
            return name
        }
        return Host.current().localizedName ?? "Mac"
    }()

    private func internalVolumeName() -> String {
        // The startup volume has the Finder name. Its Data volume supplies capacity.
        let root = URL(fileURLWithPath: "/")
        let drive = try? root.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName
        return "\(Self.modelName) — \(drive ?? fileManager.displayName(atPath: root.path))"
    }

    private func scanVolumes(warnings: inout [String]) -> [VolumeSummary] {
        let paths = ["/System/Volumes/Data", "/Volumes/Hub"]
        return paths.compactMap { path in
            guard fileManager.fileExists(atPath: path) else { return nil }
            do {
                let attributes = try fileManager.attributesOfFileSystem(forPath: path)
                let total = (attributes[.systemSize] as? NSNumber)?.int64Value ?? 0
                let free = (attributes[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
                let excluded = path == "/Volumes/Hub" ? timeMachineExclusion(path: path) : nil
                return VolumeSummary(
                    name: path == "/System/Volumes/Data" ? internalVolumeName() : "Hub",
                    path: path,
                    total: total,
                    free: free,
                    excludedFromTimeMachine: excluded
                )
            } catch {
                warnings.append("Could not read capacity for \(path): \(error.localizedDescription)")
                return nil
            }
        }
    }

    func cacheCandidates(home: URL, minimumSize: Int64 = 100 * 1_024 * 1_024) -> [CleanupCandidate] {
        FileGuide.cachePaths.compactMap { relativePath in
            let url = home.appending(path: relativePath)
            guard url.resolvingSymlinksInPath().path == url.path,
                  let finding = FileGuide.builtin.lookup(url, folder: true, homePrefix: home.path + "/"),
                  let summary = try? FolderSizes.inspect(url),
                  summary.size >= minimumSize else { return nil }
            var item = CleanupCandidate(
                url: url, size: summary.size, modified: modificationDate(of: url), kind: .cache,
                risk: .review, recommendation: finding.effect,
                evidence: finding.purpose + " Check for unrelated files before removal."
            )
            item.apply(summary)
            return item
        }
    }

    private func recordingCandidates(home: URL) -> [CleanupCandidate] {
        let roots = [home.appending(path: "Desktop"), home.appending(path: "Movies")]
        return roots.flatMap { root in
            immediateFiles(in: root).compactMap { url in
                guard ["mov", "mp4", "mkv"].contains(url.pathExtension.lowercased()) else { return nil }
                let size = allocatedSize(of: url)
                guard size >= 500 * 1_024 * 1_024 else { return nil }
                return CleanupCandidate(
                    url: url,
                    size: size,
                    modified: modificationDate(of: url),
                    kind: .recording,
                    risk: .review,
                    recommendation: "Consider moving this to the Hub after confirming its backup requirements.",
                    evidence: "Large standalone video in a user-visible folder; suitable for copy-and-verify relocation."
                )
            }
        }
    }

    private func installerCandidates(home: URL) -> [CleanupCandidate] {
        let downloads = home.appending(path: "Downloads")
        let extensions = Set(["dmg", "pkg", "zip", "tar", "gz"])
        return immediateFiles(in: downloads).compactMap { url in
            guard extensions.contains(url.pathExtension.lowercased()) else { return nil }
            let size = allocatedSize(of: url)
            guard size >= 100 * 1_024 * 1_024 else { return nil }
            return CleanupCandidate(
                url: url,
                size: size,
                modified: modificationDate(of: url),
                kind: .installer,
                risk: .review,
                recommendation: "Review whether the installed application still needs this downloaded installer.",
                evidence: "Large installer or archive in Downloads; removal is not automatic."
            )
        }
    }

    private func virtualMachineCandidates(home: URL) -> [CleanupCandidate] {
        let roots = Self.vmPaths.map { (home.appending(path: $0.path), $0.ext) }

        return roots.flatMap { root, requiredExtension in
            immediateFiles(in: root, includeDirectories: true).compactMap { url in
                if !requiredExtension.isEmpty && url.pathExtension.lowercased() != requiredExtension {
                    return nil
                }
                let size = allocatedSize(of: url)
                guard size >= 1_024 * 1_024 * 1_024 else { return nil }
                return CleanupCandidate(
                    url: url,
                    size: size,
                    modified: modificationDate(of: url),
                    kind: .virtualMachine,
                    risk: .review,
                    recommendation: "Move only while stopped, then byte-verify and re-register it at the destination.",
                    evidence: "Recognized VM bundle or VM directory; disk images are large but usually relocatable."
                )
            }
        }
    }

    private func managedModelCandidates(home: URL) -> [CleanupCandidate] {
        return Self.modelPaths.compactMap { relativePath in
            let url = home.appending(path: relativePath)
            let size = allocatedSize(of: url)
            guard size >= 500 * 1_024 * 1_024 else { return nil }
            return CleanupCandidate(
                url: url,
                size: size,
                modified: modificationDate(of: url),
                kind: .managedModel,
                risk: .protected,
                recommendation: "Do not move automatically. Use the application's supported storage setting if one exists.",
                evidence: "Large model data stored inside an application-managed location.",
                selectable: false
            )
        }
    }

    private func immediateFiles(in directory: URL, includeDirectories: Bool = false) -> [URL] {
        guard let contents = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return contents.filter { url in
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey]) else {
                return false
            }
            return values.isRegularFile == true || (includeDirectories && values.isDirectory == true)
        }
    }

    private static let vmPaths = [
        (path: "Library/Containers/com.utmapp.UTM/Data/Documents", ext: "utm"),
        (path: "VirtualBox VMs", ext: "")
    ]
    private static let modelPaths = [
        "Library/Application Support/Flander/Models",
        ".diffusionbee",
        "Library/Application Support/Off Grid AI Desktop/models",
        "Library/Application Support/app.cotypist.Cotypist/Models"
    ]

    func contents(of directory: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> [CleanupCandidate] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
            .isHiddenKey, .isUserImmutableKey, .isSystemImmutableKey, .isVolumeKey, .contentModificationDateKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        let urls = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
        let protected = (Self.modelPaths + Self.vmPaths.map(\.path) + [".Trash"]).map {
            home.appending(path: $0).path.lowercased() + "/"
        }
        let roots = ["Desktop", "Downloads", "Documents", "Movies", "Music", "Pictures", "Library", "Applications", "Public"]
            .map { home.appending(path: $0).path.lowercased() }
        let homePath = home.path.lowercased() + "/"
        return try urls.compactMap { url in
            try Task.checkCancellation()
            guard let values = try? url.resourceValues(forKeys: keys), values.isSymbolicLink != true,
                  values.isDirectory == true || values.isRegularFile == true else { return nil }
            let folder = values.isDirectory == true
            let path = url.path.lowercased() + "/"
            let external = path.hasPrefix("/volumes/") && url.pathComponents.count > 3
            let system = values.isSystemImmutable == true ||
                ["/system/", "/library/", "/usr/", "/bin/", "/sbin/", "/private/", "/dev/"].contains { path.hasPrefix($0) }
                || [".spotlight-v100", ".fseventsd", ".trashes", ".documentrevisions-v100", ".ds_store"].contains(url.lastPathComponent.lowercased())
            let allowed = values.isUserImmutable != true && values.isSystemImmutable != true
                && (path.hasPrefix(homePath) && path != homePath || external)
                && values.isVolume == false && !roots.contains(url.path.lowercased())
                && !protected.contains { path.hasPrefix($0) || $0.hasPrefix(path) }
                && !path.contains(".utm/") && !path.contains("/.trashes/")
            let finding = FileGuide.builtin.lookup(url, folder: folder, homePrefix: home.path + "/")
            var item = CleanupCandidate(url: url,
                size: folder ? 0 : Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0),
                modified: values.contentModificationDate, kind: folder ? .folder : .file,
                risk: allowed && finding?.indicator != .critical ? .review : .protected,
                recommendation: finding?.effect ?? "", evidence: finding?.purpose ?? "",
                selectable: allowed && values.contentModificationDate != nil)
            if !folder { item.indicator = finding?.indicator ?? .unknown }
            item.hidden = values.isHidden == true || url.lastPathComponent.hasPrefix(".")
            item.systemItem = system
            return item
        }
    }

    func allocatedSize(of url: URL, options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]) -> Int64 {
        guard fileManager.fileExists(atPath: url.path) else { return 0 }
        var total: Int64 = 0
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey
        ]

        if let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true {
            return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }

        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: options
        ) else { return 0 }

        for case let child as URL in enumerator {
            if Task.isCancelled { return 0 }
            guard let values = try? child.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if values.isRegularFile == true {
                total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
            }
        }
        return total
    }

    private func modificationDate(of url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    private func localSnapshots() -> [String] {
        Self.command("/usr/bin/tmutil", arguments: ["listlocalsnapshots", "/"])
            .split(separator: "\n")
            .map(String.init)
            .filter { $0.contains("com.apple.TimeMachine") }
    }

    private func timeMachineExclusion(path: String) -> Bool? {
        let output = Self.command("/usr/bin/tmutil", arguments: ["isexcluded", path])
        if output.contains("[Excluded]") { return true }
        if output.contains("[Included]") { return false }
        return nil
    }

    private static func command(_ executable: String, arguments: [String]) -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }

    private func riskRank(_ risk: CandidateRisk) -> Int {
        switch risk {
        case .low: 0
        case .review: 1
        case .protected: 2
        }
    }
}

// One snapshot per scan. Only completed directories survive interrupted navigation.
actor FolderSizes {
    struct Summary {
        var fingerprint = 0
        var incomplete = false
        var size: Int64 = 0
        var indicator = FileGuide.Indicator.unknown
    }

    private var totals: [String: Summary] = [:]

    func summary(of folder: URL) throws -> Summary {
        try Self.walk(folder, totals: &totals)
    }

    static func inspect(_ folder: URL) throws -> Summary {
        let values = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isVolumeKey])
        guard values.isDirectory == true, values.isSymbolicLink == false, values.isVolume == false else {
            throw CocoaError(.fileReadNoPermission)
        }
        var totals: [String: Summary] = [:]
        return try walk(folder, totals: &totals)
    }

    private static func walk(_ folder: URL, totals: inout [String: Summary]) throws -> Summary {
        try Task.checkCancellation()
        if let total = totals[folder.path] { return total }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
            .isVolumeKey, .isUserImmutableKey, .isSystemImmutableKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        let children = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        var total = Summary()
        total.incomplete = children == nil
        for child in children ?? [] {
            try Task.checkCancellation()
            guard let values = try? child.resourceValues(forKeys: keys) else {
                total.incomplete = true
                continue
            }
            // Directory enumeration order can change between review and removal.
            // Include the full path so exchanging two entries changes the result.
            var info = stat()
            guard lstat(child.path, &info) == 0 else {
                total.incomplete = true
                continue
            }
            var entry = Hasher()
            entry.combine(child.path.utf8.count)
            entry.combine(child.path)
            entry.combine(info.st_dev)
            entry.combine(info.st_ino)
            entry.combine(info.st_mode)
            entry.combine(info.st_size)
            entry.combine(info.st_ctimespec.tv_sec)
            entry.combine(info.st_ctimespec.tv_nsec)
            total.fingerprint ^= entry.finalize()
            if values.isSymbolicLink == true { continue }
            let directory = values.isDirectory == true
            if values.isUserImmutable == true || values.isSystemImmutable == true ||
                child.pathExtension.lowercased() == "utm" || child.lastPathComponent.lowercased() == ".trashes" {
                total.indicator = .critical
            }
            if directory && values.isVolume != false {
                total.incomplete = true
                continue
            }
            if total.indicator != .critical {
                let finding = FileGuide.builtin.lookup(child, folder: directory)
                total.indicator = max(total.indicator, finding?.indicator ?? .unknown)
            }
            if directory {
                let nested = try walk(child, totals: &totals)
                total.fingerprint ^= nested.fingerprint
                total.size += nested.size
                total.indicator = max(total.indicator, nested.indicator)
                total.incomplete = total.incomplete || nested.incomplete
            } else if values.isRegularFile == true {
                total.size += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
            } else {
                total.incomplete = true
            }
        }
        totals[folder.path] = total
        return total
    }

    func applyCachedSizes(to rows: [CleanupCandidate]) -> [CleanupCandidate] {
        var result = rows
        for index in result.indices where result[index].awaitingSize {
            if let summary = totals[result[index].url.path] {
                result[index].apply(summary)
            }
        }
        return result
    }
}
