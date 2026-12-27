import PhotosUI
import SwiftUI

actor ThumbnailCache {
    static let shared = ThumbnailCache()
    private let folder = URL.cachesDirectory.appending(path: "Thumbnails")

    func image(id: UUID, data: Data? = nil) -> CGImage? {
        let url = folder.appending(path: "\(id)-480.jpg")
        if let disk = try? Data(contentsOf: url), let cached = Original.thumbnail(disk, size: 480) {
            return cached
        }
        guard let data, let image = Original.thumbnail(data, size: 480) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? UIImage(cgImage: image).jpegData(compressionQuality: 0.84)?.write(to: url, options: .atomic)
        return image
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder.appending(path: "\(id)-480.jpg"))
    }
}

struct Thumbnail: View {
    let asset: MediaAsset?
    var symbol = "photo"
    var side: CGFloat?
    @State private var image: CGImage?
    var body: some View {
        Color.accentColor.opacity(0.09)
            .aspectRatio(1, contentMode: .fit)
            .frame(width: side, height: side)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    Image(systemName: symbol).font(.title3).foregroundStyle(.tint)
                }
            }
            .clipShape(.rect(cornerRadius: 11))
            .contentShape(.rect)
            .accessibilityHidden(true)
            .task(id: asset?.id) {
                image = nil
                guard let asset, asset.type != "com.adobe.pdf" else { return }
                var result = await ThumbnailCache.shared.image(id: asset.id)
                if result == nil && !Task.isCancelled {
                    result = await ThumbnailCache.shared.image(id: asset.id, data: asset.originalData)
                }
                if !Task.isCancelled { image = result }
            }
    }
}

struct Inspector: View {
    @Environment(\.dismiss) private var dismiss
    let asset: MediaAsset
    var deleteName = "Photo"
    var onDelete: (() throws -> Void)?
    @State private var scale: CGFloat = 1

