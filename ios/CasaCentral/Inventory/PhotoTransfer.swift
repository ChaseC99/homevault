import SwiftUI
import UniformTypeIdentifiers

/// A drag carries local assignment IDs, never copies of the original photos.
struct PhotoTransfer: Codable, Transferable {
    let photos: Set<UUID>
    let source: UUID?
    var item: UUID?

    static let type = UTType(exportedAs: "com.carnarolisoftware.CasaCentral.photo-selection")
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: type).visibility(.ownProcess)
    }

    static func load(_ providers: [NSItemProvider], receive: @escaping @MainActor (PhotoTransfer) -> Void) -> Bool {
        guard providers.count == 1, let provider = providers.first else { return false }
        _ = provider.loadTransferable(type: Self.self) { result in
            if case .success(let transfer) = result {
                Task { @MainActor in receive(transfer) }
            }
        }
        return true
    }
}

struct RoomPhotoDrop: ViewModifier {
    @Environment(Storage.self) private var storage
    let destination: Room
    let movedSelection: () -> Void
    @State private var targeted = false
    @State private var transfer: PhotoTransfer?
    @State private var error: String?

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 3)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [PhotoTransfer.type], isTargeted: $targeted) { providers in
                PhotoTransfer.load(providers) { transfer = $0 }
            }
            .alert(
                "Move to \(destination.name)?",
                isPresented: Binding(get: { transfer != nil }, set: { if !$0 { transfer = nil } }),
                presenting: transfer
            ) { selection in
                Button("Room Photos") { move(selection, asRoomPhotos: true) }
                if selection.item != nil || selection.source != destination.id {
                    Button("Photos to Sort") { move(selection, asRoomPhotos: false) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { selection in
                if selection.item != nil {
                    Text("This removes the photo from its item. The item and its receipts stay in place.")
                } else {
                    Text("Move ^[\(selection.photos.count) selected photo](inflect: true).")
                }
            }
            .problem($error)
    }

    private func move(_ selection: PhotoTransfer, asRoomPhotos: Bool) {
        do {
            guard let source = destination.home?.rooms.first(where: { $0.id == selection.source }) else {
                throw InventoryError("Choose a room in the same property.")
            }
            let item = selection.item.flatMap { id in source.items.first { $0.id == id } }
            guard item?.id == selection.item else { throw InventoryError("The item has moved.") }
            try storage.movePhotos(selection.photos, from: source, item: item, to: destination,
                                   asRoomPhotos: asRoomPhotos)
            if item == nil { movedSelection() }
        } catch { self.error = error.localizedDescription }
    }
}
