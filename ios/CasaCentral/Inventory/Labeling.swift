import SwiftUI

struct PhotosToSort: View {
    let photos: [Assignment]
    let open: (UUID) -> Void

    var body: some View {
        if let first = photos.first {
            Section {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Text("Photos to Sort").font(.headline)
                        Text("\(photos.count)").font(.subheadline.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(.tint.opacity(0.1), in: Capsule())
                    }
                    .foregroundStyle(.tint)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    Spacer(minLength: 0)
                    ViewThatFits(in: .horizontal) {
                        SortThumbnails(photos: photos, limit: 3, open: open)
                        SortThumbnails(photos: photos, limit: 2, open: open)
                        SortThumbnails(photos: photos, limit: 1, open: open)
                        Color.clear.frame(width: 0, height: 0)
                    }
                    .layoutPriority(-1)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.tertiary)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .background {
                    Button { open(first.id) } label: {
                        Color.clear.contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photos to Sort")
                    .accessibilityValue("\(photos.count)")
                }
                .accessibilityElement(children: .contain)
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
            }
        }
    }
}

private struct SortThumbnails: View {
    let photos: [Assignment]
    let limit: Int
    let open: (UUID) -> Void

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(photos.prefix(limit).enumerated()), id: \.element.id) { index, photo in
                Button { open(photo.id) } label: {
                    Thumbnail(asset: photo.asset, side: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sort photo \(index + 1)")
            }
        }
        .fixedSize()
    }
}

