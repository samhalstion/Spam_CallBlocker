import SwiftUI

@main
struct SpamCallBlockerApp: App {
    @StateObject private var store = DecisionStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}
