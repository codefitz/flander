import AppKit
import Charts
import SwiftUI

struct ContentView: View {
    @ObservedObject private var watch = FolderWatch.shared
    @State private var showingModels = false
    @State private var showingWatch = false
    @State private var browserView = BrowserViewMode.list
    @State private var pieGrouping = PieGrouping.item
    @State private var pieGroup: String?
    @ObservedObject var model: AppModel

    @AppStorage("dismissedCaskOffer") private var dismissedCaskOffer = false
    @AppStorage("monthlyCaskUpdates") private var monthlyCaskUpdates = false
    @AppStorage("dismissedGuideOffer") private var dismissedGuideOffer = false
    @SceneStorage("showingFileGuide") private var showingGuide = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let directory = model.directory {
                browser(directory)
                    .inspector(isPresented: $model.showingInspector) {
                        FileInspector(items: model.entries.filter { model.inspectedIDs.contains($0.id) },
                                      model: model)
                            .inspectorColumnWidth(min: 230, ideal: 270, max: 380)
                    }
            } else if model.isScanning && model.report.scannedAt == .distantPast {
                scanningView
            } else {
                dashboard
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $showingModels) { AskModelView(item: nil, guide: model.guide) }
        .sheet(isPresented: $showingWatch) { WatchReport(watch: watch) }
        .sheet(isPresented: $model.showingPlan) {
            CleanupPlanView(model: model)
                .interactiveDismissDisabled(model.isCleaning)
        }
        .alert("Cleanup complete", isPresented: Binding(
            get: { model.cleanupResult != nil },
            set: { if !$0 { model.cleanupResult = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(model.cleanupResult ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "externaldrive.fill.badge.checkmark")
                .font(.system(size: 30))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text("Flander")
                    .font(.title2.bold())
                Text("Evidence-led storage care for your Mac")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.isScanning {
                ProgressView()
                    .controlSize(.small)
                Text("Scanning…")
                    .foregroundStyle(.secondary)
            }
            Button(watch.active ? "Watching" : "Folder watch", systemImage: watch.active ? "eye.fill" : "eye") {
                showingWatch = true
            }
            .labelStyle(.iconOnly)
            .help(watch.active ? "Watching folder · Show activity" : "Folder watch and saved reports")
            Button("File Guide", systemImage: "book") { showingGuide = true }
                .labelStyle(.iconOnly)
                .help("File Guide")
                .popover(isPresented: $showingGuide) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("File Guide").font(.headline)
                            Text("Hover over a name to see what a recognised item does and what removing it could change.")
                            ForEach([FileGuide.Indicator.reproducible, .settings, .personal, .critical], id: \.self) { indicator in
                                HStack {
                                    Circle().fill(indicator.color).frame(width: 8, height: 8)
                                    Text(indicator.explanation)
                                }
                            }
                            Text("Folders show the highest priority found inside, including hidden files. Unidentified files have no dot. Always review the contents before deleting a folder.")
                                .font(.caption)
                            Divider()
                            Button("Manage local AI models…", systemImage: "cpu") {
                                showingGuide = false
                                showingModels = true
                            }
                            Divider()
                            caskControls
                            Divider()
                            if model.guide.apps.isEmpty {
                                Text("Built-in explanations work offline. Optionally download extra hidden file associations from GitHub. No filenames are sent. Only mappings and the licence are kept.")
                                downloadButton
                            } else {
                                Text("XDG Ninja · \(model.guide.apps.count) home folder mappings")
                                ScrollView { Text(model.guide.licence).font(.caption).textSelection(.enabled) }
                                    .frame(height: 140)
                                Button("Remove XDG Ninja mappings") {
                                    dismissedGuideOffer = true
                                    model.removeGuide()
                                }
                            }
                            Link("XDG Ninja on GitHub", destination: URL(string: "https://github.com/b3nj5m1n/xdg-ninja")!)
                        }.padding()
                    }.frame(width: 380, height: 540)
                }
                .alert("Couldn’t load XDG Ninja", isPresented: Binding(
                    get: { model.guideError != nil },
                    set: { if !$0 { model.guideError = nil } }
                )) {
                    Button("OK") {}
                } message: {
                    Text((model.guideError ?? "") + " Built-in explanations are still available.")
                }
            if model.directory != nil {
                Button("Overview") { model.browse(nil) }
            }
            Button("Choose Folder…", systemImage: "folder", action: model.chooseFolder)
            Button {
                model.scan()
            } label: {
                Label(model.directory == nil ? "Scan now" : "Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isScanning)
        }
        .padding(20)
    }

    private var caskButton: some View {
        Button(model.guide.homebrew == nil ? "Download Homebrew catalogue" : "Update now") {
            Task { await model.downloadCasks() }
        }.disabled(model.loadingCasks || !model.checkedCasks)
    }

    private var caskControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Link("Homebrew Cask", destination: URL(string: "https://formulae.brew.sh/docs/api/")!)
                .font(.headline)
            if let catalogue = model.guide.homebrew {
                Text("\(catalogue.appCount) apps · \(catalogue.paths.count) paths")
                Text((catalogue.local ? "Local Homebrew cache" : "Downloaded") + " · " + catalogue.date.formatted())
                    .foregroundStyle(.secondary).font(.caption)
                Toggle("Check for updates every 30 days at launch", isOn: $monthlyCaskUpdates)
            } else {
                Text("Recognise more app folders offline. No Homebrew installation is needed.")
            }
            Text("No personal paths are sent. Matches suggest an association only. Removing the catalogue also disables automatic imports.")
                .font(.caption)
            if model.loadingCasks {
                ProgressView("Loading catalogue…").controlSize(.small)
            } else {
                VStack(alignment: .leading) {
                    caskButton
                    if model.guide.homebrew == nil {
                        Button("Check local cache") { Task { await model.prepareCasks(retry: true) } }
                            .disabled(!model.checkedCasks)
                    } else {
                        Button("Remove") {
                            dismissedCaskOffer = true
                            model.removeCasks()
                        }
                    }
                }
            }
            if let error = model.caskError { Text(error).foregroundStyle(.red).font(.caption) }
        }
    }

    private var downloadButton: some View {
        Button(model.downloadingGuide ? "Downloading…" : "Download XDG Ninja mappings") {
            Task { await model.downloadGuide() }
        }.disabled(model.downloadingGuide)
    }

    private var ownerPicker: some View {
        Picker("Owner", selection: $model.ownerFilter) {
            Text("All Owners").tag("")
            ForEach(model.availableOwners, id: \.self) { owner in
                Text(owner).tag(owner)
            }
        }
    }

    private func browser(_ directory: URL) -> some View {
        let largest = max(1, model.entries.lazy.map(\.size).max() ?? 0)
        return VStack(spacing: 0) {
            HStack {
                Button("File information", systemImage: "sidebar.right") { model.showingInspector.toggle() }
                    .labelStyle(.iconOnly).disabled(model.inspectedIDs.isEmpty)
                Button("Up", systemImage: "arrow.up") { model.browse(directory.deletingLastPathComponent()) }
                    .disabled(directory.path == "/")
                Button("Home", systemImage: "house") { model.browse(FileManager.default.homeDirectoryForCurrentUser) }
                Text(directory.path)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(directory.path)
                Spacer()
                Menu {
                    Toggle("Show Hidden", isOn: $model.showHidden)
                    Toggle("Show System Items", isOn: $model.showSystem)
                    Toggle("Show Locked", isOn: $model.showLocked)
                    Divider()
                    ownerPicker
                    Picker("Size", selection: $model.sizeFilter) {
                        ForEach(AppModel.SizeFilter.allCases, id: \.self) { size in
                            Text(size.rawValue).tag(size)
                        }
                    }
                    Picker("File Type", selection: $model.fileType) {
                        Text("All Types").tag("")
                        ForEach(model.availableTypes, id: \.self) { type in
                            Text(type).tag(type)
                        }
                    }
                    Button("Show Everything") {
                        model.showHidden = true
                        model.showSystem = true
                        model.showLocked = true
                        model.sizeFilter = .all
                        model.ownerFilter = ""
                        model.fileType = ""
                    }
                } label: {
                    Label(model.fileType.isEmpty ? "Filters" : model.fileType,
                          systemImage: model.showHidden && model.showSystem && model.showLocked && model.sizeFilter == .all && model.ownerFilter.isEmpty && model.fileType.isEmpty
                            ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
                .frame(width: 120)
                Picker("View", selection: $browserView) {
                    Label("List", systemImage: "list.bullet").tag(BrowserViewMode.list)
                    Label("Pie chart", systemImage: "chart.pie").tag(BrowserViewMode.pie)
                    Label("Treemap", systemImage: "rectangle.split.3x3").tag(BrowserViewMode.treemap)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                Picker("Sort by", selection: $model.browserSort) {
                    ForEach(AppModel.BrowserSort.allCases, id: \.self) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .fixedSize()
                if model.measuring {
                    ProgressView().controlSize(.small)
                    Text("Measuring…")
                } else {
                    Text("\(model.entries.count) items").foregroundStyle(.secondary)
                }
            }
            .padding()
            if model.checkedCasks && model.guide.homebrew == nil && !dismissedCaskOffer {
                HStack {
                    Text(model.caskError == nil ? "Identify more app folders locally. No filenames are uploaded." : "Catalogue unavailable. Open File Guide for details.")
                    Spacer()
                    if model.loadingCasks {
                        ProgressView("Downloading…").controlSize(.small)
                    } else {
                        caskButton
                        Button("Not now") { dismissedCaskOffer = true }
                    }
                }.font(.callout).padding(.horizontal).padding(.bottom, 8)
            } else if !dismissedGuideOffer && model.guide.apps.isEmpty && model.checkedCasks {
                HStack {
                    Text("Hover for file explanations. Add more app matches from GitHub?")
                    Spacer()
                    downloadButton
                    Button("Not now") { dismissedGuideOffer = true }
                        .disabled(model.downloadingGuide)
                }.font(.callout).padding(.horizontal).padding(.bottom, 8)
            }
            if browserView != .list {
                VSplitView {
                    pieChart.frame(minHeight: 180, idealHeight: 300, maxHeight: .infinity)
                    browserList(directory, largest: largest).frame(minHeight: 100)
                }
            } else {
                browserList(directory, largest: largest)
            }
            HStack {
                Text("Allocated sizes are estimates. Unreadable contents and symbolic links are skipped.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if watch.active {
                    Button("Watching · Show activity") { showingWatch = true }
                } else {
                    WatchOptions(folder: directory, presented: $showingWatch).fixedSize()
                }
            }.padding(8)
            selectionBar
        }
    }

    private func browserList(_ directory: URL, largest: Int64) -> some View {
        List(pieEntries, selection: $model.inspectedIDs) { item in
                HStack(spacing: 12) {
                    if item.selectable {
                        Toggle(item.url.lastPathComponent, isOn: Binding(
                            get: { model.selectedIDs.contains(item.id) },
                            set: { _ in model.toggle(item) }
                        ))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .disabled(model.isScanning)
                    } else {
                        Image(systemName: "lock.fill").foregroundStyle(.secondary)
                            .frame(width: 16).help("Protected or outside a cleanup location")
                    }
                    Circle()
                        .fill(item.indicator.color)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(item.indicator == .unknown)
                        .accessibilityLabel(item.indicatorLabel)
                        .help(item.indicator == .unknown ? "" : item.indicatorLabel)
                    Group {
                        if item.kind == .folder {
                            Button { model.browse(item.url) } label: {
                                Label(item.url.lastPathComponent, systemImage: "folder.fill")
                                Image(systemName: "chevron.right").font(.caption)
                            }
                            .buttonStyle(.link)
                        } else {
                            Label(item.url.lastPathComponent, systemImage: "doc")
                        }
                    }
                    .help(item.guideText(model.guide))
                    Spacer()
                    Label(item.owner, systemImage: "person")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 112, alignment: .leading)
                        .help("Owner: \(item.owner)")
                    if model.browserSort == .newest || model.browserSort == .oldest {
                        Text(item.modified?.formatted(date: .numeric, time: .shortened) ?? "—")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    if item.awaitingSize {
                        Text("…").foregroundStyle(.secondary)
                    } else {
                        if !model.measuring {
                            ProgressView(value: Double(item.size) / Double(largest))
                                .frame(width: 140)
                        }
                        Text(ByteCount.string(item.size)).monospacedDigit()
                            .frame(width: 90, alignment: .trailing)
                    }
                    Button("Reveal") { model.reveal(item) }.controlSize(.small)
                }
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.vertical, 4)
                .contextMenu {
                    if item.kind == .folder {
                        WatchOptions(folder: item.url, presented: $showingWatch)
                    }
                    Button("Reveal in Finder") { model.reveal(item) }
                    Divider()
                    Button("Copy Folder Path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(item.url.deletingLastPathComponent().path, forType: .string)
                    }
                    Button("Copy Path with Filename") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(item.url.path, forType: .string)
                    }
                    Divider()
                    Button("Move to Trash…", role: .destructive) { model.reviewForTrash(item) }
                        .disabled(!item.selectable || item.awaitingSize || model.isScanning || model.isCleaning)
                }
            }
            .id(directory)
            .onChange(of: directory) { _, _ in pieGroup = nil }
            .overlay {
                if model.entries.isEmpty && !model.loadingDirectory {
                    ContentUnavailableView(model.browseError ?? (model.availableTypes.isEmpty ? "No files or folders" : "No items match the filters"), systemImage: "folder")
                }
            }
    }

    private enum BrowserViewMode { case list, pie, treemap }
    private enum PieGrouping: String, CaseIterable {
        case item = "Item", type = "File type", owner = "Owner"

        func key(_ item: CleanupCandidate) -> String {
            switch self {
            case .item: item.id.uuidString
            case .type: item.fileType
            case .owner: item.owner
            }
        }
    }

    private struct PieSlice: Identifiable {
        let id: String
        let name: String
        let size: Double
        let item: CleanupCandidate?
    }

    private var pieEntries: [CleanupCandidate] {
        guard browserView != .list, let pieGroup else { return model.entries }
        return model.entries.filter { pieGrouping.key($0) == pieGroup }
    }

    private var pieSlices: [PieSlice] {
        let entries = pieEntries.filter { !$0.awaitingSize && $0.size > 0 }
        if pieGrouping == .item || pieGroup != nil {
            return entries.map { PieSlice(id: $0.id.uuidString, name: $0.url.lastPathComponent,
                                          size: Double($0.size), item: $0) }
        }
        let groups = Dictionary(grouping: entries, by: pieGrouping.key)
        return groups.map { key, items in
            PieSlice(id: key, name: key, size: items.reduce(0) { $0 + Double($1.size) }, item: nil)
        }.sorted { $0.size == $1.size ? $0.name < $1.name : $0.size > $1.size }
    }

    private func openSlice(_ slice: PieSlice) {
        if let item = slice.item {
            if item.kind == .folder { model.browse(item.url) }
            else { model.inspectedIDs = [item.id] }
        } else {
            pieGroup = slice.id
        }
    }

    private func pieColor(_ index: Int) -> Color {
        let colors: [Color] = [.blue, .orange, .green, .purple, .pink, .cyan, .yellow, .indigo, .mint, .red, .teal, .brown]
        return colors[index % colors.count]
    }

    private struct TreemapTile: Identifiable {
        let index: Int
        let frame: CGRect
        var id: Int { index }
    }

    private func treemapTiles(_ slices: [PieSlice], in bounds: CGRect) -> [TreemapTile] {
        let indices = slices.indices.sorted { slices[$0].size > slices[$1].size }
        var tiles: [TreemapTile] = []
        func divide(_ items: ArraySlice<Int>, _ rect: CGRect, _ total: Double) {
            guard let first = items.first, total > 0 else { return }
            if items.count == 1 {
                tiles.append(TreemapTile(index: first, frame: rect))
                return
            }
            var split = items.startIndex
            var firstTotal = 0.0
            while split < items.index(before: items.endIndex) {
                let next = slices[items[split]].size
                if firstTotal > 0 && abs(total / 2 - firstTotal) <= abs(total / 2 - firstTotal - next) { break }
                firstTotal += next
                split = items.index(after: split)
            }
            let fraction = CGFloat(firstTotal / total)
            if rect.width >= rect.height {
                let width = rect.width * fraction
                divide(items[..<split], CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height), firstTotal)
                divide(items[split...], CGRect(x: rect.minX + width, y: rect.minY, width: rect.width - width, height: rect.height), total - firstTotal)
            } else {
                let height = rect.height * fraction
                divide(items[..<split], CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: height), firstTotal)
                divide(items[split...], CGRect(x: rect.minX, y: rect.minY + height, width: rect.width, height: rect.height - height), total - firstTotal)
            }
        }
        divide(indices[...], bounds, slices.reduce(0) { $0 + $1.size })
        return tiles
    }

    private func treemap(_ slices: [PieSlice]) -> some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let tiles = treemapTiles(slices, in: CGRect(x: 0, y: 0, width: side, height: side))
            ZStack(alignment: .topLeading) {
                ForEach(tiles) { tile in
                    let slice = slices[tile.index]
                    Button { openSlice(slice) } label: {
                        ZStack {
                            Rectangle().fill(pieColor(tile.index))
                            if tile.frame.width > 65 && tile.frame.height > 28 {
                                Text(slice.name).font(.caption).lineLimit(2)
                                    .foregroundStyle(.white).padding(4)
                            }
                        }
                        .frame(width: max(0, tile.frame.width - 1), height: max(0, tile.frame.height - 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: tile.frame.midX, y: tile.frame.midY)
                    .help("\(slice.name) · \(ByteCount.string(Int64(slice.size)))")
                    .accessibilityLabel("\(slice.name), \(ByteCount.string(Int64(slice.size)))")
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var pieChart: some View {
        let slices = pieSlices
        return VStack(spacing: 8) {
            HStack {
                Picker("Group by", selection: $pieGrouping) {
                    ForEach(PieGrouping.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.fixedSize()
                .onChange(of: pieGrouping) { _, _ in pieGroup = nil }
                if let pieGroup {
                    Button("All \(pieGrouping.rawValue.lowercased())s", systemImage: "chevron.left") {
                        self.pieGroup = nil
                    }
                    Text(pieGroup).font(.headline)
                }
                Spacer()
                Text(model.measuring ? "Measured items so far" : "Allocated size of visible items")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if slices.isEmpty {
                Text(model.measuring ? "Measuring items…" : "No measured, nonzero items to chart")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 100)
            } else {
                HStack {
                    if browserView == .treemap {
                        treemap(slices)
                    } else {
                    GeometryReader { geometry in
                        let diameter = min(geometry.size.width, geometry.size.height)
                        Chart(Array(slices.enumerated()), id: \.element.id) { index, slice in
                            SectorMark(angle: .value("Size", slice.size), innerRadius: .ratio(0.35), angularInset: 1)
                                .foregroundStyle(pieColor(index))
                        }
                        .chartLegend(.hidden)
                        .frame(width: diameter, height: diameter)
                        .chartOverlay { proxy in
                            GeometryReader { chartGeometry in
                                if let plotFrame = proxy.plotFrame {
                                    let frame = chartGeometry[plotFrame]
                                    let radius = min(frame.width, frame.height) / 2
                                    Color.clear.contentShape(Rectangle())
                                        .gesture(SpatialTapGesture().onEnded { event in
                                            let x = event.location.x - frame.midX
                                            let y = event.location.y - frame.midY
                                            let distance = hypot(x, y)
                                            guard distance <= radius, distance >= radius * 0.35 else { return }
                                            var angle = atan2(x, -y)
                                            if angle < 0 { angle += 2 * .pi }
                                            let value = angle / (2 * .pi) * slices.reduce(0) { $0 + $1.size }
                                            var sum = 0.0
                                            for slice in slices {
                                                sum += slice.size
                                                if value < sum { openSlice(slice); break }
                                            }
                                        })
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .aspectRatio(1, contentMode: .fit)
                    }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(slices.enumerated()), id: \.element.id) { index, slice in
                                Button { openSlice(slice) } label: {
                                    HStack {
                                        Circle().fill(pieColor(index)).frame(width: 9, height: 9)
                                        Text(slice.name).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        Text(ByteCount.string(Int64(slice.size))).monospacedDigit()
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Text("Select an area or name to open a folder, inspect a file, or drill into a group.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.horizontal).padding(.vertical, 8)
    }

    private var scanningView: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
            Text("Mapping storage without changing anything")
                .font(.headline)
            Text("Large folders can take a little while to measure.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var dashboard: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                volumeCards
                warnings
                recommendations
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            selectionBar
        }
    }

    private var volumeCards: some View {
        HStack(spacing: 14) {
            ForEach(model.report.volumes) { volume in
                VolumeCard(volume: volume) {
                    model.browse(volume.path == "/System/Volumes/Data"
                        ? FileManager.default.homeDirectoryForCurrentUser : URL(fileURLWithPath: volume.path))
                }
            }
        }
    }

    @ViewBuilder
    private var warnings: some View {
        if !model.report.warnings.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.report.warnings, id: \.self) { warning in
                    Label(warning, systemImage: "info.circle.fill")
                        .foregroundStyle(.orange)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }


    private var recommendations: some View {
        let candidates = model.recommendations
        let expiry = model.ignored.values.min()
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recommendations")
                    .font(.title3.bold())
                Spacer()
                ownerPicker.frame(width: 200)
                if model.report.scannedAt != .distantPast {
                    Text("Scanned \(model.report.scannedAt.formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
            }

            if candidates.isEmpty {
                ContentUnavailableView(
                    "Nothing obvious to review",
                    systemImage: "checkmark.circle",
                    description: Text(!model.ownerFilter.isEmpty
                        ? "No recommendations match this owner."
                        : model.report.candidates.isEmpty
                        ? "The transparent safety rules did not find any large known candidates."
                        : "All current recommendations are ignored.")
                )
                .frame(minHeight: 240)
            } else {
                ForEach(candidates.prefix(model.recommendationLimit)) { candidate in
                    CandidateCard(
                        candidate: candidate,
                        selected: model.selectedIDs.contains(candidate.id),
                        toggle: { model.toggle(candidate) },
                        reveal: { model.reveal(candidate) },
                        ignore: { model.ignore(candidate, permanently: $0) }
                    )
                }
            }
            HStack {
                if candidates.count > model.recommendationLimit {
                    Button("Show More") { model.recommendationLimit += AppModel.pageSize }
                }
                if !model.ignored.isEmpty {
                    Button("Clear Ignored (\(model.ignored.count))") { model.clearIgnored() }
                }
            }
        }
        .task(id: expiry) {
            guard let expiry, expiry != .distantFuture else { return }
            while expiry > Date() {
                do { try await Task.sleep(for: .seconds(expiry.timeIntervalSinceNow)) }
                catch { return }
            }
            model.removeExpiredIgnores()
        }
    }

    private var selectionBar: some View {
        HStack {
            if model.selectedCandidates.isEmpty {
                Label("Select files or folders to review", systemImage: "checklist")
                    .foregroundStyle(.secondary)
            } else {
                Text("\(model.selectedCandidates.count) selected")
                    .fontWeight(.semibold)
                Text("•")
                    .foregroundStyle(.tertiary)
                Text(model.selectedCandidates.contains(where: \.awaitingSize) ? "Measuring…" : ByteCount.string(model.selectedSize))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Group {
                Button("Delete Permanently…", role: .destructive) { model.review(permanently: true) }
                Button("Review for Trash") { model.review(permanently: false) }
                    .buttonStyle(.borderedProminent)
            }
            .disabled(!model.canReview)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

private extension CleanupCandidate {
    func guideText(_ guide: FileGuide) -> String {
        let finding = guide.lookup(url, folder: kind == .folder || kind == .cache)
        let details = finding?.explanation ?? (recommendation.isEmpty
            ? "Purpose unknown. Removing this item could lose unique data."
            : recommendation)
        return details + "\n" + advice
    }

    var advice: String {
        if incomplete { return "Inspection was incomplete. Reveal in Finder to check unreadable or mounted contents." }
        if indicator == .critical && kind == .folder { return "Contains protected items. Inspect the folder in Finder." }
        if !selectable { return "Protected. Reveal in Finder to inspect." }
        if awaitingSize { return "Checking folder contents…" }
        return "Review the contents and confirm you have a copy before removal."
    }
}

private struct FileInspector: View {
    @State private var question: CleanupCandidate?
    @ObservedObject private var watch = FolderWatch.shared
    @State private var inspectID: UUID?
    @State private var details: (id: UUID, clues: [String])?
    @State private var attribution: (id: UUID, clues: [String], layers: [AppClues.Layer])?

    let items: [CleanupCandidate]
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(items.count == 1 ? "File Guide" : "Shared attributes").font(.headline)
                    Spacer()
                    Button("Close", systemImage: "xmark.circle.fill") { model.showingInspector = false }
                        .buttonStyle(.plain).labelStyle(.iconOnly).foregroundStyle(.secondary)
                }
                if let item = items.first {
                    if items.count == 1 {
                        let structural = attribution?.id == item.id ? attribution?.layers.compactMap(\.finding).first : nil
                        let finding = model.guide.lookup(item.url, folder: item.kind == .folder) ?? structural
                        Label(item.url.lastPathComponent, systemImage: item.kind.symbol).font(.title3.bold())
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Circle().fill(item.indicator == .unknown ? Color.secondary : item.indicator.color)
                                .frame(width: 9, height: 9)
                            Text(item.awaitingSize ? "Checking contents…" :
                                    item.indicator == .unknown ? (finding == nil ? "Unidentified" : "Risk unknown") : item.indicatorLabel)
                                .font(.callout)
                        }
                        if let preview = model.preview, preview.id == item.id {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Text preview").font(.caption.bold()).foregroundStyle(.secondary)
                                ScrollView {
                                    Text(verbatim: preview.text)
                                        .font(.system(.caption, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(8)
                                }
                                .frame(height: 160)
                                .id(item.id)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        Button("Ask LLM", systemImage: "cpu") { question = item }
                            .help("Use local AI to interpret the path and available app clues")
                        field("Purpose", finding?.purpose ?? "Unknown")
                        field("If removed", finding?.effect ?? "You could lose unique data.")
                        field(item.risk.rawValue, item.advice)
                        if let finding { field("Source", finding.source) }
                        Divider()
                        if let attribution, attribution.id == item.id {
                            ForEach(attribution.layers.indices, id: \.self) { index in
                                let layer = attribution.layers[index]
                                VStack(alignment: .leading, spacing: 3) {
                                    field(layer.role, layer.name)
                                    Text(layer.evidence).font(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            if !attribution.clues.isEmpty { field("App clues", attribution.clues.joined(separator: "\n")) }
                        }
                        if let summary = watch.history.first(where: { $0.folder == item.url.path }) {
                            field("Observed in this folder · " + summary.date.formatted(), summary.names.joined(separator: ", "))
                        }
                        if item.kind == .file && item.indicator != .critical {
                            if let details, details.id == item.id {
                                field("Document details", details.clues.joined(separator: "\n"))
                                Text("A viewer or export tool may differ from the original creator.").font(.caption)
                            } else if inspectID == item.id {
                                ProgressView("Inspecting…")
                            } else {
                                Button("Inspect document details") { inspectID = item.id }
                            }
                        }
                        field("Location", item.url.path)
                        if !item.awaitingSize { field("Allocated size", ByteCount.string(item.size)) }
                        if let date = item.modified { field("Modified", date.formatted()) }
                    }
                    if let type = items.shared(\.fileType) { field("File type", type) }
                    if let owner = items.shared(\.owner), owner != "Unknown" { field("Owner", owner) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding().textSelection(.enabled)
        }
        .sheet(item: $question) { item in AskModelView(item: item, guide: model.guide) }
        .onChange(of: items.map(\.id)) { inspectID = nil; details = nil }
        .task(id: inspectID) {
            guard let inspectID, let item = items.first, inspectID == item.id else { return }
            let result = await Task.detached(priority: .utility) { AppClues.inspect(item) }.value
            if !Task.isCancelled { details = (item.id, result) }
        }
        .task(id: items.count == 1 ? items.first?.id : nil) {
            guard items.count == 1, let item = items.first else { return }
            let (clues, layers) = await Task.detached(priority: .utility) {
                let folder = item.kind == .folder || item.kind == .cache
                return (AppClues.lookup(item.url, folder: folder), AppClues.layers(item.url, folder: folder))
            }.value
            if !Task.isCancelled { attribution = (item.id, clues, layers) }
        }
        .task(id: model.showingInspector && items.count == 1 ? items.first?.id : nil) {
            guard model.showingInspector, items.count == 1, let item = items.first,
                  let text = await item.textPreview(),
                  !Task.isCancelled, model.showingInspector, model.inspectedIDs == [item.id] else { return }
            model.preview = (item.id, text)
        }
    }

    private func field(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            Text(value).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct VolumeCard: View {
    let volume: VolumeSummary
    let browse: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(volume.name, systemImage: volume.name == "Hub" ? "externaldrive.fill" : "internaldrive.fill")
                    .font(.headline)
                Spacer()
                Button(volume.name == "Hub" ? "Browse Hub" : "Browse Home", action: browse)
                    .controlSize(.small)
                Text("\(Int(volume.usedFraction * 100))% used")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(volume.usedFraction > 0.9 ? .red : .secondary)
            }
            ProgressView(value: volume.usedFraction)
                .tint(volume.usedFraction > 0.9 ? .red : .blue)
            Text("\(ByteCount.string(volume.free)) free of \(ByteCount.string(volume.total))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let excluded = volume.excludedFromTimeMachine {
                Label(
                    excluded ? "Excluded from Time Machine" : "Included in Time Machine",
                    systemImage: excluded ? "exclamationmark.shield.fill" : "checkmark.shield.fill"
                )
                .font(.caption)
                .foregroundStyle(excluded ? .orange : .green)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct CandidateCard: View {
    let candidate: CleanupCandidate
    let selected: Bool
    let toggle: () -> Void
    let reveal: () -> Void
    let ignore: (Bool) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Button(action: toggle) {
                Image(systemName: candidate.selectable ? (selected ? "checkmark.circle.fill" : "circle") : "lock.circle.fill")
                    .font(.title2)
                    .foregroundStyle(candidate.selectable ? (selected ? .blue : .secondary) : .purple)
            }
            .buttonStyle(.plain)
            .disabled(!candidate.selectable)

            Image(systemName: candidate.kind.symbol)
                .font(.title2)
                .frame(width: 28)
                .foregroundStyle(color(for: candidate.risk))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(candidate.url.lastPathComponent)
                        .font(.headline)
                        .lineLimit(1)
                    Text(candidate.risk.rawValue)
                        .font(.caption.bold())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(color(for: candidate.risk).opacity(0.12), in: Capsule())
                        .foregroundStyle(color(for: candidate.risk))
                    Spacer()
                    Text(ByteCount.string(candidate.size))
                        .font(.headline.monospacedDigit())
                }
                Text(candidate.url.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Label(candidate.owner, systemImage: "person")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(candidate.recommendation)
                if candidate.kind == .cache && !candidate.selectable {
                    Text(candidate.advice).foregroundStyle(.secondary)
                }
                Label(candidate.evidence, systemImage: "doc.text.magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack {
                Button("Reveal", action: reveal)
                Menu("Ignore") {
                    Button("Ignore for 1 Month") { ignore(false) }
                    Button("Ignore Permanently") { ignore(true) }
                }
                .fixedSize()
            }
            .controlSize(.small)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(selected ? Color.blue : Color.secondary.opacity(0.16), lineWidth: selected ? 2 : 1)
        }
    }

    private func color(for risk: CandidateRisk) -> Color {
        switch risk {
        case .low: .green
        case .review: .orange
        case .protected: .purple
        }
    }
}

private struct CleanupPlanView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.permanent ? "Review permanent deletion" : "Review items for Trash")
                        .font(.title2.bold())
                    Text("\(model.selectedCandidates.count) items • \(ByteCount.string(model.selectedSize))")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(model.isCleaning)
            }

            Label(
                model.permanent
                    ? "This cannot be undone. Selected items and all folder contents, including hidden files, will be deleted immediately without going to Trash."
                    : "Entire folders, including hidden files, will move to Trash. Empty Trash in Finder to reclaim space.",
                systemImage: model.permanent ? "exclamationmark.triangle.fill" : "shield.lefthalf.filled"
            )
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((model.permanent ? Color.red : .blue).opacity(0.1), in: RoundedRectangle(cornerRadius: 10))

            HStack {
                if let usage = model.usage {
                    VStack(alignment: .leading) {
                        Text("Open files checked at \(usage.checked.formatted(date: .omitted, time: .standard))")
                        switch usage.visibility {
                        case .unavailable:
                            Text("Check unavailable. Retry before cleanup.").foregroundStyle(.red)
                        case .partial:
                            Toggle("Some results are missing. Continue with visible results only.", isOn: $model.acceptPartial)
                        case .observed:
                            Text("Only visible processes are checked. Close relevant apps first.").foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Recheck") { attempt += 1 }.disabled(model.isCleaning)
                } else {
                    ProgressView("Checking open files…")
                }
            }
            .font(.callout)

            List(model.selectedCandidates) { candidate in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label(candidate.url.lastPathComponent, systemImage: candidate.kind.symbol)
                            .fontWeight(.semibold)
                        Spacer()
                        Text(ByteCount.string(candidate.size))
                            .monospacedDigit()
                    }
                    if let usage = model.usage, usage.visibility != .unavailable {
                        if let names = usage.names(candidate) {
                            Label("Will skip · In use by " + names, systemImage: "pause.circle").foregroundStyle(.orange)
                        } else {
                            Text("No open handles observed").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(candidate.guideText(model.guide))
                        .font(.callout)
                    Text(candidate.url.path)
                        .textSelection(.enabled)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            HStack {
                Spacer()
                if model.isCleaning {
                    ProgressView(model.permanent ? "Deleting…" : "Moving to Trash…")
                } else {
                    Button(model.permanent ? "Delete Permanently" : "Move to Trash", role: .destructive) { model.removeSelection() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .disabled(!model.canRemove)
                }
            }
        }
        .task(id: attempt) { await model.checkUsage() }
        .padding(22)
        .frame(minWidth: 680, minHeight: 480)
    }
}

private extension CleanupCandidate {
    var indicatorLabel: String {
        kind == .folder
            ? "Highest priority among identified files: " + indicator.explanation + ". Other files may be unidentified."
            : indicator.explanation
    }
}

private extension FileGuide.Indicator {
    var color: Color {
        switch self {
        case .unknown: .clear
        case .reproducible: .green
        case .settings: .yellow
        case .personal: .blue
        case .critical: .red
        }
    }
}
