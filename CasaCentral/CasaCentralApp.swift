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
            let opened = try Storage(InventorySchema.open(memory: testing))
            #if DEBUG
                if testing && ProcessInfo.processInfo.arguments.contains("-longRoom") {
                    try opened.write {
                        let home = Home("Garden House")
                        opened.context.insert(home)
                        let room = Room("Kitchen", in: home)
                        opened.context.insert(room)
                        for n in 1...24 {
                            let item = Belonging(in: room)
                            item.name = "Plate \(n)"
                            opened.context.insert(item)
                        }
                        opened.context.insert(Room("Office", in: home))
                    }
                }
            #endif
            storage = opened
            if !testing { Task { await opened.pruneThumbnails() } }
        } catch { self.error = error.localizedDescription }
    }
}

extension Storage {
    // Clean up earlier installs and deletes interrupted by termination. Snapshot
    // the cache first so a newly captured photo cannot be mistaken for an orphan.
    func pruneThumbnails() async {
        let cached = await ThumbnailCache.shared.cachedIDs()
        guard !cached.isEmpty else { return }
        var request = FetchDescriptor<MediaAsset>()
        request.propertiesToFetch = [\.id]
        guard let assets = try? context.fetch(request) else { return }
        let live = assets.lazy.filter { !$0.originalMissing }.map(\.id)
        await ThumbnailCache.shared.remove(Array(cached.subtracting(live)))
    }
}
