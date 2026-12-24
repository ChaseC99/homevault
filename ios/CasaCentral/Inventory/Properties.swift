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
                    TextField("Property name", text: $name)
                    TextField("Address", text: $address, axis: .vertical).textContentType(.fullStreetAddress)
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
                    TextField("Client name", text: $client)
                    TextField("Email", text: $email).textInputAutocapitalization(.never).keyboardType(
                        .emailAddress)
                    TextField("Phone", text: $phone).keyboardType(.phonePad)
                }
                if let home {
                    Button("Delete Property", role: .destructive) { deleting = true }
                        .modifier(
                            DeleteConfirmation(name: home.name, showing: $deleting) {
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
    @Binding var selection: UUID?
    @State private var adding = false
    @State private var editing = false
    @State private var search = ""
    @State private var sortByName = false
    @State private var pendingOnly = false
    @State private var cameraRoom: Room?

    private var results: [Room] {
        let filtered = home.rooms.filter { room in
            (search.isEmpty || room.name.localizedStandardContains(search))
                && (!pendingOnly || !room.pending.isEmpty || room.items.contains { !$0.reviewed })
        }
        return sortByName
            ? filtered.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : filtered
    }

    var body: some View {
        List(selection: $selection) {
            Section {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Recorded value").font(.subheadline).foregroundStyle(.secondary)
                    Text(home.total.usd).font(.title.bold()).monospacedDigit()
                    Text(
                        "\(home.items.count) \(home.items.count == 1 ? "item" : "items") · \(home.pending) unlabeled"
                    )
                    .font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 6)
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
                ForEach(results) { room in
                    NavigationLink(value: room.id) {
                        HStack(spacing: 12) {
                            Thumbnail(asset: room.cover, symbol: RoomForm.symbol(room.kind), side: 44)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(room.name).font(.headline)
                                Text(
                                    "\(room.items.count) \(room.items.count == 1 ? "item" : "items") · \(room.pending.count) unlabeled"
                                )
                                .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Button("Add Room", systemImage: "plus") { adding = true }
            }
        }
        .navigationTitle(home.name)
        .toolbar {
            if !home.rooms.isEmpty {
                Menu("Capture in Room", systemImage: "camera") {
                    ForEach(home.rooms) { room in
                        Button(room.name) { cameraRoom = room }
                    }
                }
            }
            Button("Edit Property", systemImage: "pencil") { editing = true }
            Button("New Room", systemImage: "plus") { adding = true }
        }
        .sheet(isPresented: $adding) { RoomForm(home: home) { selection = $0 } }
        .sheet(isPresented: $editing) { PropertyForm(home: home) { _ in } }
        .fullScreenCover(item: $cameraRoom) { room in
            CaptureView(room: room, role: .item).onDisappear { selection = room.id }
        }
    }
}

struct RoomForm: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let home: Home
    let saved: (UUID) -> Void
    @State private var custom = ""
    @State private var error: String?
    static let types = [
        "Living Room", "Kitchen", "Bedroom", "Bathroom", "Dining Room", "Office", "Family Room", "Laundry",
        "Garage", "Basement", "Closet", "Patio / Yard",
    ]
    static func symbol(_ type: String) -> String {
        let symbols = [
            "sofa", "refrigerator", "bed.double", "shower", "fork.knife", "desktopcomputer", "tv", "washer", "car",
            "stairs", "hanger", "tree",
        ]
        return types.firstIndex(of: type).map { symbols[$0] } ?? "door.left.hand.open"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Custom room name", text: $custom)
                        Button("Add") { add("Custom", name: custom) }.disabled(custom.trimmed.isEmpty)
                    }
                }
                Section("Choose a room") {
                    ForEach(Self.types, id: \.self) { kind in
                        Button(kind, systemImage: Self.symbol(kind)) { add(kind) }
                    }
                }
            }
            .navigationTitle("Add Room")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .problem($error)
        }
    }

    private func add(_ type: String, name: String = "") {
        do {
            let id = try storage.write {
                let room = Room(type, in: home, custom: name)
                storage.context.insert(room)
                return room.id
            }
            saved(id)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
