import SwiftUI

/// Keep edits local until the whole property form can be committed.
enum ExteriorPhoto: Identifiable {
    case stored(UUID, MediaAsset)
    case new(Original)

    static func saved(_ asset: MediaAsset) -> Self { .stored(asset.id, asset) }

    var id: UUID {
        switch self {
        case .stored(let id, _): id
        case .new(let original): original.id
        }
    }

    var data: Data? {
        switch self {
        case .stored(_, let asset): asset.modelContext != nil && !asset.isDeleted ? asset.originalData : nil
        case .new(let original): original.data
        }
    }
}

extension Storage {
    func setExteriors(_ photos: [ExteriorPhoto], on home: Home) {
        let retained = Set(photos.map(\.id))
        for asset in home.exteriors where !retained.contains(asset.id) {
            asset.exteriorPosition = nil
            if (asset.links ?? []).isEmpty { context.delete(asset) }
        }
        for (index, photo) in photos.enumerated() {
            let asset: MediaAsset
            switch photo {
            case .stored(_, let existing):
                asset = existing
            case .new(let image):
                asset = MediaAsset(
                    id: image.id, home: home, type: image.type, width: image.width,
                    height: image.height, data: image.data)
                context.insert(asset)
            }
            asset.exteriorPosition = index
        }
        home.coverID = photos.first?.id
    }
}

struct ExteriorPhotoMenu: View {
    let empty: Bool
    @Binding var loading: Bool
    let picked: (Original) throws -> Void
    @State private var camera = false

    var body: some View {
        PhotoSourceMenu(loading: $loading, camera: { camera = true }, imported: picked) {
            EmptyView()
        } label: {
            Label(empty ? "Add Cover Photo" : "Add Photos", systemImage: "photo.badge.plus")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: empty ? 84 : 44)
                .background(.tint.opacity(0.08), in: .rect(cornerRadius: 14))
                .contentShape(.rect)
        }
        .fullScreenCover(isPresented: $camera) {
            CaptureView(room: nil, singlePhoto: picked)
        }
    }
}

struct ExteriorEditor: View {
    @Binding var photos: [ExteriorPhoto]
    @Binding var coverID: UUID?
    @Binding var loading: Bool

    var body: some View {
        VStack(spacing: 10) {
            if !photos.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(photos) { photo in
                            let cover = photo.id == (coverID ?? photos.first?.id)
                            ExteriorImage(photo: photo)
                                .containerRelativeFrame(.horizontal) { width, _ in
                                    if photos.count == 1 { return width }
                                    return width >= 430 ? (width - 10) / 2 : width * 0.8
                                }
                                .clipShape(.rect(cornerRadius: 14))
                                .overlay(alignment: .topTrailing) {
                                    Button {
                                        if cover { coverID = nil }
                                        photos.removeAll { $0.id == photo.id }
                                    } label: {
                                        Image(systemName: "trash")
                                            .frame(width: 34, height: 34)
                                            .background(.black.opacity(0.62), in: Circle())
                                            .padding(6)
                                            .contentShape(.rect)
                                    }
                                    .accessibilityLabel("Delete Exterior Photo")
                                }
                                .overlay(alignment: .bottomLeading) {
                                    Button {
                                        coverID = photo.id
                                    } label: {
                                        Text(cover ? "Cover" : "Set as Cover")
                                            .font(.caption.bold())
                                            .padding(.horizontal, 10).padding(.vertical, 6)
                                            .background(.black.opacity(0.7), in: Capsule())
                                            .padding(8)
                                            .contentShape(.rect)
                                    }
                                    .accessibilityAddTraits(cover ? .isSelected : [])
                                }
                        }
                    }
                    .buttonStyle(.plain).foregroundStyle(.white)
                    .scrollTargetLayout()
                }
                .frame(height: 158)
                .scrollTargetBehavior(.viewAligned)
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
            ExteriorPhotoMenu(empty: photos.isEmpty, loading: $loading) { photos.append(.new($0)) }
        }
        .padding(.vertical, 4)
    }
}

struct ExteriorGallery: View {
    let photos: [MediaAsset]

    var body: some View {
        TabView {
            ForEach(photos) { asset in
                ExteriorImage(photo: .saved(asset))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .always : .never))
        .aspectRatio(2.1, contentMode: .fit)
        .accessibilityLabel("Exterior photos")
    }
}

private struct ExteriorImage: View {
    let photo: ExteriorPhoto
    @State private var image: CGImage?

    var body: some View {
        Color.accentColor.opacity(0.08)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
            .clipped()
            .task(id: photo.id) {
                image = nil
                guard let data = photo.data else { return }
                let result = await Task.detached { Original.thumbnail(data, size: 1440) }.value
                if !Task.isCancelled { image = result }
            }
    }
}
