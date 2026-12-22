import Foundation

enum CandidateKind: String, CaseIterable, Codable, Sendable {
    case file = "File"
    case folder = "Folder"
    case recording = "Recording"
    case installer = "Installer"
    case virtualMachine = "Virtual machine"
    case cache = "Cache"
    case managedModel = "App-managed model"

    var symbol: String {
        switch self {
        case .file: "doc"
        case .folder: "folder.fill"
        case .recording: "video.fill"
        case .installer: "shippingbox.fill"
        case .virtualMachine: "desktopcomputer"
        case .cache: "arrow.clockwise.circle.fill"
        case .managedModel: "brain.head.profile.fill"
        }
    }
}

enum CandidateRisk: String, CaseIterable, Codable, Sendable {
    case low = "Low risk"
    case review = "Review"
    case protected = "Protected"

    var symbol: String {
        switch self {
        case .low: "checkmark.shield.fill"
        case .review: "exclamationmark.triangle.fill"
        case .protected: "lock.shield.fill"
        }
    }
}

struct CleanupCandidate: Identifiable, Hashable, Sendable {
    let id: UUID
    let url: URL
    var size: Int64
    var awaitingSize = false
    private(set) var incomplete = false
    var indicator = FileGuide.Indicator.unknown
    var hidden = false
    var systemItem = false
    var fileType: String {
        if kind == .folder || kind == .cache { return "Folders" }
        return url.pathExtension.isEmpty ? "No extension" : "." + url.pathExtension.lowercased()
    }
    let owner: String
    let modified: Date?
    let kind: CandidateKind
    private(set) var risk: CandidateRisk
    let recommendation: String
    let evidence: String
    private(set) var selectable: Bool
    private var folderFingerprint: Int?
    let device: UInt64?
    let fileID: UInt64?

    init(
        id: UUID = UUID(),
        url: URL,
        size: Int64,
        modified: Date?,
        kind: CandidateKind,
        risk: CandidateRisk,
        recommendation: String,
        evidence: String,
        selectable: Bool = true
    ) {
        self.id = id
        self.url = url
        self.size = size
        awaitingSize = kind == .folder
        self.modified = modified
        self.kind = kind
        self.risk = risk
        self.recommendation = recommendation
        self.evidence = evidence
        self.selectable = selectable && kind != .virtualMachine && kind != .managedModel && risk != .protected
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        owner = attributes?[.ownerAccountName] as? String
            ?? (attributes?[.ownerAccountID] as? NSNumber).map { "UID \($0)" }
            ?? "Unknown"
        fileID = (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value
        device = (attributes?[.systemNumber] as? NSNumber)?.uint64Value
    }

    func textPreview() async -> String? {
        let name = url.lastPathComponent.lowercased()
        guard kind == .file, indicator != .critical, !Task.isCancelled,
              !["pipx_metadata.json", "uv-receipt.toml", "nuget.config"].contains(name),
              !name.hasPrefix(".env"), !["pem", "key", "p12"].contains(url.pathExtension.lowercased()),
              !url.pathComponents.contains(where: { [".ssh", ".gnupg", ".aws", "Keychains"].contains($0) }),
              let device, let fileID else { return nil }

        func readable(_ info: stat) -> Bool {
            info.st_mode & S_IFMT == S_IFREG && info.st_flags & UInt32(SF_DATALESS) == 0
                && UInt64(bitPattern: Int64(info.st_dev)) == device && info.st_ino == fileID
        }
        var info = stat()
        guard lstat(url.path, &info) == 0, readable(info) else { return nil }
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW_ANY)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        let limit = 4096
        guard fstat(descriptor, &info) == 0, readable(info), !Task.isCancelled,
              let data = try? handle.read(upToCount: limit + 1) else { return nil }
        let utf16 = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff])
        let truncated = data.count > limit
        // A preview may end partway through a Unicode character.
        for trim in 0...(truncated ? 3 : 0) {
            let bytes = data.prefix(limit).dropLast(trim)
            guard let text = String(data: bytes, encoding: utf16 ? .utf16 : .utf8) else { continue }
            guard !text.isEmpty, !text.unicodeScalars.contains(where: {
                CharacterSet.controlCharacters.contains($0) && !CharacterSet.whitespacesAndNewlines.contains($0)
            }) else { return nil }
            return truncated ? text + "\n…" : text
        }
        return nil
    }

    mutating func apply(_ summary: FolderSizes.Summary) {
        folderFingerprint = summary.fingerprint
        size = summary.size
        indicator = summary.indicator
        awaitingSize = false
        incomplete = summary.incomplete
        if incomplete || indicator == .critical {
            risk = .protected
            selectable = false
        }
    }

    func remove(permanently: Bool) throws {
        let manager = FileManager.default
        guard selectable, url.resolvingSymlinksInPath().path == url.path else {
            throw CocoaError(.fileWriteNoPermission)
        }
        if kind == .cache || kind == .folder {
            let current = try FolderSizes.inspect(url)
            guard current.fingerprint == folderFingerprint, current.size == size,
                  !current.incomplete, current.indicator != .critical, current.indicator == indicator,
                  FileGuide.builtin.lookup(url, folder: true)?.indicator != .critical else {
                throw CocoaError(.fileWriteNoPermission, userInfo: [
                    NSLocalizedDescriptionKey: "Changed, protected or unreadable contents. Refresh and inspect the folder."
                ])
            }
        } else if FileGuide.indicator(for: url) == .critical {
            throw CocoaError(.fileWriteNoPermission)
        }
        let attributes = try manager.attributesOfItem(atPath: url.path)
        guard let fileID, let modified, let device,
              (attributes[.systemNumber] as? NSNumber)?.uint64Value == device,
              (attributes[.systemFileNumber] as? NSNumber)?.uint64Value == fileID,
              attributes[.modificationDate] as? Date == modified,
              attributes[.type] as? FileAttributeType == (kind == .cache || kind == .folder ? .typeDirectory : .typeRegular),
              url.resolvingSymlinksInPath().path == url.path else {
            throw CocoaError(.fileWriteNoPermission, userInfo: [
                NSLocalizedDescriptionKey: "Item changed or is protected. Review the new scan."
            ])
        }
        if permanently {
            try manager.removeItem(at: url)
        } else {
            try manager.trashItem(at: url, resultingItemURL: nil)
        }
    }
}

struct VolumeSummary: Identifiable, Hashable, Sendable {
    var id: String { path }
    let name: String
    let path: String
    let total: Int64
    let free: Int64
    let excludedFromTimeMachine: Bool?

    var usedFraction: Double {
        guard total > 0 else { return 0 }
        return Double(total - free) / Double(total)
    }
}

struct ScanReport: Sendable {
    let scannedAt: Date
    let volumes: [VolumeSummary]
    let localSnapshots: [String]
    let candidates: [CleanupCandidate]
    let warnings: [String]

    static let empty = ScanReport(
        scannedAt: .distantPast,
        volumes: [],
        localSnapshots: [],
        candidates: [],
        warnings: []
    )
}

enum ByteCount {
    static func string(_ value: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = .useAll
        formatter.countStyle = .file
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: value)
    }
}

extension Array where Element == CleanupCandidate {
    func shared(_ key: KeyPath<Element, String>) -> String? {
        guard let value = first?[keyPath: key], allSatisfy({ $0[keyPath: key] == value }) else { return nil }
        return value
    }
}
