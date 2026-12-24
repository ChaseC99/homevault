import SwiftData
import SwiftUI

@main
struct CasaCentralApp: App {
    @State private var storage: Storage?
    @State private var error: String?

    var body: some Scene {
        WindowGroup {
            if let storage {
                ContentView()
                    .environment(storage)
                    .modelContainer(storage.container)
            } else if let error {
                ContentUnavailableView {
                    Label("Inventory unavailable", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry", action: open)
                }
            } else {
                ProgressView("Opening inventory…").task { open() }
            }
        }
    }

    private func open() {
        do {
            var testing = false
            #if DEBUG
                testing = ProcessInfo.processInfo.arguments.contains("-testInventory")
            #endif
            storage = try Storage(InventoryV1.open(memory: testing))
        } catch { self.error = error.localizedDescription }
    }
}
