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
    @State private var scale = 1.0
    @State private var initial = 1.0

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                if let data = asset.originalData, let image = UIImage(data: data) {
                    ScrollView([.vertical, .horizontal]) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(width: geo.size.width * scale, height: geo.size.height * scale)
                            .onTapGesture(count: 2) {
                                scale = scale == 1 ? 3 : 1
                                initial = scale
                            }
                    }
                    .simultaneousGesture(
                        MagnifyGesture().onChanged { value in
                            scale = min(12, max(1, initial * value.magnification))
                        }.onEnded { _ in initial = scale })
                } else {
                    ContentUnavailableView("Original unavailable", systemImage: "photo.badge.exclamationmark")
                }
            }
            .background(.black)
            .toolbar {
                Button("Zoom", systemImage: "plus.magnifyingglass") {
                    scale = scale >= 8 ? 1 : scale * 2
                    initial = scale
                }
                Button("Done") { dismiss() }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct RoomView: View {
    @Environment(Storage.self) private var storage
    @State private var error: String?
    let room: Room
    @State private var group: Grouping?
    @State private var capture: Role?
    @State private var inspected: MediaAsset?
    @State private var removing = false

    var body: some View {
        // Inverse relationship changes alone may not invalidate the room on iOS 18.
        let _ = storage.revision
        List {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(room.total.usd).font(.title.bold())
                        Text(
                            "\(room.items.count) \(room.items.count == 1 ? "item" : "items") · \(room.pending.count) unlabeled"
                        )
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.padding(.vertical, 4)
                Button {
                    capture = .item
                } label: {
                    Label("Add Items", systemImage: "camera.fill").labelStyle(.titleAndIcon)
                        .foregroundStyle(Color(uiColor: .systemBackground)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 12, trailing: 12))
            }
            Section("Room overviews") {
                if !room.overviews.isEmpty { PhotoStrip(links: room.overviews) { inspected = $0 } }
                Button("Add Overview", systemImage: "photo.badge.plus") { capture = .overview }
            }
            if !room.pending.isEmpty {
                Labels(room: room, group: $group)
            }
            if !room.items.isEmpty {
                ItemList(room: room)
            }
        }
        .navigationTitle(room.name)
        .toolbar { RoomTools(room: room) }
        .problem($error)
        .fullScreenCover(item: $group) { grouping in LabelWorkspace(initial: grouping) }
        .fullScreenCover(item: $capture) { role in CaptureView(room: room, role: role) }
        .sheet(item: $inspected) { asset in
            Inspector(asset: asset)
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 12) {
                        Button("Set as Room Cover") {
                            do {
                                try storage.write { room.coverID = asset.id }
                                inspected = nil
                            } catch { self.error = error.localizedDescription }
                        }.buttonStyle(.borderedProminent)
                        Button("Delete Overview", role: .destructive) { removing = true }
                            .modifier(
                                DeleteConfirmation(name: "Overview", showing: $removing) {
                                    try storage.remove(room.overviews.filter { $0.asset?.id == asset.id })
                                    inspected = nil
                                })
                    }.padding()
                }
        }
    }
}

extension Role: Identifiable { var id: String { rawValue } }

struct PhotoStrip: View {
    let links: [Assignment]
    let open: (MediaAsset) -> Void
    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack {
                ForEach(links) { link in
                    Button {
                        if let asset = link.asset { open(asset) }
                    } label: {
                        Thumbnail(asset: link.asset, side: 94)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("View photo \(link.sequence + 1)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}
