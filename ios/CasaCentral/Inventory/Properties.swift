import SwiftData
import SwiftUI

struct PropertyForm: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    var first = false
    var home: Home?
    var saved: (UUID) -> Void
    @State private var name = ""
    @State private var start = ""
    @State private var end = ""
    @State private var loaded = false
    @State private var photo: Original?
    @State private var clearCover = false
    @State private var loading = false
    @State private var deleting = false
    @State private var address = ""
    @State private var client = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NamedField("Property name", text: $name, prompt: "Enter a property name")
                    AddressField(address: $address)
                } footer: {
                    if first { Text("Properties don’t sync between devices.") }
                }
                Section("Exterior") {
                    if let data = photo?.data ?? (clearCover ? nil : home?.cover?.originalData),
                        let image = Original.thumbnail(data, size: 640)
                    {
                        Image(decorative: image, scale: 1).resizable().scaledToFit().frame(maxHeight: 150)
                        Button("Remove Photo", role: .destructive) {
                            photo = nil
                            clearCover = true
                        }
                    }
                    ExteriorPhotoMenu(
                        replacing: photo != nil || (!clearCover && home?.cover != nil), loading: $loading
                    ) { original in
                        photo = original
                        clearCover = false
                    }
                }
                Section("Walkthrough") {
                    CalendarField(label: "Start date", value: $start)
                    CalendarField(label: "End date", value: $end)
                }
                Section("Client · Optional") {
                    NamedField("Client name", text: $client)
                    NamedField("Email", text: $email).textInputAutocapitalization(.never).keyboardType(
                        .emailAddress)
                    NamedField("Phone", text: $phone).keyboardType(.phonePad)
                }
                if let home {
                    Button("Delete Property", role: .destructive) { deleting = true }
                        .modifier(
                            DeleteConfirmation(
                                name: home.name, showing: $deleting,
                                contents: "All rooms, items, photos and receipts will be deleted. This cannot be undone."
                            ) {
                                try storage.write { storage.context.delete(home) }
                                dismiss()
                            })
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let home {
                    start = home.start
                    end = home.end
                    name = home.name
                    address = home.address
                    client = home.client
                    email = home.email
                    phone = home.phone
                }
            }
            .navigationTitle(home == nil ? "New Property" : "Edit Property")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(loading || name.trimmed.isEmpty)
                }
            }
            .problem($error)
        }
    }

    private func save() {
        do {
            let property = home ?? Home(name.trimmed)
            try storage.write {
                if home == nil { storage.context.insert(property) }
                if !start.isEmpty && !end.isEmpty && start > end {
                    throw InventoryError("End date must be on or after the start date.")
                }
                if photo != nil || clearCover { storage.setExterior(photo, on: property) }
                property.start = start
                property.end = end
                property.name = name.trimmed
                property.address = address.trimmed
                property.client = client
                property.email = email
                property.phone = phone
            }
            saved(property.id)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct RoomList: View {
    let home: Home
    @Binding var selection: PropertyDestination?
    @Binding var report: Bool
    @Binding var settings: Bool
    let selectProperty: (UUID) -> Void
    @State private var adding = false
    @State private var showingProperties = false
    @State private var columnWidth: CGFloat = 320
    @State private var search = ""
    @State private var sortByName = false
    @State private var pendingOnly = false

    private var results: [Room] {
        let filtered = home.rooms.filter { room in
            (search.isEmpty || room.name.localizedStandardContains(search))
                && (!pendingOnly || room.items.isEmpty || !room.pending.isEmpty)
        }
        return sortByName
            ? filtered.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            : filtered
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                NavigationLink(value: PropertyDestination.overview) {
                    Label("Overview", systemImage: "house")
                }
                Button {
                    report = true
                } label: {
                    Label {
                        Text("Inventory Report").foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "doc.richtext")
                    }
                }
                Section("Rooms") {
                    if home.rooms.count > 1 {
                        HStack {
                            TextField("Search rooms", text: $search)
                            Menu("Room filters", systemImage: "line.3.horizontal.decrease.circle") {
                                Toggle("Sort by name", isOn: $sortByName)
                                Toggle("Needs work", isOn: $pendingOnly)
                            }.labelStyle(.iconOnly)
                        }
                    }
                    if results.isEmpty && !home.rooms.isEmpty {
                        ContentUnavailableView("No matching rooms", systemImage: "magnifyingglass")
                        Button("Show All Rooms") {
                            search = ""
                            pendingOnly = false
                        }
                    }
                    ForEach(results) { room in
                        NavigationLink(value: PropertyDestination.room(room.id)) {
                            HStack(spacing: 12) {
                                Thumbnail(
                                    asset: room.cover,
                                    symbol: RoomForm.symbol(room.kind), side: 44)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(room.name).font(.headline)
                                    Text(room.progress).font(.caption)
                                        .foregroundStyle(
                                            selection == .room(room.id)
                                                ? AnyShapeStyle(.primary)
                                                : AnyShapeStyle(room.pending.isEmpty
                                                    ? Color.secondary : Color.accentColor))
                                }
                            }
                        }
                    }
                    Button("Add Rooms", systemImage: "plus") { adding = true }
                }
            }
            .listStyle(.sidebar)
            .listSectionSpacing(.compact)
            NavigationFooter(settings: $settings) { showingProperties = true }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            columnWidth = $0
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            let title = ToolbarItem(placement: .topBarLeading) {
                PropertyTitle(home: home, columnWidth: columnWidth, select: selectProperty)
            }
            if #available(iOS 26, *) {
                title.sharedBackgroundVisibility(.hidden)
            } else {
                title
            }
        }
        .sheet(isPresented: $showingProperties) {
            PropertyPicker(currentID: home.id) { id in
                showingProperties = false
                selectProperty(id)
            }
        }
        .sheet(isPresented: $adding) {
            RoomForm(home: home) { rooms in
                search = ""
                pendingOnly = false
                if let room = rooms.first, rooms.count == 1 { selection = .room(room.id) }
            }
        }
    }
}

