import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var store: DecisionStore

    var body: some View {
        NavigationStack {
            List {
                let stats = store.statsForCurrentWeek()
                Section("Last 7 days") {
                    statRow("Allowed", count: stats.allowed, color: .green)
                    statRow("Labeled", count: stats.labeled, color: .orange)
                    statRow("Blocked", count: stats.blocked, color: .red)
                }
                Section {
                    Text("Review the log for any blocked call you recognize — a single tap moves the number to the allow list.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Stats")
        }
    }

    private func statRow(_ title: String, count: Int, color: Color) -> some View {
        HStack {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(title)
            Spacer()
            Text("\(count)").bold().monospacedDigit()
        }
    }
}
