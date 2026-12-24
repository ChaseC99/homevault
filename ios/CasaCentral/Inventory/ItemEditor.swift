import SwiftUI

struct CalendarField: View {
    let label: LocalizedStringKey
    @Binding var value: String
    static func encode(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    static func decode(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar(identifier: .gregorian).date(
            from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    var body: some View {
        if value.isEmpty {
            Button {
                value = Self.encode(.now)
            } label: {
                Label(label, systemImage: "calendar.badge.plus")
            }
        } else {
            HStack {
                DatePicker(
                    label,
                    selection: Binding(get: { Self.decode(value) ?? .now }, set: { value = Self.encode($0) }),
                    displayedComponents: .date)
                Button("Clear date", systemImage: "xmark.circle.fill") { value = "" }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
        }
    }
}

struct ItemEditor: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let item: Belonging
    var grouping: Grouping?
    var next: ((Belonging) -> Void)?
    var switchPhoto: ((Grouping) -> Void)?
    @State private var draft: ItemDraft
    @State private var saved: ItemDraft
    @State private var message: String?
    @State private var errorText: String?
    @State private var inspect: MediaAsset?
    @State private var capture: Role?
    @State private var discard = false
    @State private var deleting = false
    @State private var removing = false

    init(
        item: Belonging, grouping: Grouping? = nil, next: ((Belonging) -> Void)? = nil,
        switchPhoto: ((Grouping) -> Void)? = nil
    ) {
        self.item = item
        self.grouping = grouping
        self.next = next
        self.switchPhoto = switchPhoto
        _draft = State(initialValue: ItemDraft(item))
        _saved = State(initialValue: ItemDraft(item))
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                if let switchPhoto, let room = item.room, proxy.size.width >= 740, !room.pending.isEmpty {
                    LabelSidebar(room: room) { photo in
                        guard save() else { return }
                        perform { switchPhoto(try storage.group([photo.id], in: room)) }
                    }
                    .frame(width: min(360, proxy.size.width * 0.37))
                    Divider()
                }
                editor
            }
        }
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Section {
                    if !item.photos.isEmpty {
                        PhotoStrip(links: item.photos) { inspect = $0 }
                    }
                    TextField("Item name", text: $draft.name)
                    HStack {
                        TextField("Category", text: $draft.category)
                        Menu("Suggestions", systemImage: "list.bullet") {
                            ForEach(
                                [
                                    "Furniture", "Electronics", "Appliances", "Art", "Clothing", "Jewelry",
                                    "Tools", "Other",
                                ], id: \.self
                            ) { value in
                                Button(value) { draft.category = value }
                            }
                        }.labelStyle(.iconOnly)
                    }
                    Button("Add Photos", systemImage: "camera") { capture = .item }
                    if let grouping, grouping.photos.isSubset(of: item.photos.map(\.id)) {
                        Button("Undo Grouping", systemImage: "arrow.uturn.backward") {
                            guard save() else { return }
                            perform {
                                try storage.undo(grouping)
                                dismiss()
                            }
                        }
                    }
                } footer: {
                    if let message {
                        Text(message).foregroundStyle(.red)
                    } else if item.reviewed {
                        Label("Reviewed", systemImage: "checkmark.circle.fill")
                    } else {
                        Text("Draft saved on this device")
                    }
                }
                ItemFields(item: item, draft: $draft)
                Attachments(item: item, draft: $draft, capture: $capture)
                moveMenu
                Button("Delete Item", role: .destructive) { deleting = true }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { if save() { dismiss() } else { discard = true } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if save() { dismiss() } }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    guard save(review: true) else { return }
                    if let next, let candidate = item.room?.items.first(where: { !$0.reviewed }) {
                        next(candidate)
                    } else {
                        dismiss()
                    }
                } label: {
                    Label(next != nil ? "Review & Next" : "Mark Reviewed", systemImage: "checkmark.circle")
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .padding().background(.bar)
            }
            .interactiveDismissDisabled(message != nil || draft != saved)
            .onChange(of: draft) { _ = save() }
            .confirmationDialog("Discard unsaved changes?", isPresented: $discard) {
                Button("Discard Changes", role: .destructive) { dismiss() }
            }
            .sheet(item: $inspect) { asset in
                Inspector(asset: asset)
                    .safeAreaInset(edge: .bottom) {
                        VStack(spacing: 12) {
                            Button("Set as Item Cover") {
                                perform {
                                    try storage.write {
                                        item.coverID = asset.id
                                        item.reviewed = false
                                    }
                                    inspect = nil
                                }
                            }.buttonStyle(.borderedProminent)
                            Button("Delete Photo", role: .destructive) { removing = true }
                                .modifier(
                                    DeleteConfirmation(name: "Photo", showing: $removing) {
                                        try storage.remove(item.photos.filter { $0.asset?.id == asset.id })
                                        inspect = nil
                                    })
                        }.padding()
                    }
            }
            .fullScreenCover(item: $capture) { role in
                if let room = item.room { CaptureView(room: room, role: role, item: item) }
            }
            .modifier(
                DeleteConfirmation(name: item.title, showing: $deleting) {
                    try storage.remove(item)
                    dismiss()
                }
            )
            .problem($errorText)
        }
    }

    private var moveMenu: some View {
        Menu("Move to Room", systemImage: "arrowshape.turn.up.right") {
            ForEach(item.room?.home?.rooms ?? []) { destination in
                Button(destination.name) { move(destination) }.disabled(destination.id == item.room?.id)
            }
        }
    }

    private func move(_ room: Room) {
        guard save() else { return }
        perform {
            try storage.move(item, to: room)
            dismiss()
        }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { errorText = error.localizedDescription }
    }

    private func save(review: Bool = false) -> Bool {
        guard draft != saved || review else {
            message = nil
            return true
        }
        do {
            try storage.write {
                if draft != saved { try draft.apply(to: item) }
                if review { item.reviewed = true }
            }
            saved = draft
            message = nil
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }
}

private struct ItemFields: View {
    let item: Belonging
    @Binding var draft: ItemDraft
    var body: some View {
        Section("Purchase") {
            HStack {
                Text("Quantity")
                TextField("Quantity", text: $draft.quantity).multilineTextAlignment(.trailing).keyboardType(
                    .numberPad)
            }
            HStack {
                Text("Unit price")
                TextField("Not recorded", text: $draft.price).multilineTextAlignment(.trailing)
                    .keyboardType(.decimalPad).accessibilityLabel("Unit price")
            }
            LabeledContent("Total", value: item.cents == nil ? "Not recorded" : item.total.usd)
            CalendarField(label: "Purchase date", value: $draft.purchased)
            TextField("Store", text: $draft.store)
        }
        Section("Details") {
            TextField("Brand", text: $draft.brand)
            TextField("Model", text: $draft.model)
            TextField("Serial number", text: $draft.serial).autocorrectionDisabled()
            TextField("Condition", text: $draft.condition)
            TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(3...12)
        }
    }
}
