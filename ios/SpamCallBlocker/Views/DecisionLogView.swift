import SwiftUI

/// Every classified call, newest first, with one-tap corrections. The log is
/// how the owner verifies the success criterion: zero legitimate calls
/// silently blocked.
struct DecisionLogView: View {
    @EnvironmentObject private var store: DecisionStore

    var body: some View {
        NavigationStack {
            List {
                if store.decisions.isEmpty {
                    ContentUnavailableView(
                        "No calls classified yet",
                        systemImage: "phone.badge.checkmark",
                        description: Text("Decisions from the lookup service will appear here.")
                    )
                }
                ForEach(store.decisions) { decision in
                    DecisionRow(decision: decision)
                        .swipeActions(edge: .trailing) {
                            if (decision.correctedTo ?? decision.decision) != .allow {
                                Button("Allow") { store.correct(decision, to: .allow) }
                                    .tint(.green)
                            }
                            if (decision.correctedTo ?? decision.decision) != .block {
                                Button("Block") { store.correct(decision, to: .block) }
                                    .tint(.red)
                            }
                        }
                }
            }
            .navigationTitle("Decision Log")
        }
    }
}

private struct DecisionRow: View {
    let decision: CallDecision

    private var effective: Decision { decision.correctedTo ?? decision.decision }

    private var color: Color {
        switch effective {
        case .allow: .green
        case .label: .orange
        case .block: .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(decision.number).font(.headline)
                Spacer()
                Text(effective.rawValue.capitalized)
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(color.opacity(0.15), in: Capsule())
                    .foregroundStyle(color)
            }
            Text(decision.reason)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack {
                Text(decision.timestamp, style: .relative)
                if decision.correctedTo != nil {
                    Text("· corrected by you")
                }
                Spacer()
                Text("confidence \(decision.confidence, format: .percent.precision(.fractionLength(0)))")
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}
