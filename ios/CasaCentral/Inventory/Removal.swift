import SwiftData
import SwiftUI

extension Storage {
    func remove(_ room: Room) throws {
        try remove(room.assignments ?? []) { context.delete(room) }
    }

    func remove(_ item: Belonging) throws {
        try remove(item.links ?? []) { context.delete(item) }
    }

    func remove(_ links: [Assignment], then finish: () -> Void = {}) throws {
        let removing = Set(links.map(\.id))
        let candidates = Dictionary(grouping: links.compactMap(\.asset), by: \.id).values.compactMap(\.first)
        var retired = [UUID]()
        try write {
            for link in links {
                if link.room?.coverID == link.asset?.id { link.room?.coverID = nil }
                if link.item?.coverID == link.asset?.id { link.item?.coverID = nil }
                link.item?.reviewed = false
                context.delete(link)
            }
            for asset in candidates where asset.home?.coverID != asset.id {
                if (asset.links ?? []).allSatisfy({ removing.contains($0.id) }) {
                    retired.append(asset.id)
                    context.delete(asset)
                }
            }
            finish()
        }
        for id in retired { Task { await ThumbnailCache.shared.remove(id) } }
    }

    /// Change an exterior photo inside the property form's transaction.
    func setExterior(_ original: Original?, on home: Home) {
        let previous = home.cover
        if let original {
            let asset = MediaAsset(
                id: original.id, home: home, type: original.type, width: original.width,
                height: original.height, data: original.data)
            context.insert(asset)
            home.coverID = asset.id
        } else {
            home.coverID = nil
        }
        if let previous, (previous.links ?? []).isEmpty { context.delete(previous) }
    }
}

struct DeleteConfirmation: ViewModifier {
    let name: String
    @Binding var showing: Bool
    let action: () throws -> Void
    @State private var error: String?

    func body(content: Content) -> some View {
        content.confirmationDialog("Delete \(name)?", isPresented: $showing, titleVisibility: .visible) {
            Button("Delete \(name)", role: .destructive) {
                do { try action() } catch { self.error = error.localizedDescription }
            }
        } message: {
            Text("This permanently removes the record and any photos or receipts used only here.")
        }.problem($error)
    }
}

struct RoomTools: View {
    @Environment(Storage.self) private var storage
    let room: Room
    @State private var renaming = false
    @State private var name = ""
    @State private var error: String?
    @State private var deleting = false

    var body: some View {
        Menu("Room Options", systemImage: "ellipsis") {
            Button("Rename", systemImage: "pencil") {
                name = room.name
                renaming = true
            }
            Button("Delete Room", systemImage: "trash", role: .destructive) { deleting = true }
        }
        .alert("Rename Room", isPresented: $renaming) {
            TextField("Room name", text: $name)
            Button("Save") {
                do { try storage.write { room.name = name.trimmed } } catch {
                    self.error = error.localizedDescription
                }
            }.disabled(name.trimmed.isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .modifier(DeleteConfirmation(name: room.name, showing: $deleting) { try storage.remove(room) })
        .problem($error)
    }
}
