import SwiftData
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
    let remaining: Int
    var next: (() -> Void)?
    @State private var choosing = false
    @State private var appended: Grouping?
    @State private var removed: RemovedPhoto?
    @State private var inspectingReceipt: Assignment?
    @State private var scanning = false
    @State private var serialImage: Original?
    @State private var serialResult: String?
    @State private var reader = ReceiptReader()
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
        item: Belonging, grouping: Grouping? = nil, remaining: Int = 0, next: (() -> Void)? = nil,
        switchPhoto: ((Grouping) -> Void)? = nil
    ) {
        self.item = item
        self.grouping = grouping
        self.remaining = remaining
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
                if let next {
                    Section {
                        HStack {
                            Text("\(remaining) left to review").font(.headline)
                            Spacer()
                            Button("Skip") { if save() { next() } }.buttonStyle(.borderless)
                        }
                        if let room = item.room { Text(room.name).foregroundStyle(.secondary) }
                    }
                }
                Section {
                    if !item.photos.isEmpty {
                        PhotoStrip(links: item.photos) { inspect = $0 }
                    }
                    if let removed {
                        Button("Undo Photo Removal", systemImage: "arrow.uturn.backward") {
                            perform {
                                try storage.restore(removed, to: item)
                                self.removed = nil
                            }
                        }
                    }
                    NamedField("Item name", text: $draft.name)
                    CategoryField(value: $draft.category)
                    Button("Add Photos", systemImage: "camera") { if save() { capture = .item } }
                    if let room = item.room, !room.pending.isEmpty {
                        Button("Choose Additional Room Photos", systemImage: "photo.on.rectangle") {
                            if save() { choosing = true }
                        }
                    }
                    if let appended, appended.photos.isSubset(of: item.photos.map(\.id)) {
                        Button("Undo Added Photos", systemImage: "arrow.uturn.backward") {
                            guard save() else { return }
                            perform {
                                try storage.undo(appended)
                                self.appended = nil
                            }
                        }
                    }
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
                if item.reviewed {
                    Button("Mark as Draft", systemImage: "circle.dashed") {
                        perform { try storage.write { item.reviewed = false } }
                    }
                }
                Attachments(
                    item: item, draft: $draft, capture: $capture, reader: reader, inspecting: $inspectingReceipt
                )
                ItemFields(
                    item: item, draft: $draft, scanning: $scanning, serialResult: $serialResult,
                    reading: serialImage != nil)
                SerialPhotos(item: item, draft: $draft)
                moveMenu
                Button("Delete Item", role: .destructive) { deleting = true }
            }
            .scrollDismissesKeyboard(.interactively)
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
                VStack(spacing: 8) {
                    if let next {
                        Button(remaining > 1 ? "Save Draft & Next" : "Save Draft & Finish") {
                            if save() { next() }
                        }
                    }
                    Button {
                        guard save(review: true) else { return }
                        if let next { next() } else { dismiss() }
                    } label: {
                        Label(
                            next == nil ? "Mark Reviewed" : remaining > 1 ? "Review & Next" : "Review & Finish",
                            systemImage: "checkmark.circle"
                        )
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                }.padding().background(.bar)
            }
            .interactiveDismissDisabled(message != nil || draft != saved)
            .onChange(of: draft) { _ = save() }
            .confirmationDialog("Discard unsaved changes?", isPresented: $discard) {
                Button("Discard Changes", role: .destructive) { dismiss() }
            }
            .sheet(item: $inspectingReceipt) { link in ReceiptPreview(link: link) }
            .sheet(item: $inspect) { asset in
                Inspector(asset: asset)
                    .safeAreaInset(edge: .bottom) {
                        VStack(spacing: 12) {
                            Button(item.cover?.id == asset.id ? "Current Cover" : "Set as Item Cover") {
                                perform {
                                    try storage.write {
                                        item.coverID = asset.id
                                        item.reviewed = false
                                    }
                                    inspect = nil
                                }
                            }.buttonStyle(.borderedProminent).disabled(item.cover?.id == asset.id)
                            Button("Delete Photo", role: .destructive) { removing = true }
                                .modifier(
                                    DeleteConfirmation(name: "Photo", showing: $removing) {
                                        guard let link = item.photos.first(where: { $0.asset?.id == asset.id })
                                        else { return }
                                        let snapshot =
                                            try asset.originalData == nil ? nil : RemovedPhoto(link, item: item)
                                        try storage.remove([link])
                                        removed = snapshot
                                        inspect = nil
                                    })
                        }.padding()
                    }
            }
            .fullScreenCover(item: $capture) { role in
                if let room = item.room {
                    CaptureView(
                        room: room, role: role, item: item,
                        receiptSaved: { link in
                            reader.read(link, storage: storage, draft: $draft)
                        })
                }
            }
            .sheet(isPresented: $choosing) {
                if let room = item.room {
                    ChooseRoomPhotos(room: room, item: item) { appended = $0 }
                }
            }
            .fullScreenCover(isPresented: $scanning) {
                if let room = item.room {
                    CaptureView(room: room, role: .item, scanSerial: { serialImage = $0 })
                }
            }
            .task(id: serialImage?.id) {
                guard let original = serialImage else { return }
                defer { serialImage = nil }
                do {
                    let text = try await Recognition.read(original.data, pdf: false)
                    serialResult = ReceiptFields.serial(text)
                    if serialResult == nil { errorText = "No clear serial number found. Try a closer photo." }
                } catch { errorText = error.localizedDescription }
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
    @Binding var scanning: Bool
    @Binding var serialResult: String?
    let reading: Bool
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
            NamedField("Store", text: $draft.store)
        }
        Section("Details") {
            NamedField("Brand", text: $draft.brand)
            NamedField("Model", text: $draft.model)
            NamedField("Serial number", text: $draft.serial).autocorrectionDisabled()
            if reading {
                ProgressView("Reading serial number…")
            } else {
                Button("Scan Serial Number", systemImage: "text.viewfinder") { scanning = true }
                if let serialResult {
                    Button("Use serial \(serialResult)") {
                        draft.serial = serialResult
                        self.serialResult = nil
                    }
                }
            }
            Picker("Condition", selection: $draft.condition) {
                Text("Not recorded").tag("")
                let choices = ["New", "Good", "Fair", "Worn"]
                ForEach(choices, id: \.self) { Text($0).tag($0) }
                if !draft.condition.isEmpty && !choices.contains(draft.condition) {
                    Text(draft.condition).tag(draft.condition)
                }
            }
            VStack(alignment: .leading) {
                Text("Notes").font(.caption).foregroundStyle(.secondary)
                TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(3...12)
            }
        }
    }
}

