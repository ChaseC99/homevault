import SwiftUI

struct RoomHeader: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let room: Room
    let itemCount: Int
    @Binding var capture: Role?
    let showPhotos: () -> Void

    var body: some View {
        let total = room.total.usd
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 10))
        VStack(spacing: 16) {
            layout {
                RoomPhotoTile(room: room, capture: $capture, showPhotos: showPhotos)
                VStack(alignment: .leading, spacing: 4) {
                    Text(room.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            Text("^[\(itemCount) item](inflect: true)")
                            Text("·").accessibilityHidden(true)
                            Text(total)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("^[\(itemCount) item](inflect: true)")
                            Text(total)
                        }
                    }
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 5)

            Button {
                capture = .item
            } label: {
                Label("Add Items", systemImage: "camera.fill")
                    .labelStyle(.titleAndIcon)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentButtonStyle())
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .frame(maxWidth: 480)
        }
        .padding(.vertical, 8)
    }
}

private struct RoomPhotoTile: View {
    let room: Room
    @Binding var capture: Role?
    let showPhotos: () -> Void
    @State private var importing = false

    var body: some View {
        let photos = room.overviews
        // Keep the picker mounted until every selected photo has been saved.
        if let cover = photos.first?.asset, !importing {
            Button(action: showPhotos) {
                Thumbnail(asset: cover, side: 62)
                    .overlay(alignment: .bottomTrailing) {
                        HStack(spacing: 3) {
                            Image(systemName: "photo.stack")
                            Text("\(photos.count)")
                        }
                        .font(.caption2.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 3)
                        .background(.black.opacity(0.68), in: Capsule()).padding(4)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Room Photos")
            .accessibilityValue("^[\(photos.count) photo](inflect: true)")
        } else {
            AddRoomPhoto(room: room, importing: $importing, capture: $capture) {
                Image(systemName: "photo.badge.plus").font(.title2)
                    .frame(width: 62, height: 62)
                    .background(.tint.opacity(0.08), in: .rect(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(.tint.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
                    .contentShape(.rect)
            }
            .frame(width: 62, height: 62)
        }
    }
}

private struct AddRoomPhoto<Content: View>: View {
    @Environment(Storage.self) private var storage
    let room: Room
    @Binding var importing: Bool
    @Binding var capture: Role?
    @ViewBuilder let label: () -> Content

    var body: some View {
        PhotoSourceMenu(loading: $importing, camera: { capture = .overview }) { photo in
            try storage.save(photo, room: room, role: .overview)
        } extra: {
            EmptyView()
        } label: {
            label()
        }
        .accessibilityLabel("Add Room Photo")
    }
}

struct RoomPhotos: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let room: Room
    let assign: (UUID) -> Void
    @State private var selectedID: UUID?
    @State private var importing = false
    @State private var capture: Role?
    @State private var error: String?

    var body: some View {
        let _ = storage.revision
        let photos = room.overviews
        let selected = photos.first { $0.id == selectedID } ?? photos.first
        VStack(spacing: 14) {
            if let selected {
                TabView(selection: Binding(get: { selected.id }, set: { selectedID = $0 })) {
                    ForEach(photos) { photo in
                        Tab(value: photo.id) {
                            PhotoPage(asset: photo.asset, selected: photo.id == selected.id)
                        }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .clipShape(.rect(cornerRadius: 16))
                .toolbar {
                    DeleteMediaMenu(name: "Room Photo", convertToItem: {
                        try storage.returnToQueue(selected)
                        assign(selected.id)
                    }) {
                        let index = photos.firstIndex(of: selected) ?? 0
                        try storage.remove([selected])
                        let remaining = room.overviews
                        if remaining.isEmpty {
                            dismiss()
                        } else {
                            selectedID = remaining[min(index, remaining.count - 1)].id
                        }
                    }
                }
                if photos.count > 1 {
                    ScrollViewReader { proxy in
                        PhotoStrip(links: photos, selectedID: selected.id, side: 72) { selectedID = $0.id }
                            .onChange(of: selected.id) { proxy.scrollTo(selected.id, anchor: .center) }
                            .onChange(of: photos.first?.id) { proxy.scrollTo(selected.id, anchor: .center) }
                    }
                    let isCover = selected.id == photos.first?.id
                    Button(
                        isCover ? "Current Cover" : "Set as Room Cover",
                        systemImage: isCover ? "checkmark" : "photo"
                    ) {
                        do {
                            try storage.write { room.coverID = selected.asset?.id }
                        } catch { self.error = error.localizedDescription }
                    }
                    .buttonStyle(AccentButtonStyle()).disabled(isCover || selected.asset == nil)
                }
            }
            AddRoomPhoto(room: room, importing: $importing, capture: $capture) {
                Label("Add Room Photo", systemImage: "photo.badge.plus")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.tint.opacity(0.1), in: Capsule())
                    .contentShape(.rect)
            }
        }
        .padding()
        .navigationTitle("Room Photos")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $capture) { role in CaptureView(room: room, role: role) }
        .problem($error)
    }
}

struct PhotoPage: View {
    let asset: MediaAsset?
    let selected: Bool
    var rotation: ScanRotation = .upright
    @State private var scale: CGFloat = 1

    var body: some View {
        if let asset {
            ZoomablePhoto(asset: asset, scale: $scale, rotation: rotation)
                .onChange(of: selected) { scale = 1 }
        } else {
            ContentUnavailableView("Original unavailable", systemImage: "photo.badge.exclamationmark")
        }
    }
}
