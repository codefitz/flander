import Foundation

enum CandidateKind: String, CaseIterable, Codable, Sendable {
    case file = "File"
    case folder = "Folder"
    case recording = "Recording"
    case installer = "Installer"
    case virtualMachine = "Virtual machine"
    case cache = "Regenerable cache"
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
    var indicator = FileGuide.Indicator.unknown
    var hidden = false
    var systemItem = false
    var fileType: String {
        if kind == .folder { return "Folders" }
        return url.pathExtension.isEmpty ? "No extension" : "." + url.pathExtension.lowercased()
    }
    let owner: String
    let modified: Date?
    let kind: CandidateKind
    let risk: CandidateRisk
    let recommendation: String
    let evidence: String
    let selectable: Bool
    private let device: UInt64?
    private let fileID: UInt64?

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

    func remove(permanently: Bool) throws {
        let manager = FileManager.default
        let attributes = try manager.attributesOfItem(atPath: url.path)
        guard selectable, let fileID, let modified, let device,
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
