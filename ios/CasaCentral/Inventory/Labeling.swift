import SwiftUI

struct Labels: View {
    @Environment(Storage.self) private var storage
    let room: Room
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @Binding var group: Grouping?
    @State private var error: String?
    @State private var inspected: MediaAsset?
    @State private var deleting = false

    var body: some View {
        let _ = storage.revision
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                ForEach(Array(room.pending.enumerated()), id: \.element.id) { index, photo in
                    Button {
                        if selecting {
                            selected = selected.symmetricDifference([photo.id])
                        } else if group == nil {
                            label([photo.id])
                        }
                    } label: {
                        Thumbnail(asset: photo.asset)
                            .overlay(alignment: .topTrailing) {
                                if selecting {
                                    Image(
                                        systemName: selected.contains(photo.id)
                                            ? "checkmark.circle.fill" : "circle"
                                    )
                                    .font(.title2).symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, Color.accentColor)
                                    .background(.black.opacity(0.32), in: Circle()).padding(5)
                                }
                            }
                    }
                    .accessibilityLabel(selecting ? "Select photo \(index + 1)" : "Label photo \(index + 1)")
                    .buttonStyle(.borderless)
                    .accessibilityAddTraits(selected.contains(photo.id) ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
            if selecting {
                Button("Group as One Item", systemImage: "square.stack") { label(selected) }
                    .disabled(selected.isEmpty)
                if selected.count == 1 {
                    Button("Zoom", systemImage: "magnifyingglass") {
                        inspected = room.pending.first(where: { selected.contains($0.id) })?.asset
                    }
                }
                Menu("Move Photos", systemImage: "arrowshape.turn.up.right") {
                    Button("Room Overviews") { move(to: room, overview: true) }
                    Section("Append to item") {
                        ForEach(room.items) { item in
                            Button(item.title) { label(selected, into: item) }
                        }
                    }
                    Section("Move to room") {
                        ForEach(room.home?.rooms ?? []) { other in
                            Button(other.name) { move(to: other) }.disabled(other == room)
                        }
                    }
                }.disabled(selected.isEmpty)
                Button("Delete Selected Photos", systemImage: "trash", role: .destructive) { deleting = true }
                    .disabled(selected.isEmpty)
                    .modifier(
                        DeleteConfirmation(
                            name: selected.count == 1 ? "Photo" : "\(selected.count) Photos", showing: $deleting
                        ) {
                            try storage.remove(room.pending.filter { selected.contains($0.id) })
                            selecting = false
                            selected.removeAll()
                        })
            }
        } header: {
            HStack {
                Text("Unlabeled (\(room.pending.count))")
                Spacer()
                Button(selecting ? "Cancel" : "Select") {
                    selecting.toggle()
                    selected.removeAll()
                }
                .textCase(nil)
                .buttonStyle(.borderless)
            }
        }
        .sheet(item: $inspected) { Inspector(asset: $0) }
        .problem($error)
    }

    private func label(_ ids: Set<UUID>, into item: Belonging? = nil) {
        do {
            group = try storage.group(ids, in: room, into: item)
            selecting = false
            selected = []
        } catch { self.error = error.localizedDescription }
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
            selecting = false
            selected = []
        } catch { self.error = error.localizedDescription }
    }
}

struct ItemList: View {
    let room: Room
    @State private var editor: Belonging?
    @State private var review = false
    @State private var filter = false
    @State private var search = ""

    private var results: [Belonging] {
        room.items.filter { item in
            (!filter || !item.reviewed)
                && (search.isEmpty
                    || [item.title, item.serial, item.category, item.brand, item.modelName, item.notes].joined(
                        separator: " "
                    ).localizedStandardContains(search))
        }
    }

    var body: some View {
        Section("Items") {
            if let first = room.items.first(where: { !$0.reviewed }) {
                Button("Review Items", systemImage: "checklist") {
                    review = true
                    editor = first
                }
            }
            HStack {
                TextField("Search items", text: $search)
                Toggle("Needs review", isOn: $filter).toggleStyle(.button).font(.caption)
            }
            ForEach(results) { item in
                Button {
                    review = false
                    editor = item
                } label: {
                    HStack {
                        Thumbnail(asset: item.cover, side: 50)
                        VStack(alignment: .leading) {
                            Text(item.title).font(.headline)
                            Text(item.cents == nil ? "Price not recorded" : item.total.usd)
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: item.reviewed ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(.tint).accessibilityLabel(item.reviewed ? "Reviewed" : "Needs review")
                    }
                }.foregroundStyle(.primary)
            }
        }
        .sheet(item: $editor) { item in
            ItemEditor(item: item, next: review ? { editor = $0 } : nil).id(item.id)
        }
    }
}

struct LabelWorkspace: View {
    @State private var current: Grouping
    init(initial: Grouping) {
        _current = State(initialValue: initial)
    }
    var body: some View {
        ItemEditor(item: current.item, grouping: current, switchPhoto: { current = $0 })
            .id(current.item.id)
    }
}

struct LabelSidebar: View {
    let room: Room
    let select: (Assignment) -> Void
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 105))]) {
                    ForEach(Array(room.pending.enumerated()), id: \.element.id) { index, photo in
                        Button {
                            select(photo)
                        } label: {
                            Thumbnail(asset: photo.asset)
                        }
                        .buttonStyle(.plain).accessibilityLabel("Label photo \(index + 1)")
                    }
                }
                .padding()
            }
            .navigationTitle("Unlabeled (\(room.pending.count))")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
