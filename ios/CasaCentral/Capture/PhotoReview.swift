import SwiftUI
import UniformTypeIdentifiers

/// Both entry points use the same viewer. Only item editing changes display order.
struct PhotoReview: View {
    @Environment(Storage.self) private var storage
    let photos: [Assignment]
    let room: String?
    let purpose: LocalizedStringKey
    let item: Belonging?
    let close: () -> Void
    let delete: (Assignment) throws -> Void
    @State private var selection: UUID
    @State private var confirming = false
    @State private var error: String?

    init(
        photos: [Assignment], initial: UUID, room: String? = nil,
        purpose: LocalizedStringKey = "Item photos", item: Belonging? = nil,
        close: @escaping () -> Void, delete: @escaping (Assignment) throws -> Void
    ) {
        self.photos = photos
        self.room = room
        self.purpose = purpose
        self.item = item
        self.close = close
        self.delete = delete
        _selection = State(initialValue: initial)
    }

    var body: some View {
        let index = photos.firstIndex { $0.id == selection } ?? 0
        NavigationStack {
            VStack(spacing: 12) {
                TabView(selection: $selection) {
                    ForEach(photos) { photo in
                        Tab(value: photo.id) {
                            PhotoPage(asset: photo.asset, selected: photo.id == selection,
                                      rotation: photo.previewRotation)
                        }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                if let item {
                    ScrollViewReader { proxy in
                        PhotoStrip(links: photos, selectedID: selection, side: 62, item: item) {
                            selection = $0.id
                        }
                        .onChange(of: selection, initial: true) { proxy.scrollTo(selection, anchor: .center) }
                        .onChange(of: index) { proxy.scrollTo(selection, anchor: .center) }
                    }
                    if photos.count > 1 {
                        Button(index == 0 ? "Current Cover" : "Set as Item Cover") {
                            do {
                                try storage.movePhoto(selection, onto: photos[0].id, in: item)
                            } catch { self.error = error.localizedDescription }
                        }
                        .buttonStyle(.bordered).disabled(index == 0)
                        Text("Drag thumbnails to reorder. The first photo is the cover.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                } else {
                    CaptureFilmstrip(photos: photos, selection: selection) { selection = $0.id }
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if item == nil {
                        Button("Camera", systemImage: "camera", action: close)
                    } else {
                        Button("Done", action: close)
                    }
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        if let room {
                            Text(room).font(.headline).truncationMode(.middle)
                                .accessibilityIdentifier("capture.room")
                        } else {
                            Text(purpose).font(.headline)
                        }
                        Text("\(index + 1) of \(photos.count)").font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Delete Photo", systemImage: "trash") { confirming = true }
                }
            }
            .alert("Delete Photo?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Delete Photo", role: .destructive) {
                    guard let selected = photos.first(where: { $0.id == selection }) else { return }
                    let remaining = photos.filter { $0.id != selection }
                    do {
                        try delete(selected)
                        if remaining.isEmpty {
                            close()
                        } else {
                            selection = remaining[min(index, remaining.count - 1)].id
                        }
                    } catch { self.error = error.localizedDescription }
                }
            } message: {
                Text("The original is kept only if used elsewhere.")
            }
            .problem($error)
        }
        .preferredColorScheme(.dark)
        .tint(.white)
    }
}

struct ItemPhotoDrag: ViewModifier {
    @Environment(Storage.self) private var storage
    let item: Belonging?
    let link: Assignment
    @State private var targeted = false
    @State private var error: String?

    func body(content: Content) -> some View {
        if let item {
            content
                .draggable(PhotoTransfer(photos: [link.id], source: link.room?.id, item: item.id))
                .overlay {
                    if targeted {
                        RoundedRectangle(cornerRadius: 11).strokeBorder(.white, lineWidth: 4)
                    }
                }
                .onDrop(of: [PhotoTransfer.type], isTargeted: $targeted) { providers in
                    PhotoTransfer.load(providers) { selection in
                        guard selection.item == item.id, let source = selection.photos.first else { return }
                        do {
                            try storage.movePhoto(source, onto: link.id, in: item)
                        } catch { self.error = error.localizedDescription }
                    }
                }
                .problem($error)
        } else {
            content
        }
    }
}
