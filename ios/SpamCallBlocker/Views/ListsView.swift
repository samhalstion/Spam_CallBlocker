import SwiftUI

/// Manage the allow, label, and block lists. The allow list always wins:
/// numbers on it are stripped from the other lists on save.
struct ListsView: View {
    @State private var allowList: [String] = SharedStore.allowList
    @State private var blockList: [String: String] = SharedStore.blockList
    @State private var labelList: [String: String] = SharedStore.labelList
    @State private var newNumber = ""
    @State private var newNumberTarget: Decision = .allow

    var body: some View {
        NavigationStack {
            List {
                Section("Add a number") {
                    TextField("+15551234567", text: $newNumber)
                        .keyboardType(.phonePad)
                    Picker("List", selection: $newNumberTarget) {
                        Text("Allow").tag(Decision.allow)
                        Text("Label").tag(Decision.label)
                        Text("Block").tag(Decision.block)
                    }
                    .pickerStyle(.segmented)
                    Button("Add") { add() }
                        .disabled(!newNumber.hasPrefix("+") || newNumber.count < 8)
                }

                numberSection("Allowed (never blocked)", numbers: allowList) { n in
                    allowList.removeAll { $0 == n }; persist()
                }
                numberSection("Labeled \"Likely Spam\"", numbers: labelList.keys.sorted()) { n in
                    labelList.removeValue(forKey: n); persist()
                }
                numberSection("Blocked", numbers: blockList.keys.sorted()) { n in
                    blockList.removeValue(forKey: n); persist()
                }
            }
            .navigationTitle("Lists")
        }
    }

    @ViewBuilder
    private func numberSection(_ title: String, numbers: [String], onDelete: @escaping (String) -> Void) -> some View {
        Section(title) {
            if numbers.isEmpty { Text("Empty").foregroundStyle(.tertiary) }
            ForEach(numbers, id: \.self) { number in
                Text(number)
                    .swipeActions { Button("Remove", role: .destructive) { onDelete(number) } }
            }
        }
    }

    private func add() {
        let number = newNumber.trimmingCharacters(in: .whitespaces)
        switch newNumberTarget {
        case .allow: if !allowList.contains(number) { allowList.append(number) }
        case .label: labelList[number] = "Likely Spam"
        case .block: blockList[number] = "Blocked by owner"
        }
        newNumber = ""
        persist()
    }

    private func persist() {
        // Allow list wins over the other two.
        for number in allowList {
            blockList.removeValue(forKey: number)
            labelList.removeValue(forKey: number)
        }
        SharedStore.allowList = allowList
        SharedStore.blockList = blockList
        SharedStore.labelList = labelList
        BlockListManager.reloadExtension()
    }
}