struct RoomForm: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let home: Home
    let saved: ([Room]) -> Void
    @State private var plans: [RoomPlan] = []
    @State private var custom = ""
    @State private var error: String?
    static let types = [
        "Living Room", "Kitchen", "Bedroom", "Bathroom", "Dining Room", "Office", "Family Room",
        "Laundry",
        "Garage", "Basement", "Closet", "Patio / Yard",
    ]
    static func symbol(_ type: String) -> String {
        let symbols = [
            "sofa", "refrigerator", "bed.double", "shower", "fork.knife", "desktopcomputer", "tv",
            "washer",
            "car",
            "stairs", "hanger", "tree",
        ]
        return types.firstIndex(of: type).map { symbols[$0] } ?? "door.left.hand.open"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Adding to \(home.name)").font(.headline)
                        HStack {
                            TextField("Custom room name", text: $custom).textFieldStyle(.roundedBorder)
                                .submitLabel(.done)
                                .onSubmit { if !custom.trimmed.isEmpty { add("Custom", name: custom) } }
                            Button("Add") { add("Custom", name: custom) }.disabled(custom.trimmed.isEmpty)
                        }
                        Text("Tap a room more than once to add numbered rooms.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        let existing = Dictionary(grouping: home.rooms, by: \.kind)
                        let additions = Dictionary(grouping: plans, by: \.kind)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                            ForEach(Self.types, id: \.self) { kind in
                                RoomTile(
                                    kind: kind, count: existing[kind]?.count ?? 0,
                                    added: additions[kind]?.count ?? 0
                                ) { add(kind) }
                            }
                        }
                    }.padding()
                }
                .background(Color(uiColor: .systemGroupedBackground))
                .scrollDismissesKeyboard(.interactively)
                VStack(alignment: .leading, spacing: 10) {
                    if !plans.isEmpty {
                        ScrollViewReader { reader in
                            ScrollView(.horizontal) {
                                HStack {
                                    ForEach(plans) { plan in
                                        Button {
                                            plans.removeAll { $0.id == plan.id }
                                        } label: {
                                            Label(plan.name, systemImage: "xmark.circle.fill")
                                                .font(.subheadline).padding(10).background(
                                                    .tint.opacity(0.10), in: Capsule())
                                        }.accessibilityLabel("Remove \(plan.name)").id(plan.id)
                                    }
                                }
                            }.scrollIndicators(.hidden)
                                .fixedSize(horizontal: false, vertical: true)
                                .onChange(of: plans.count) {
                                    if let last = plans.last { reader.scrollTo(last.id) }
                                }
                        }
                    }
                    Button {
                        do {
                            saved(try storage.addRooms(plans, to: home))
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    } label: {
                        Text(plans.count == 1 ? "Add 1 Room" : "Add \(plans.count) Rooms").frame(
                            maxWidth: .infinity)
                    }.buttonStyle(AccentButtonStyle()).controlSize(.large).disabled(plans.isEmpty)
                }.padding().background(.bar)
            }
            .navigationTitle("Add Rooms")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .problem($error)
        }
    }

    private func add(_ type: String, name: String = "") {
        plans.append(.next(type, custom: name, home: home, pending: plans))
        if type == "Custom" { custom = "" }
    }
}