private struct CategoryField: View {
    @Binding var value: String
    @Query private var items: [Belonging]
    @FocusState private var focused: Bool
    @State private var choices = [String]()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NamedField("Category", text: $value).focused($focused)
                .onChange(of: focused) {
                    if focused {
                        choices = ItemFilter.categories(
                            [
                                "Furniture", "Electronics", "Appliances", "Art", "Decor",
                                "Clothing", "Jewelry", "Tools", "Other",
                            ] + items.map(\.category))
                    }
                }
            if focused {
                let query = value.trimmed
                let matches = choices.filter { query.isEmpty || $0.localizedStandardContains(query) }
                ScrollView(.horizontal) {
                    HStack {
                        if !query.isEmpty
                            && !matches.contains(where: { $0.caseInsensitiveCompare(query) == .orderedSame })
                        {
                            Button("Add \(query)", systemImage: "plus") {
                                value = query
                                focused = false
                            }
                        }
                        ForEach(matches, id: \.self) { option in
                            Button(option) {
                                value = option
                                focused = false
                            }
                        }
                    }.buttonStyle(.bordered).controlSize(.small)
                }.scrollIndicators(.hidden)
            }
        }
    }
}

private struct ChooseRoomPhotos: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let room: Room
    let item: Belonging
    let attached: (Grouping) -> Void
    @State private var selected = Set<UUID>()
    @State private var error: String?
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))]) {
                    ForEach(room.pending) { photo in
                        Button {
                            selected = selected.symmetricDifference([photo.id])
                        } label: {
                            Thumbnail(asset: photo.asset)
                                .overlay(alignment: .topTrailing) {
                                    Image(
                                        systemName: selected.contains(photo.id)
                                            ? "checkmark.circle.fill" : "circle"
                                    )
                                    .font(.title2).foregroundStyle(.white).background(
                                        .black.opacity(0.4), in: Circle()
                                    ).padding(6)
                                }
                        }.accessibilityLabel("Photo \(photo.sequence + 1)")
                            .accessibilityAddTraits(selected.contains(photo.id) ? .isSelected : [])
                    }
                }.padding()
            }
            .navigationTitle("Room Photos")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(selected.count)") {
                        do {
                            attached(try storage.group(selected, in: room, into: item))
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }.disabled(selected.isEmpty)
                }
            }.problem($error)
        }
    }
}
