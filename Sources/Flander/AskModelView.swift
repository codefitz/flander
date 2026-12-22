import SwiftUI

struct AskModelView: View {
    let item: CleanupCandidate?
    let guide: FileGuide
    @Environment(\.dismiss) private var dismiss
    @AppStorage("selectedLocalModel") private var selected = LocalModel.standard
    @State private var installed = Set(LocalModel.allCases.filter(\.installed))
    @State private var evidence = ""
    @State private var answer = ""
    @State private var error: String?
    @State private var progress: Double?
    @State private var operation: Task<Void, Never>?
    @State private var confirmRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(item == nil ? "Local models" : "Ask LLM", systemImage: "cpu").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.disabled(operation != nil)
            }
            Text("Flander uses llama.cpp on this Mac. Only model downloads need a connection. File contents and prompts are never sent to Hugging Face.")
                .foregroundStyle(.secondary)
            Picker("Model", selection: $selected) {
                ForEach(LocalModel.allCases, id: \.self) { model in
                    Text(model.label + " · " + ByteCount.string(model.size) + (installed.contains(model) ? " · Installed" : ""))
                        .tag(model)
                }
            }
            .disabled(operation != nil)
            .onChange(of: selected) { answer = ""; error = nil }
            HStack {
                Link("Model card · Apache 2.0", destination: selected.card)
                Spacer()
                if installed.contains(selected) {
                    Button("Remove model…") { confirmRemoval = true }
                        .disabled(operation != nil)
                } else if operation == nil {
                    Button("Download from Hugging Face") { start(download: true) }
                        .disabled(LocalModel.runtime == nil)
                }
            }
            if LocalModel.runtime == nil {
                Text("Install llama.cpp first. Flander looks for llama-completion in /opt/homebrew/bin, /usr/local/bin and /opt/local/bin.")
                Text("brew install llama.cpp").font(.body.monospaced()).textSelection(.enabled)
            } else {
                Text(selected == .compact ? "Smaller download. More likely to miss context." : "Recommended for identifying unfamiliar paths.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let item {
                Divider()
                Text(item.url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                if evidence.contains("Sync folder: Synology Drive") || evidence.contains(FileGuide.syncWarning) {
                    Label(FileGuide.syncWarning, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                Text("Evidence used locally").font(.subheadline.bold())
                ScrollView {
                    Text(verbatim: evidence).font(.callout.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 110)
                if !answer.isEmpty {
                    Text("Model estimate · Verify against the evidence").font(.headline)
                    ScrollView {
                        Text(verbatim: answer).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(height: 116)
                }
                Text("The model can invent details. It cannot change Flander’s risk rating or authorise removal.")
                    .font(.caption).foregroundStyle(.secondary)
                if operation == nil && installed.contains(selected) {
                    Button(answer.isEmpty ? "Identify this item" : "Ask again") { start(download: false) }
                        .disabled(evidence.isEmpty || LocalModel.runtime == nil).buttonStyle(.borderedProminent)
                }
            }
            if operation != nil {
                HStack {
                    if let progress {
                        ProgressView(value: progress) {
                            Text(progress == 1 ? "Verifying model…" : "Downloading · " + progress.formatted(.percent))
                        }
                    } else {
                        ProgressView("Verifying model and identifying item…").controlSize(.small)
                    }
                    Spacer()
                    Button("Cancel") { operation?.cancel() }
                }
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
        }
        .padding(24).frame(width: 560)
        .interactiveDismissDisabled(operation != nil)
        .onDisappear { operation?.cancel() }
        .task {
            guard let item else { return }
            evidence = await LocalModel.evidence(item: item, guide: guide)
            if !Task.isCancelled && installed.contains(selected) && LocalModel.runtime != nil && operation == nil {
                start(download: false)
            }
        }
        .confirmationDialog("Remove Flander’s copy of " + selected.label + "?", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("Remove model", role: .destructive) {
                do {
                    try selected.remove()
                    installed.remove(selected)
                    answer = ""
                    error = nil
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func start(download: Bool) {
        guard operation == nil else { return }
        let model = selected
        answer = ""
        error = nil
        progress = download ? 0 : nil
        operation = Task {
            defer { operation = nil; progress = nil }
            do {
                if download {
                    try await model.install(to: model.file) { amount in
                        Task { @MainActor in
                            if progress != nil { progress = max(progress ?? 0, amount) }
                        }
                    }
                    installed.insert(model)
                } else {
                    answer = try await model.answer(evidence, modelFile: model.file)
                }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}