private struct RoomTile: View {
    let kind: String
    let count: Int
    let added: Int
    let add: () -> Void

    var body: some View {
        Button(action: add) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: RoomForm.symbol(kind)).font(.title3)
                    Spacer(minLength: 2)
                    if added > 0 {
                        Label("\(added)", systemImage: "checkmark")
                            .foregroundStyle(Color(uiColor: .systemBackground))
                            .font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.tint, in: Capsule())
                    } else {
                        Image(systemName: "plus").font(.caption)
                    }
                }.foregroundStyle(.tint)
                Text(kind).font(.subheadline.bold())
                Text("\(count) in home").font(.caption).foregroundStyle(.secondary)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(
                added > 0
                    ? Color.accentColor.opacity(0.13) : Color(uiColor: .secondarySystemGroupedBackground),
                in: .rect(cornerRadius: 14)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14).stroke(Color.accentColor.opacity(added > 0 ? 0.7 : 0))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(kind))
        .accessibilityValue("\(count) in home, \(added) added")
    }
}

struct PropertyOverview: View {
    let home: Home
    @Binding var report: Bool

    var body: some View {
        List {
            PropertySummary(home: home, report: $report)
            if !home.client.isEmpty || !home.email.isEmpty || !home.phone.isEmpty {
                Section("Client") {
                    if !home.client.isEmpty { LabeledContent("Name", value: home.client) }
                    if !home.email.isEmpty { LabeledContent("Email", value: home.email) }
                    if !home.phone.isEmpty { LabeledContent("Phone", value: home.phone) }
                }
            }
            if !home.start.isEmpty || !home.end.isEmpty {
                Section("Walkthrough") {
                    if let start = CalendarField.decode(home.start) {
                        LabeledContent(
                            "Start date", value: start.formatted(date: .abbreviated, time: .omitted))
                    }
                    if let end = CalendarField.decode(home.end) {
                        LabeledContent("End date", value: end.formatted(date: .abbreviated, time: .omitted))
                    }
                }
            }
        }
        .navigationTitle("Overview")
    }
}

private struct PropertySummary: View {
    @Environment(Storage.self) private var storage
    let home: Home
    @Binding var report: Bool
    @State private var loading = false

    var body: some View {
        let _ = storage.revision
        let items = home.items
        Section {
            if let cover = home.cover {
                CoverImage(asset: cover).listRowInsets(EdgeInsets())
            } else {
                ExteriorPhotoMenu(replacing: false, loading: $loading) { original in
                    try storage.write { storage.setExterior(original, on: home) }
                }
            }
            if !home.address.trimmed.isEmpty, let maps = URL(string: "https://maps.apple.com/") {
                Link(destination: maps.appending(queryItems: [URLQueryItem(name: "q", value: home.address)]))
                {
                    HStack {
                        Label(home.address, systemImage: "mappin")
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                    }.font(.subheadline).foregroundStyle(.tint)
                }.accessibilityHint("Open in Maps")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Recorded value").font(.caption).foregroundStyle(.secondary)
                Text(home.total.usd).font(.title.bold()).monospacedDigit()
                Text("^[\(items.count) item](inflect: true) · \(home.pending) to sort")
                .font(.subheadline).foregroundStyle(.secondary)
                if home.ready {
                    Label("Report ready", systemImage: "checkmark.circle.fill").foregroundStyle(.tint)
                }
            }.padding(.vertical, 4)
            Button("Generate PDF", systemImage: "doc.richtext") { report = true }
                .disabled(items.isEmpty)
        }
    }
}