/// Only the two explicit actions below can assign photos. Leaving discards the local selection.
struct AssignPhotos: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let room: Room
    let created: (Belonging) -> Void
    @State private var selected: Set<UUID>
    let photoID: UUID
    @State private var name = ""
    @State private var error: String?
    @State private var deleting = false

    init(room: Room, photoID: UUID, created: @escaping (Belonging) -> Void) {
        self.room = room
        self.created = created
        _selected = State(initialValue: [photoID])
        self.photoID = photoID
    }

    var body: some View {
        let photos = room.pending
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SelectionCollage(photos: photos.filter { selected.contains($0.id) })
                    .zIndex(1)
                if photos.count > 1 {
                    HStack {
                        Text("Photos for this item").font(.subheadline.bold())
                        Spacer()
                        Text("\(selected.count) selected").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 12) {
                                PhotoChoices(photos: photos, selected: $selected, side: 76)
                            }
                            .padding(4)
                        }
                        .onAppear { proxy.scrollTo(photoID, anchor: .center) }
                    }
                }
                TextField("Item name", text: $name)
                    .accessibilityLabel("Item name")
                    .submitLabel(.done)
                    .padding().background(.background, in: .rect(cornerRadius: 14))
                Button {
                    do {
                        created(try storage.createItem(named: name, photos: selected, in: room))
                    } catch { self.error = error.localizedDescription }
                } label: {
                    Text("Create Item").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .buttonStyle(AccentButtonStyle()).controlSize(.large)
                .disabled(name.trimmed.isEmpty || selected.isEmpty)
                if !room.items.isEmpty {
                    NavigationLink(value: RoomDestination.existing(selected)) {
                        Label("Add to Existing Item", systemImage: "plus.square.on.square")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                    .disabled(selected.isEmpty)
                }
            }
            .frame(maxWidth: 560).padding().frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Assign Photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("Photo Actions", systemImage: "ellipsis") {
                Button("Move to Room Overviews", systemImage: "photo.on.rectangle") {
                    move(to: room, overview: true)
                }
                if let rooms = room.home?.rooms, rooms.count > 1 {
                    Menu("Move to Room", systemImage: "arrowshape.turn.up.right") {
                        ForEach(rooms) { other in
                            Button(other.name) { move(to: other) }.disabled(other == room)
                        }
                    }
                }
                Button(
                    photos.count == 1 ? "Delete Photos" : "Delete Selected Photos",
                    systemImage: "trash", role: .destructive
                ) { deleting = true }
            }
            .disabled(selected.isEmpty)
            .modifier(
                DeleteConfirmation(
                    name: selected.count == 1 ? "Photo" : "\(selected.count) Photos", showing: $deleting
                ) {
                    try storage.remove(room.pending.filter { selected.contains($0.id) })
                    dismiss()
                })
        }
        .problem($error)
    }

    private func move(to destination: Room, overview: Bool = false) {
        guard let home = room.home, home.id == destination.home?.id else { return }
        do {
            try storage.write {
                for photo in room.pending where selected.contains(photo.id) {
                    if photo.asset?.id == room.coverID && room != destination { room.coverID = nil }
                    photo.room = destination
                    if overview { photo.purpose = Role.overview.rawValue }
                }
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// Preserve the original aspect ratio. Fanned photos can be inspected without leaving the selection.
private struct SelectionCollage: View {
    let photos: [Assignment]
    @GestureState private var zoom: Zoom?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Zoom {
        let id: UUID
        let scale: CGFloat
        let anchor: UnitPoint
    }

    var body: some View {
        GeometryReader { geometry in
            let cards = photos.suffix(4)
            let count = cards.count
            let size = geometry.size
            let width = count <= 1 ? size.width : (size.width - 32) / (1 + 0.68 * CGFloat(count - 1))
            let height = count <= 1 ? size.height - 10 : size.height - 46
            let narrowest = cards.compactMap(\.asset).map {
                height * CGFloat(max(1, $0.width)) / CGFloat(max(1, $0.height))
            }.min() ?? width
            let spacing = min(width, narrowest) * 0.68
            ZStack {
                if cards.isEmpty {
                    ContentUnavailableView("Select a photo", systemImage: "photo.on.rectangle")
                }
                ForEach(Array(cards.enumerated()), id: \.element.id) { index, photo in
                    if let asset = photo.asset {
                        let distance = CGFloat(index) - CGFloat(count - 1) / 2
                        let active = zoom?.id == photo.id
                        let angle = min(7, max(-7, distance * 7))
                        CollagePhoto(asset: asset, width: width, height: height)
                            .accessibilityLabel("Selected photo \(photos.count - count + index + 1)")
                            .scaleEffect(active ? zoom?.scale ?? 1 : 1, anchor: zoom?.anchor ?? .center)
                            .rotationEffect(.degrees(active ? 0 : angle))
                            .offset(x: active ? 0 : distance * spacing, y: abs(distance) * 5)
                            .zIndex(active ? 10 : Double(index))
                            .simultaneousGesture(
                                MagnifyGesture().updating($zoom) { value, state, _ in
                                    state = Zoom(id: photo.id, scale: min(4, max(1, value.magnification)),
                                                 anchor: value.startAnchor)
                                }
                            )
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .animation(reduceMotion ? nil : .snappy, value: photos.map(\.id))
        }
        .frame(height: 264)
    }
}

private struct CollagePhoto: View {
    let asset: MediaAsset
    let width: CGFloat
    let height: CGFloat
    @State private var image: CGImage?

    var body: some View {
        let ratio = CGFloat(max(1, asset.width)) / CGFloat(max(1, asset.height))
        let photoWidth = min(width, height * ratio)
        Color(uiColor: .secondarySystemGroupedBackground)
            .frame(width: photoWidth, height: photoWidth / ratio)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    ProgressView()
                }
            }
            .clipShape(.rect(cornerRadius: 15))
            .padding(3)
            .background(.background, in: .rect(cornerRadius: 18))
            .shadow(color: .black.opacity(0.14), radius: 6, y: 3)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .task(id: asset.id) {
                image = nil
                guard let data = asset.originalData else { return }
                let preview = await Task.detached { Original.thumbnail(data, size: 1440) }.value
                if !Task.isCancelled { image = preview }
            }
    }
}

struct PhotoChoices: View {
    let photos: [Assignment]
    @Binding var selected: Set<UUID>
    var side: CGFloat?

    var body: some View {
        ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
            let included = selected.contains(photo.id)
            Button {
                selected.formSymmetricDifference([photo.id])
            } label: {
                Thumbnail(asset: photo.asset, side: side)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: included ? "checkmark.circle.fill" : "plus.circle.fill")
                            .font(.title2).symbolRenderingMode(.palette)
                            .foregroundStyle(
                                included ? Color(uiColor: .systemBackground) : .white,
                                included ? Color.accentColor : .black.opacity(0.6)
                            )
                            .padding(5)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 11).strokeBorder(.tint, lineWidth: included ? 3 : 0)
                    }
            }
            .buttonStyle(.plain)
            .id(photo.id)
            .accessibilityLabel("Photo \(index + 1)")
            .accessibilityAddTraits(included ? .isSelected : [])
        }
    }
}

struct ExistingItemPicker: View {
    @Environment(Storage.self) private var storage
    let room: Room
    let selected: Set<UUID>
    let attached: (PhotoAddition) -> Void
    @State private var search = ""
    @State private var error: String?

    var body: some View {
        let results = ItemFilter(search: search).results(room.items)
        List {
            Section {
                ForEach(results) { item in
                    Button {
                        do {
                            attached(try storage.attach(selected, in: room, to: item))
                        } catch { self.error = error.localizedDescription }
                    } label: {
                        HStack {
                            ItemRow(item: item).foregroundStyle(.primary)
                            Text("Add")
                        }
                    }
                }
            } header: {
                Text("\(room.name) · \(selected.count) selected").textCase(nil)
            }
        }
        .overlay {
            if results.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .searchable(text: $search, prompt: "Search items")
        .navigationTitle("Add to Existing Item")
        .navigationBarTitleDisplayMode(.inline)
        .problem($error)
    }
}
