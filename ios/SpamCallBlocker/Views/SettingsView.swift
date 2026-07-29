import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @State private var blockingEnabled = SharedStore.blockingEnabled
    @State private var extensionEnabled: Bool?
    @State private var reloadResult: String?
    @State private var showingImporter = false
    @State private var importSummary: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Enable blocking", isOn: $blockingEnabled)
                        .onChange(of: blockingEnabled) { _, newValue in
                            SharedStore.blockingEnabled = newValue
                            BlockListManager.reloadExtension()
                        }
                } footer: {
                    Text("Kill switch: when off, no call is ever blocked — suspect numbers only ring with a \"Likely Spam\" label.")
                }

                Section("Call Directory extension") {
                    HStack {
                        Text("Status")
                        Spacer()
                        switch extensionEnabled {
                        case .some(true): Text("Enabled").foregroundStyle(.green)
                        case .some(false): Text("Disabled").foregroundStyle(.red)
                        case .none: Text("Checking…").foregroundStyle(.secondary)
                        }
                    }
                    Button("Reload block lists") {
                        BlockListManager.reloadExtension { error in
                            reloadResult = error.map { "Failed: \($0.localizedDescription)" } ?? "Reloaded"
                        }
                    }
                    if let reloadResult {
                        Text(reloadResult).font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("If disabled, turn it on in Settings > Phone > Call Blocking & Identification.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Spam dataset") {
                    Button("Import dataset…") { showingImporter = true }
                    if let importSummary {
                        Text(importSummary).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .task {
                BlockListManager.checkEnabledStatus { extensionEnabled = $0 }
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.plainText, .commaSeparatedText]) { result in
                guard case .success(let url) = result,
                      url.startAccessingSecurityScopedResource(),
                      let text = try? String(contentsOf: url, encoding: .utf8)
                else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                let counts = BlockListManager.importDataset(from: text)
                importSummary = "Imported \(counts.blocked) blocked, \(counts.labeled) labeled."
            }
        }
    }
}
