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
    @Binding var appended: PhotoAddition?
    @State private var choosing = false
    @State private var removed: RemovedPhoto?
    @State private var inspectingScan: Assignment?
    @State private var reader = ScanReader()
    @State private var draft: ItemDraft
    @State private var saved: ItemDraft
    @State private var message: String?
    @State private var errorText: String?
    @State private var inspect: Assignment?
    @State private var capture: Role?
    @State private var discard = false
    @State private var loading = false
    @State private var removing = false
    @State private var doneHeight: CGFloat = 0

    init(item: Belonging, appended: Binding<PhotoAddition?>) {
        self.item = item
        _appended = appended
        let initial = ItemDraft(item)
        _draft = State(initialValue: initial)
        _saved = State(initialValue: initial)
    }

    var body: some View {
        let _ = storage.revision
        @Bindable var reader = reader
        ScrollViewReader { proxy in
            Form {
                Section {
                    ItemPhotos(
                        item: item, loading: $loading, inspect: $inspect,
                        camera: { if save() { capture = .item } },
                        choose: { if save() { choosing = true } }
                    )
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    if let removed {
                        Button("Undo Photo Removal", systemImage: "arrow.uturn.backward") {
                            perform {
                                try storage.restore(removed, to: item)
                                self.removed = nil
                            }
                        }
                    }
                    if let appended, appended.item == item, appended.photos.isSubset(of: item.photos.map(\.id)) {
                        Button("Undo Added Photos", systemImage: "arrow.uturn.backward") {
                            guard save() else { return }
                            perform {
                                try storage.undo(appended)
                                self.appended = nil
                            }
                        }
                    }
                    ItemNameField(name: $draft.name)
                    CategoryField(value: $draft.category)
                } footer: {
                    MissingDetails(item: item)
                }
                Section("Optional details") {
                    Attachments(
                        item: item, reader: reader, inspecting: $inspectingScan,
                        loading: $loading
                    )
                    PurchaseFields(item: item, draft: $draft, proxy: proxy)
                    SerialNumberField(
                        item: item, draft: $draft, reader: reader, inspecting: $inspectingScan, loading: $loading)
                    ProductFields(item: item, draft: $draft, proxy: proxy)
                }
            }
            .contentMargins(.top, 12, for: .scrollContent)
            .contentMargins(.bottom, 12, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.bottom, doneHeight)
        .background(Color(uiColor: .systemGroupedBackground))
        .overlay {
            VStack(spacing: 0) {
                Spacer()
                Button {
                    if save() { dismiss() }
                } label: {
                    Text("Done").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .buttonStyle(AccentButtonStyle())
                .controlSize(.large)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { doneHeight = $0 }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .safeAreaInset(edge: .top) {
            if let message {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.red)
                    .padding().frame(maxWidth: .infinity).background(.regularMaterial)
            }
        }
        .navigationTitle("Item Details")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(message != nil || loading)
        .toolbar {
            if message != nil {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back", systemImage: "chevron.backward") { discard = true }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Item Actions", systemImage: "ellipsis") {
                    moveMenu
                    Button("Remove Item", systemImage: "trash", role: .destructive) { removing = true }
                }
            }
        }
        .disabled(loading)
        .preference(key: EditorBlocked.self, value: message != nil || loading)
        .onChange(of: draft) { _ = save() }
        .confirmationDialog("Discard unsaved changes?", isPresented: $discard) {
            Button("Discard Changes", role: .destructive) { dismiss() }
        }
        .sheet(item: $inspectingScan) { link in ScanPreview(link: link) }
        .fullScreenCover(item: $inspect) { initial in
            let _ = storage.revision
            PhotoReview(photos: item.photos, initial: initial.id, item: item) {
                inspect = nil
            } delete: { link in
                let snapshot = try link.asset?.originalData == nil ? nil : RemovedPhoto(link, item: item)
                try storage.remove([link])
                removed = snapshot
            }
        }
        .fullScreenCover(item: $capture) { role in
            if let room = item.room {
                CaptureView(room: room, role: role, item: item)
            }
        }
        .fullScreenCover(item: $reader.session) { session in
            ScanFlow(session: session, item: item, draft: $draft, reader: reader)
        }
        .sheet(isPresented: $choosing) {
            if let room = item.room {
                ChooseRoomPhotos(room: room, item: item) { appended = $0 }
            }
        }
        .alert("Remove “\(item.title)”?", isPresented: $removing) {
            Button("Cancel", role: .cancel) {}
            Button("Remove Item", role: .destructive) {
                perform {
                    try storage.remove(item)
                    dismiss()
                }
            }
        } message: {
            Text("The item, receipts and label scans will be permanently deleted. Item photos return to Photos to Sort.")
        }
        .problem($errorText)
        .problem(Binding(get: { reader.error }, set: { reader.error = $0 }))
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

    private func save() -> Bool {
        guard draft != saved else {
            message = nil
            return true
        }
        do {
            let merged = try storage.saveItem(draft, to: item, since: saved)
            saved = merged
            if draft != merged { draft = merged }
            message = nil
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }
}

struct EditorBlocked: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

private struct ItemPhotos: View {
    @Environment(Storage.self) private var storage
    let item: Belonging
    @Binding var loading: Bool
    @Binding var inspect: Assignment?
    let camera: () -> Void
    let choose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if !item.photos.isEmpty {
                PhotoStrip(links: item.photos, item: item) { inspect = $0 }
            }
            PhotoSourceMenu(loading: $loading, camera: camera) { original in
                guard let room = item.room else { throw InventoryError("Room unavailable.") }
                try storage.save(original, room: room, role: .item, item: item)
            } extra: {
                if item.room?.pending.isEmpty == false {
                    Button("Photos to Sort", systemImage: "square.grid.2x2", action: choose)
                }
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill").font(.title2)
                    Text("Add Photos").font(.caption.bold())
                }
                .frame(minWidth: 94, maxWidth: item.photos.isEmpty ? .infinity : 94, minHeight: 94)
                .background(.tint.opacity(0.1), in: .rect(cornerRadius: 11))
                .contentShape(.rect)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ItemNameField: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !name.isEmpty {
                Text("Item name").font(.caption).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    .transition(.opacity.combined(with: .offset(y: 8)))
            }
            TextField("Item name", text: $name)
                .font(.title2.bold()).submitLabel(.done)
                .accessibilityLabel("Item name")
        }
        .frame(minHeight: 48, alignment: .leading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: name.isEmpty)
    }
}

struct DetailIcon: View {
    let symbol: String
    let color: Color
    @ScaledMetric(relativeTo: .body) private var side = 34

    var body: some View {
        Image(systemName: symbol)
            .font(.body.weight(.medium)).foregroundStyle(color)
            .frame(width: side, height: side)
            .background(color.opacity(0.12), in: .rect(cornerRadius: side * 0.28))
            .accessibilityHidden(true)
    }
}

struct DetailLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    let color: Color
    let summary: String

    var body: some View {
        HStack(spacing: 12) {
            DetailIcon(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).foregroundStyle(.primary)
                if !summary.isEmpty {
                    Text(summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(title))
        .accessibilityValue(summary)
    }
}

private struct PurchaseFields: View {
    let item: Belonging
    @Binding var draft: ItemDraft
    let proxy: ScrollViewProxy

    private var summary: String {
        var values = [String]()
        if item.cents != nil {
            values.append(item.total.usd)
        }
        if item.quantity > 1 {
            values.append(String(localized: "Qty \(item.quantity)"))
        }
        if !item.store.trimmed.isEmpty { values.append(item.store.trimmed) }
        if let date = CalendarField.decode(item.purchased) {
            values.append(date.formatted(date: .abbreviated, time: .omitted))
        }
        return values.joined(separator: " · ")
    }

    var body: some View {
        DisclosureGroup {
            PurchaseNumber(title: "Quantity", value: $draft.quantity, keyboard: .numberPad)
            PurchaseNumber(title: "Unit price", value: $draft.price, keyboard: .decimalPad, prompt: Text("Add price"))
            if item.cents != nil && item.quantity > 1 {
                LabeledContent("Total", value: item.total.usd)
            }
            CalendarField(label: "Purchase date", value: $draft.purchased)
            StoreField(value: $draft.store, proxy: proxy)
                .id(ScanDetail.Field.store)
        } label: {
            DetailLabel(title: "Purchase", symbol: "creditcard", color: .accentColor, summary: summary)
        }
    }
}

/// Select once on entry. A second tap can still place the cursor for a correction.
struct SelectAllField: View {
    let title: LocalizedStringKey
    @Binding var text: String
    @FocusState.Binding var editing: Bool
    var prompt: Text?
    var axis: Axis?
    @State private var selection: TextSelection?

    var body: some View {
        TextField(title, text: $text, selection: $selection, prompt: prompt, axis: axis)
            .accessibilityLabel(Text(title))
            .focused($editing)
            .onChange(of: editing) {
                selection = editing && !text.isEmpty ? TextSelection(range: text.startIndex..<text.endIndex) : nil
            }
    }
}

private struct PurchaseNumber: View {
    let title: LocalizedStringKey
    @Binding var value: String
    let keyboard: UIKeyboardType
    var prompt: Text?
    @FocusState private var editing: Bool

    var body: some View {
        HStack {
            Text(title)
            SelectAllField(title: title, text: $value, editing: $editing, prompt: prompt)
                .multilineTextAlignment(.trailing)
                .keyboardType(keyboard)
        }
        .contentShape(.rect)
        .onTapGesture { editing = true }
    }
}

private struct StoreField: View {
    @Binding var value: String
    let proxy: ScrollViewProxy
    @Query private var items: [Belonging]
    @FocusState private var focused: Bool
    @State private var stores = [String]()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NamedField("Store", text: $value, prompt: "Where did you buy it?")
                .focused($focused)
                .submitLabel(.done)
                .onChange(of: focused) {
                    // Snapshot before autosave starts updating the current item on every keystroke.
                    if focused {
                        stores = ItemFilter.distinctNames(items.map(\.store))
                        revealSuggestions()
                    }
                }
            if focused {
                let query = value.trimmed
                let matches = stores.filter { query.isEmpty || $0.localizedStandardContains(query) }
                if !matches.isEmpty {
                    ScrollView(.horizontal) {
                        LazyHStack {
                            ForEach(matches, id: \.self) { store in
                                Button(store) {
                                    value = store
                                    focused = false
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            if focused { revealSuggestions() }
        }
    }

    private func revealSuggestions() {
        if !stores.isEmpty {
            withAnimation { proxy.scrollTo(ScanDetail.Field.store, anchor: .center) }
        }
    }
}

private struct ProductFields: View {
    let item: Belonging
    @Binding var draft: ItemDraft
    let proxy: ScrollViewProxy
    @State private var showProduct = false
    @State private var showNotes = false
    @FocusState private var notesFocused: Bool

    private enum Field { case model, notes }

    var body: some View {
        DisclosureGroup(isExpanded: $showProduct) {
            NamedField("Brand", text: $draft.brand, prompt: "Enter brand")
            NamedField("Model", text: $draft.model, prompt: "Model name or number")
                .id(Field.model)
        } label: {
            DetailLabel(
                title: "Brand & model", symbol: "shippingbox", color: .indigo,
                summary: [item.brand, item.modelName].map(\.trimmed).filter { !$0.isEmpty }.joined(separator: " · ")
            )
        }
        .onChange(of: showProduct) {
            if showProduct { withAnimation { proxy.scrollTo(Field.model, anchor: .center) } }
        }
        DisclosureGroup(isExpanded: $showNotes) {
            Picker("Condition", selection: $draft.condition) {
                Text(draft.condition.isEmpty ? "Choose" : "Clear condition").tag("")
                let choices = ["New", "Good", "Fair", "Worn"]
                ForEach(choices, id: \.self) { Text($0).tag($0) }
                if !draft.condition.isEmpty && !choices.contains(draft.condition) {
                    Text(draft.condition).tag(draft.condition)
                }
            }
            VStack(alignment: .leading) {
                Text("Notes").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Notes", text: $draft.notes, prompt: Text("Add a note"), axis: .vertical)
                    .lineLimit(2...12)
                    .focused($notesFocused)
                    .accessibilityLabel("Notes")
            }
            .id(Field.notes)
        } label: {
            DetailLabel(
                title: "Condition & notes", symbol: "note.text", color: .orange,
                summary: [item.condition, item.notes].map(\.trimmed).filter { !$0.isEmpty }.joined(separator: " · ")
            )
        }
        .onChange(of: showNotes) {
            notesFocused = showNotes
            if showNotes { withAnimation { proxy.scrollTo(Field.notes, anchor: .center) } }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            // Keep the focused row visible after the keyboard has settled.
            if notesFocused { withAnimation { proxy.scrollTo(Field.notes, anchor: .center) } }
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
            HStack(spacing: 12) {
                DetailIcon(symbol: "tag.fill", color: .accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Category").font(.headline).accessibilityHidden(true)
                    TextField("Category", text: $value, prompt: Text("Choose or add a category"))
                        .focused($focused)
                        .submitLabel(.done)
                        .accessibilityLabel("Category")
                }
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
            .onTapGesture { focused = true }
            .onChange(of: focused) {
                if focused {
                    choices = ItemFilter.distinctNames(
                        [
                            "Furniture", "Electronics", "Appliances", "Art", "Decor",
                            "Home Fixtures / Equipment", "Clothing", "Jewelry", "Tools", "Other",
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
    let attached: (PhotoAddition) -> Void
    @State private var selected = Set<UUID>()
    @State private var error: String?
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))]) {
                    PhotoChoices(photos: room.pending, selected: $selected)
                }.padding()
            }
            .navigationTitle("Photos to Sort")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(selected.count)") {
                        do {
                            attached(try storage.attach(selected, in: room, to: item))
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }.disabled(selected.isEmpty)
                }
            }.problem($error)
        }
    }
}
