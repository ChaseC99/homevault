import SwiftData
import SwiftUI

extension Storage {
    func remove(_ home: Home) throws {
        guard home.modelContext == context, !home.isDeleted else {
            throw InventoryError("This property is no longer available.")
        }
        // SwiftData may only expand cascade deletes during save.
        let ids = (home.assets ?? []).map(\.id)
        try write(retiring: ids) { context.delete(home) }
    }

    func remove(_ room: Room) throws {
        try remove(room.assignments ?? []) { context.delete(room) }
    }

    /// Detach originals before deleting the item. Scan cleanup and the move back
    /// to the room's capture queue must either both succeed or both roll back.
    func remove(_ item: Belonging) throws {
        let photos = item.photos
        guard item.modelContext == context, !item.isDeleted, let room = item.room,
            photos.allSatisfy({ $0.room == room })
        else { throw InventoryError("Choose an item in this room.") }
        try remove(item.receipts + item.serialScans) {
            for photo in photos { photo.item = nil }
            context.delete(item)
        }
    }

    func remove(_ links: [Assignment], then finish: () -> Void = {}) throws {
        let removing = Set(links.map(\.id))
        let candidates = Dictionary(grouping: links.compactMap(\.asset), by: \.id).values.compactMap(\.first)
        try write {
            for link in links {
                if link.role == .overview, link.room?.coverID == link.asset?.id { link.room?.coverID = nil }
                if link.role == .item, link.item?.coverID == link.asset?.id { link.item?.coverID = nil }
                context.delete(link)
            }
            for asset in candidates where asset.home?.coverID != asset.id && asset.exteriorPosition == nil {
                if (asset.links ?? []).allSatisfy({ removing.contains($0.id) }) {
                    context.delete(asset)
                }
            }
            finish()
        }
    }
}

struct DeleteConfirmation: ViewModifier {
    let name: String
    @Binding var showing: Bool
    var contents: LocalizedStringKey = "This cannot be undone."
    let action: () throws -> Void
    @State private var error: String?

    func body(content: Content) -> some View {
        content.confirmationDialog("Delete \(name)?", isPresented: $showing, titleVisibility: .visible) {
            Button("Delete \(name)", role: .destructive) {
                do { try action() } catch { self.error = error.localizedDescription }
            }
        } message: {
            Text(contents)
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
        .modifier(
            DeleteConfirmation(
                name: room.name, showing: $deleting,
                contents: "All items, photos and receipts in this room will be removed. This cannot be undone."
            ) { try storage.remove(room) }
        )
        .problem($error)
    }
}

/// Keep one reversible removal in the open editor. The on-disk deletion is still atomic.
struct RemovedPhoto {
    let data: Original
    let position: Int
    let sequence: Int
    let cover: Bool
    let linkID: UUID

    init(_ photo: Assignment, item: Belonging) throws {
        guard let asset = photo.asset, let bytes = asset.originalData else {
            throw InventoryError("Original photo unavailable.")
        }
        data = try Original(bytes, id: asset.id)
        position = photo.position
        sequence = photo.sequence
        cover = item.coverID == asset.id
        linkID = photo.id
    }
}

extension Storage {
    func restore(_ removed: RemovedPhoto, to item: Belonging) throws {
        guard let room = item.room, let home = room.home,
            !item.photos.contains(where: { $0.id == removed.linkID })
        else { throw InventoryError("This photo cannot be restored here.") }
        try write {
            let original = removed.data
            let asset: MediaAsset
            if let shared = home.assets?.first(where: { $0.id == original.id }) {
                asset = shared
            } else {
                asset = MediaAsset(
                    id: original.id, home: home, type: original.type, width: original.width,
                    height: original.height, data: original.data)
                context.insert(asset)
            }
            let photo = Assignment(asset: asset, room: room, role: .item, sequence: removed.sequence)
            photo.id = removed.linkID
            photo.position = removed.position
            context.insert(photo)
            photo.item = item
            if removed.cover && item.coverID == nil { item.coverID = asset.id }
        }
    }
}