    var body: some View {
        NavigationStack {
            ZoomablePhoto(asset: asset, scale: $scale)
                .background(.black)
                .toolbar {
                    if let onDelete {
                        ToolbarItem(placement: .topBarLeading) {
                            DeleteMediaMenu(name: deleteName, action: onDelete)
                        }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Zoom", systemImage: "plus.magnifyingglass") {
                            scale = scale >= 8 ? 1 : scale * 2
                        }
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

struct ZoomablePhoto: View {
    let asset: MediaAsset
    @Binding var scale: CGFloat
    @GestureState private var magnification: CGFloat = 1

    var body: some View {
        GeometryReader { geo in
            if let data = asset.originalData, let image = UIImage(data: data) {
                let zoom = min(12, max(1, scale * magnification))
                ScrollView([.vertical, .horizontal]) {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(width: geo.size.width * zoom, height: geo.size.height * zoom)
                        .onTapGesture(count: 2) { scale = scale == 1 ? 3 : 1 }
                }
                // Let the room gallery handle horizontal swipes until the photo can pan.
                .scrollDisabled(zoom == 1)
                .simultaneousGesture(
                    MagnifyGesture()
                        .updating($magnification) { value, state, _ in state = value.magnification }
                        .onEnded { scale = min(12, max(1, scale * $0.magnification)) })
            } else {
                ContentUnavailableView("Original unavailable", systemImage: "photo.badge.exclamationmark")
            }
        }
    }
}

struct DeleteMediaMenu: View {
    let name: String
    var convertToItem: (() throws -> Void)?
    let action: () throws -> Void
    @State private var confirming = false
    @State private var error: String?

    var body: some View {
        Menu("More Actions", systemImage: "ellipsis") {
            if let convertToItem {
                Button("Convert to Item", systemImage: "shippingbox") {
                    do { try convertToItem() } catch { self.error = error.localizedDescription }
                }
            }
            Button("Delete \(name)", systemImage: "trash", role: .destructive) { confirming = true }
        }
        .alert("Delete \(name)?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Delete \(name)", role: .destructive) {
                do { try action() } catch { self.error = error.localizedDescription }
            }
        } message: {
            Text(
                "This removes the attachment from the inventory. The original is deleted if it isn’t used elsewhere."
            )
        }
        .problem($error)
    }
}

struct CoverImage: View {
    let asset: MediaAsset
    @State private var image: CGImage?

    var body: some View {
        Color.accentColor.opacity(0.08)
            .aspectRatio(2.25, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }.clipped()
            .task(id: asset.id) {
                image = nil
                guard let data = asset.originalData else { return }
                let result = await Task.detached { Original.thumbnail(data, size: 1440) }.value
                if !Task.isCancelled { image = result }
            }
    }
}

enum RoomDestination: Hashable {
    case photos
    case assignPhotos(UUID)
    case existing(Set<UUID>)
    case item(Belonging)
}

struct RoomView: View {
    @Environment(Storage.self) private var storage
    let room: Room
    @Binding var path: [RoomDestination]
    @Binding var readingPosition: UUID?
    let viewportCenter: CGFloat
    @State private var capture: Role?
    @State private var headerVisible = true
    @State private var appended: PhotoAddition?

    var body: some View {
        // Inverse relationship changes alone may not invalidate the room on iOS 18.
        let _ = storage.revision
        let photos = room.pending
        let items = room.items
        List {
            Section {
                RoomHeader(room: room, itemCount: items.count, capture: $capture) {
                    path.append(.photos)
                }
                .onScrollVisibilityChange { headerVisible = $0 }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if !photos.isEmpty {
                PhotosToSort(photos: photos) { path.append(.assignPhotos($0)) }
            }
            if !items.isEmpty {
                ItemList(
                    items: items,
                    readingPosition: $readingPosition, viewportCenter: viewportCenter)
            }
        }
        .listSectionSpacing(.compact)
        .contentMargins(.top, 12, for: .scrollContent)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y <= -geometry.contentInsets.top
        } action: { _, atTop in
            if atTop { readingPosition = nil }
        }
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(room.name).font(.headline).lineLimit(1)
                    .opacity(headerVisible ? 0 : 1).accessibilityHidden(headerVisible)
            }
            ToolbarItem { RoomTools(room: room) }
        }
        .navigationDestination(for: RoomDestination.self) { destination in
            switch destination {
            case .photos:
                RoomPhotos(room: room) { path = [.assignPhotos($0)] }
            case .assignPhotos(let photoID):
                AssignPhotos(room: room, photoID: photoID) { item in
                    appended = nil
                    path = [.item(item)]
                }
            case .existing(let ids):
                ExistingItemPicker(room: room, selected: ids) { addition in
                    appended = addition
                    path = [.item(addition.item)]
                }
            case .item(let item):
                ItemEditor(item: item, appended: $appended)
            }
        }
        .onChange(of: path) {
            if path.isEmpty { appended = nil }
        }
        .fullScreenCover(item: $capture) { role in CaptureView(room: room, role: role) }
    }
}

extension Role: Identifiable { var id: String { rawValue } }

struct PhotoStrip: View {
    let links: [Assignment]
    var selectedID: UUID?
    var side: CGFloat = 94
    let open: (Assignment) -> Void
    private let spacing: CGFloat = 10

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: spacing) {
                ForEach(Array(links.enumerated()), id: \.element.id) { index, link in
                    let selected = selectedID == link.id
                    Button {
                        open(link)
                    } label: {
                        Thumbnail(asset: link.asset, side: side)
                            .overlay(alignment: .bottomLeading) {
                                if index == 0 {
                                    Text("Cover").font(.caption2.bold()).foregroundStyle(.white)
                                        .padding(.horizontal, 6).padding(.vertical, 3)
                                        .background(.black.opacity(0.7), in: Capsule()).padding(5)
                                }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 11)
                                    .strokeBorder(.tint, lineWidth: selected ? 3 : 0)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label(for: index))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .id(link.id)
                }
            }
        }
        .frame(maxWidth: max(0, CGFloat(links.count) * (side + spacing) - spacing))
        .frame(height: side)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func label(for index: Int) -> Text {
        if selectedID != nil {
            return index == 0 ? Text("Room cover") : Text("Room photo \(index + 1)")
        }
        return index == 0 ? Text("View cover photo") : Text("View photo \(index + 1)")
    }
}
