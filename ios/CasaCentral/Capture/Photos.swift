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

struct RoomView: View {
    @Environment(Storage.self) private var storage
    @State private var error: String?
    let room: Room
    @Binding var readingPosition: UUID?
    let viewportCenter: CGFloat
    @State private var labeling = false
    @State private var editor: Belonging?
    @State private var reviewing = false
    @State private var capture: Role?
    @State private var inspected: MediaAsset?
    @State private var removing = false

    var body: some View {
        // Inverse relationship changes alone may not invalidate the room on iOS 18.
        let _ = storage.revision
        List {
            Section {
                if let cover = room.cover { CoverImage(asset: cover).listRowInsets(EdgeInsets()) }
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
            if !room.pending.isEmpty {
                Button {
                    labeling = true
                } label: {
                    HStack {
                        HStack(spacing: -12) {
                            ForEach(room.pending.prefix(3)) { photo in
                                Thumbnail(asset: photo.asset, side: 42)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11).stroke(.background, lineWidth: 2))
                            }
                        }
                        Spacer()
                        Text("Label \(room.pending.count) \(room.pending.count == 1 ? "Photo" : "Photos")")
                            .bold()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }
            }
            Section("Room overviews (\(room.overviews.count))") {
                if !room.overviews.isEmpty { PhotoStrip(links: room.overviews) { inspected = $0 } }
                Button("Add Overview", systemImage: "photo.badge.plus") { capture = .overview }
            }
            if !room.items.isEmpty {
                ItemList(
                    room: room, editor: $editor, reviewing: $reviewing,
                    readingPosition: $readingPosition, viewportCenter: viewportCenter)
            }
        }
        .listSectionSpacing(.compact)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y <= -geometry.contentInsets.top
        } action: { _, atTop in
            if atTop { readingPosition = nil }
        }
        .navigationTitle(room.name)
        .toolbar { RoomTools(room: room) }
        .problem($error)
        .sheet(item: $editor) { ItemEditor(item: $0) }
        .sheet(isPresented: $reviewing) { ReviewSession(items: room.items) }
        .fullScreenCover(isPresented: $labeling) { LabelQueue(room: room) }
        .fullScreenCover(item: $capture) { role in
            if role == .item { CaptureFlow(room: room) } else { CaptureView(room: room, role: role) }
        }
        .sheet(item: $inspected) { asset in
            Inspector(asset: asset)
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 12) {
                        Button(room.cover?.id == asset.id ? "Current Cover" : "Set as Room Cover") {
                            do {
                                try storage.write { room.coverID = asset.id }
                                inspected = nil
                            } catch { self.error = error.localizedDescription }
                        }.buttonStyle(.borderedProminent).disabled(room.cover?.id == asset.id)
                        Button("Move to Item Photos", systemImage: "photo.on.rectangle") {
                            guard let link = room.overviews.first(where: { $0.asset?.id == asset.id }) else {
                                return
                            }
                            do {
                                try storage.returnToQueue(link)
                                inspected = nil
                            } catch { self.error = error.localizedDescription }
                        }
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
                            .overlay(alignment: .bottomLeading) {
                                if links.first?.id == link.id {
                                    Text("Cover").font(.caption2.bold()).foregroundStyle(.white)
                                        .padding(.horizontal, 6).padding(.vertical, 3)
                                        .background(.black.opacity(0.7), in: Capsule()).padding(5)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        links.first?.id == link.id ? "View cover photo" : "View photo \(link.sequence + 1)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}
