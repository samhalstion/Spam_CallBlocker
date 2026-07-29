import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            DecisionLogView()
                .tabItem { Label("Log", systemImage: "list.bullet.rectangle") }
            ListsView()
                .tabItem { Label("Lists", systemImage: "person.crop.circle.badge.checkmark") }
            StatsView()
                .tabItem { Label("Stats", systemImage: "chart.bar") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}
