import SwiftUI

struct Labels: View {
    @Environment(Storage.self) private var storage
    let room: Room
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @Binding var group: Grouping?
    @Binding var last: Grouping?
    @State private var error: String?
    @State private var inspected: MediaAsset?
    @State private var deleting = false

    var body: some View {
        let _ = storage.revision
        Section {
            let single = room.pending.count == 1
            LazyVGrid(
                columns: [GridItem(single ? .flexible() : .adaptive(minimum: 90), spacing: 8)], spacing: 8
            ) {
                ForEach(Array(room.pending.enumerated()), id: \.element.id) { index, photo in
                    Button {
                        if selecting {
                            selected = selected.symmetricDifference([photo.id])
                        } else if group == nil {
                            label([photo.id])
                        }
                    } label: {
                        HStack {
                            Thumbnail(asset: photo.asset, side: single ? 90 : nil)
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
                            if single {
                                Text(selecting ? "Select photo" : "Label last photo").font(.headline)
                                Spacer()
                                if !selecting { Image(systemName: "chevron.right") }
                            }
                        }.contentShape(.rect)
                    }
                    .accessibilityLabel(selecting ? "Select photo \(index + 1)" : "Label photo \(index + 1)")
                    .buttonStyle(.borderless)
                    .accessibilityAddTraits(selected.contains(photo.id) ? .isSelected : [])
                }
            }
            .accessibilityElement(children: .contain)
            .sheet(item: $inspected) { Inspector(asset: $0) }
            .problem($error)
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
    }

    private func label(_ ids: Set<UUID>, into item: Belonging? = nil) {
        do {
            let change = try storage.group(ids, in: room, into: item)
            last = change
            if item == nil { group = change }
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

struct LabelQueue: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let room: Room
    @State private var group: Grouping?
    @State private var last: Grouping?
    @State private var editor: Belonging?
    @State private var error: String?
    @State private var completed = false

    var body: some View {
        let _ = storage.revision
        NavigationStack {
            List {
                Section {
                    Text(room.name).font(.headline)
                    if completed {
                        Label("All photos are labeled", systemImage: "checkmark.circle.fill").foregroundStyle(
                            .tint)
                    } else {
                        Text(
                            "Tap a photo to name an item. Select several to group them or add them to an existing item."
                        )
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let last, last.item.modelContext != nil, !last.item.isDeleted,
                        last.item.room?.id == room.id, last.photos.isSubset(of: last.item.photos.map(\.id))
                    {
                        Button("Undo Photo Change", systemImage: "arrow.uturn.backward") {
                            do {
                                try storage.undo(last)
                                self.last = nil
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                }
                if !room.pending.isEmpty { Labels(room: room, group: $group, last: $last) }
                if !room.items.isEmpty {
                    Section("Items (\(room.items.count))") {
                        ForEach(room.items) { item in
                            Button {
                                editor = item
                            } label: {
                                ItemRow(item: item)
                            }.foregroundStyle(.primary)
                        }
                    }
                }
            }
            .navigationTitle("Label Photos")
            .toolbar { Button("Done") { dismiss() } }
            .fullScreenCover(item: $group) { change in LabelWorkspace(initial: change, last: $last) }
            .sheet(item: $editor) { ItemEditor(item: $0) }
            .problem($error)
            .task(id: room.pending.isEmpty && group == nil && editor == nil) {
                completed = room.pending.isEmpty && group == nil && editor == nil
                guard completed else { return }
                do {
                    try await Task.sleep(for: .seconds(1.3))
                    dismiss()
                } catch {}
            }
        }
    }
}

struct LabelWorkspace: View {
    @State private var current: Grouping
    @Binding var last: Grouping?
    init(initial: Grouping, last: Binding<Grouping?>) {
        _last = last
        _current = State(initialValue: initial)
    }
    var body: some View {
        ItemEditor(
            item: current.item, grouping: current,
            switchPhoto: {
                current = $0
                last = $0
            }
        )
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
