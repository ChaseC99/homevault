import CoreLocation
import PhotosUI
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
    @State private var location = LocationRequest()
    @State private var picked: PhotosPickerItem?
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
                    VStack(alignment: .leading) {
                        Text("Address").font(.caption).foregroundStyle(.secondary)
                        TextField("Address", text: $address, axis: .vertical).textContentType(
                            .fullStreetAddress)
                    }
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
                            picked = nil
                            clearCover = true
                        }
                    }
                    PhotosPicker(selection: $picked, matching: .images, preferredItemEncoding: .current) {
                        Label("Choose Photo", systemImage: "photo")
                    }.disabled(loading)
                }
                Section("Walkthrough") {
                    CalendarField(label: "Start date", value: $start)
                    CalendarField(label: "End date", value: $end)
                }
                LocationSection(request: location)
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
                                contents:
                                    "Permanently delete \(home.rooms.count) rooms, \(home.items.count) item records and all photos and receipts in this property?"
                            ) {
                                try storage.write { storage.context.delete(home) }
                                dismiss()
                            })
                }
            }
            .onChange(of: picked) {
                guard let picked else { return }
                loading = true
                Task {
                    defer { loading = false }
                    do {
                        let data = try await picked.loadTransferable(type: Data.self)
                        photo = try Original(data ?? Data())
                        clearCover = false
                    } catch { self.error = error.localizedDescription }
                }
            }
            .onAppear {
                if let home {
                    start = home.start
                    end = home.end
                    if let lat = home.latitude, let lon = home.longitude {
                        location.result = CLLocation(
                            coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                            altitude: 0, horizontalAccuracy: home.accuracy ?? -1, verticalAccuracy: -1,
                            timestamp: .now)
                    }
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
                    Button("Save", action: save).disabled(loading || name.trimmed.isEmpty || location.pending)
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
                property.latitude = location.result?.coordinate.latitude
                property.longitude = location.result?.coordinate.longitude
                property.accuracy = location.result?.horizontalAccuracy
                property.start = start
                property.end = end
                property.name = name.trimmed
                property.address = address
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
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Tap a room more than once to add numbered rooms.").foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        ForEach(Self.types, id: \.self) { kind in
                            let count =
                                home.rooms.filter { $0.kind == kind }.count
                                + plans.filter { $0.kind == kind }.count
                            Button {
                                add(kind)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Image(systemName: Self.symbol(kind)).font(.title3)
                                        Spacer()
                                        Image(systemName: "plus").font(.caption)
                                    }.foregroundStyle(.tint)
                                    Text(kind).font(.subheadline.bold())
                                    Text(count == 0 ? "None yet" : "\(count) in home").font(.caption)
                                        .foregroundStyle(.secondary)
                                }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(.background, in: .rect(cornerRadius: 14))
                            }.buttonStyle(.plain).accessibilityLabel(Text(kind)).accessibilityValue(
                                "\(count) in home")
                        }
                    }
                    HStack {
                        TextField("Custom room name", text: $custom).textFieldStyle(.roundedBorder)
                            .onSubmit { if !custom.trimmed.isEmpty { add("Custom", name: custom) } }
                        Button("Add") { add("Custom", name: custom) }.disabled(custom.trimmed.isEmpty)
                    }
                }.padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Adding to \(home.name)").font(.headline)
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
                    }.buttonStyle(.borderedProminent).controlSize(.large).disabled(plans.isEmpty)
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
    @State private var exterior: PhotosPickerItem?
    @State private var error: String?

    var body: some View {
        let _ = storage.revision
        let items = home.items
        Section {
            if let cover = home.cover {
                CoverImage(asset: cover).listRowInsets(EdgeInsets())
            } else {
                PhotosPicker(selection: $exterior, matching: .images, preferredItemEncoding: .current) {
                    Label("Add Cover Photo", systemImage: "photo.badge.plus")
                }.task(id: exterior) {
                    guard let exterior else { return }
                    do {
                        let original = try await Original(
                            exterior.loadTransferable(type: Data.self) ?? Data())
                        try Task.checkCancellation()
                        try storage.write { storage.setExterior(original, on: home) }
                    } catch is CancellationError {} catch { self.error = error.localizedDescription }
                }.problem($error)
            }
            if let lat = home.latitude, let lon = home.longitude,
                let url = URL(string: "https://maps.apple.com/?ll=\(lat),\(lon)")
            {
                Link(destination: url) {
                    HStack {
                        Label(home.address.isEmpty ? "Open in Maps" : home.address, systemImage: "mappin")
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                    }.font(.subheadline).foregroundStyle(.tint)
                }.accessibilityHint("Open in Maps")
            } else if !home.address.isEmpty {
                Label(home.address, systemImage: "mappin").font(.subheadline)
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
