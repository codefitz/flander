import AppKit
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var guide = FileGuide.saved
    @Published private(set) var downloadingGuide = false
    @Published var guideError: String?

    func downloadGuide() async {
        guard !downloadingGuide else { return }
        downloadingGuide = true
        defer { downloadingGuide = false }
        do {
            let result = try await FileGuide.download()
            UserDefaults.standard.set(try JSONEncoder().encode(result), forKey: FileGuide.key)
            guide = result
        } catch {
            guideError = error.localizedDescription
        }
    }

    func removeGuide() {
        UserDefaults.standard.removeObject(forKey: FileGuide.key)
        guide = .builtin
    }

    @Published private(set) var report = ScanReport.empty
    @Published private(set) var isScanning = false
    @Published var showingInspector = false {
        didSet { if !showingInspector { preview = nil } }
    }
    @Published var preview: (id: UUID, text: String)?
    @Published var inspectedIDs: Set<UUID> = [] {
        didSet {
            if inspectedIDs != oldValue {
                preview = nil
                showingInspector = !inspectedIDs.isEmpty
            }
        }
    }
    @Published var selectedIDs: Set<UUID> = [] {
        didSet { if directory != nil && selectedIDs != oldValue { inspectedIDs = selectedIDs } }
    }
    @Published var showingPlan = false
    @Published var cleanupResult: String?
    @Published private(set) var isCleaning = false

    enum BrowserSort: String, CaseIterable {
        case largest = "Size · Largest first"
        case smallest = "Size · Smallest first"
        case name = "Name · A–Z"
        case reverseName = "Name · Z–A"
        case type = "Type · A–Z"
        case reverseType = "Type · Z–A"
        case newest = "Date modified · Newest first"
        case oldest = "Date modified · Oldest first"

        func ordered(_ a: CleanupCandidate, _ b: CleanupCandidate) -> Bool {
            switch self {
            case .largest, .smallest:
                if a.awaitingSize != b.awaitingSize { return b.awaitingSize }
                if a.size != b.size { return self == .largest ? a.size > b.size : a.size < b.size }
            case .newest, .oldest:
                if let x = a.modified, let y = b.modified {
                    if x != y { return self == .newest ? x > y : x < y }
                } else if a.modified != b.modified { return b.modified == nil }
            case .type, .reverseType:
                let result = a.fileType.localizedStandardCompare(b.fileType)
                if result != .orderedSame { return result == (self == .type ? .orderedAscending : .orderedDescending) }
            case .name, .reverseName:
                break
            }
            return a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent)
                == (self == .reverseName ? .orderedDescending : .orderedAscending)
        }
    }

    enum SizeFilter: String, CaseIterable {
        case all = "All Sizes"
        case nonzero = "Hide 0 KB"
        case zero = "Only 0 KB"

        func includes(_ item: CleanupCandidate) -> Bool {
            switch self {
            case .all: true
            case .nonzero: item.awaitingSize || item.size > 0
            case .zero: !item.awaitingSize && item.size == 0
            }
        }
    }

    @Published var sizeFilter = SizeFilter.all { didSet { filterEntries() } }
    @Published var showHidden = true { didSet { filterEntries() } }
    @Published var showSystem = true { didSet { filterEntries() } }
    @Published var showLocked = true { didSet { filterEntries() } }
    @Published var fileType = "" { didSet { filterEntries() } }
    @Published var ownerFilter = "" {
        didSet {
            if directory == nil {
                selectedIDs.formIntersection(recommendations.map(\.id))
            } else {
                filterEntries()
            }
        }
    }
    var availableOwners: [String] {
        var owners = Set((directory == nil ? report.candidates : allEntries).map(\.owner))
        if !ownerFilter.isEmpty { owners.insert(ownerFilter) }
        return owners.sorted()
    }

    private func matchesOwner(_ item: CleanupCandidate) -> Bool {
        ownerFilter.isEmpty || item.owner == ownerFilter
    }

    private var allEntries: [CleanupCandidate] = []
    var availableTypes: [String] { Set(allEntries.map(\.fileType)).sorted() }

    private func filterEntries() {
        guard directory != nil else { return }
        entries = allEntries.filter {
            matchesOwner($0) && (showHidden || !$0.hidden) && (showSystem || !$0.systemItem) &&
            (showLocked || $0.selectable) && sizeFilter.includes($0) && (fileType.isEmpty || $0.fileType == fileType)
        }.sorted(by: browserSort.ordered)
        if !inspectedIDs.isEmpty { inspectedIDs.formIntersection(entries.map(\.id)) }
        if !selectedIDs.isEmpty { selectedIDs.formIntersection(entries.filter(\.selectable).map(\.id)) }
    }

    @Published var browserSort = BrowserSort.largest {
        didSet { entries.sort(by: browserSort.ordered) }
    }
    @Published private(set) var directory: URL?
    @Published private(set) var entries: [CleanupCandidate] = []
    @Published private(set) var measuring = false
    @Published private(set) var browseError: String?
    @Published private(set) var permanent = false
    private var sizes = FolderSizes()
    private var measurement: Task<Void, Never>?
    var loadingDirectory: Bool { measurement != nil }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = directory ?? FileManager.default.homeDirectoryForCurrentUser
        if panel.runModal() == .OK, let url = panel.url { browse(url) }
    }

    func refreshBrowser() {
        sizes = FolderSizes()
        if let directory { browse(directory) }
    }

    func browse(_ url: URL?) {
        guard !showingPlan, !isCleaning else { return }
        measurement?.cancel()
        measurement = nil
        inspectedIDs.removeAll()
        selectedIDs.removeAll()
        allEntries = []
        if directory?.path != url?.path {
            fileType = ""
            ownerFilter = ""
        }
        entries = []
        browseError = nil
        directory = url?.resolvingSymlinksInPath()
        measuring = false
        guard let directory else { return }
        measurement = Task.detached(priority: .userInitiated) { [weak self, sizes] in
            let scanner = StorageScanner()
            do {
                var rows = await sizes.applyCachedSizes(to: try scanner.contents(of: directory))
                if rows.contains(where: \.awaitingSize) {
                    await self?.display(rows, measuring: true)
                    var lastUpdate = ContinuousClock.now
                    for index in rows.indices where rows[index].awaitingSize {
                        try Task.checkCancellation()
                        let summary = try await sizes.summary(of: rows[index].url)
                        rows[index].apply(summary)
                        if lastUpdate.duration(to: .now) >= .milliseconds(250) {
                            await self?.display(rows, measuring: true)
                            lastUpdate = .now
                        }
                    }
                }
                await self?.display(rows, measuring: false)
            } catch {
                await self?.display([], measuring: false, error: error.localizedDescription)
            }
        }
    }

    private func display(_ rows: [CleanupCandidate], measuring: Bool, error: String? = nil) {
        guard !Task.isCancelled else { return }
        if !measuring { measurement = nil }
        allEntries = rows
        filterEntries()
        self.measuring = measuring
        browseError = error
    }

    var internalVolume: VolumeSummary? {
        report.volumes.first { $0.path == "/System/Volumes/Data" }
    }

    var hubVolume: VolumeSummary? {
        report.volumes.first { $0.path == "/Volumes/Hub" }
    }

    static let pageSize = 10
    @Published var recommendationLimit = AppModel.pageSize
    @Published private(set) var ignored = (UserDefaults.standard.dictionary(forKey: "ignoredRecommendations") as? [String: Date] ?? [:]) {
        didSet { UserDefaults.standard.set(ignored, forKey: "ignoredRecommendations") }
    }

    var recommendations: [CleanupCandidate] {
        let now = Date()
        return report.candidates.filter { matchesOwner($0) && (ignored[$0.url.path] ?? .distantPast) <= now }
    }

    func ignore(_ candidate: CleanupCandidate, permanently: Bool) {
        guard directory == nil, !showingPlan, !isCleaning else { return }
        selectedIDs.remove(candidate.id)
        ignored[candidate.url.path] = permanently ? .distantFuture : Calendar.current.date(byAdding: .month, value: 1, to: Date())
    }

    func clearIgnored() {
        ignored.removeAll()
    }

    func removeExpiredIgnores() {
        let now = Date()
        ignored = ignored.filter { $0.value > now }
    }

    var selectedCandidates: [CleanupCandidate] {
        (directory == nil ? recommendations : entries).filter { selectedIDs.contains($0.id) }
    }

    var canReview: Bool {
        !isScanning && !isCleaning && !selectedIDs.isEmpty && !selectedCandidates.contains(where: \.awaitingSize)
    }

    var selectedSize: Int64 {
        selectedCandidates.reduce(0) { $0 + $1.size }
    }

    func scan() {
        guard !isScanning, !isCleaning, !showingPlan else { return }
        refreshBrowser()
        isScanning = true
        selectedIDs.removeAll()
        let home = FileManager.default.homeDirectoryForCurrentUser

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                StorageScanner().scan(home: home)
            }.value
            recommendationLimit = Self.pageSize
            report = result
            isScanning = false
        }
    }

    func toggle(_ candidate: CleanupCandidate) {
        guard !isScanning, !isCleaning, !showingPlan, candidate.selectable else { return }
        if selectedIDs.contains(candidate.id) {
            selectedIDs.remove(candidate.id)
        } else {
            selectedIDs.insert(candidate.id)
        }
    }

    func review(permanently: Bool) {
        guard canReview else { return }
        permanent = permanently
        showingPlan = true
    }

    func removeSelection() {
        let permanent = permanent
        let items = selectedCandidates
        guard showingPlan, !isScanning, !isCleaning, !items.isEmpty else { return }
        isCleaning = true
        Task {
            let failures = await Task.detached(priority: .userInitiated) {
                items.compactMap { item -> String? in
                    do {
                        try item.remove(permanently: permanent)
                        return nil
                    } catch {
                        return "\(item.url.path) — \(error.localizedDescription)"
                    }
                }
            }.value
            isCleaning = false
            showingPlan = false
            scan()
            let count = "\(items.count - failures.count) of \(items.count)"
            cleanupResult = ([permanent ? "Permanently deleted \(count)." : "Moved \(count) to Trash."] + failures)
                .joined(separator: "\n\n")
        }
    }

    func reveal(_ candidate: CleanupCandidate) {
        NSWorkspace.shared.activateFileViewerSelecting([candidate.url])
    }
}
